import Foundation
import StringsGen
import StringsGenCatalog
@testable import StringsGenCrowdin
import os
import Testing

/// The manifests are real responses of a test distribution, in both shapes Crowdin produces.
struct CrowdinProviderTests {
    private let hash = UUID().uuidString.lowercased()

    @Test func downloadsTheCatalogOfASingleFileDistribution() async throws {
        let catalog = try fixture("Localizable.xcstrings")
        serve("manifest.json", try fixture("manifest-single-file.json"))
        serve("content/Localizable.xcstrings", catalog)

        let download = try #require(try await provider().fetch(since: nil))

        #expect(download.version == "1795798498")
        #expect(try data(of: download) == catalog)
        #expect(CDNStub.requests(for: hash).last?.query == "timestamp=1795798498")
    }

    @Test func downloadsOneFileWhenEveryFileHoldsEveryLanguage() async throws {
        let catalog = try fixture("Localizable.xcstrings")
        serve("manifest.json", try fixture("manifest-per-language.json"))
        serve("content/en/Localizable.xcstrings", catalog)
        serve("content/ru/Localizable.xcstrings", catalog)

        let download = try #require(try await provider().fetch(since: nil))

        #expect(download.version == "1795802782")
        #expect(try data(of: download) == catalog)
        #expect(CDNStub.requests(for: hash).map(\.path).filter { $0.hasSuffix(".xcstrings") }.count == 1)
    }

    @Test func combinesFilesThatEachHoldOneLanguage() async throws {
        let catalog = try fixture("Localizable.xcstrings")
        serve("manifest.json", try fixture("manifest-per-language.json"))
        serve("content/en/Localizable.xcstrings", try only("en", in: catalog))
        serve("content/ru/Localizable.xcstrings", try only("ru", in: catalog))

        let download = try #require(try await provider().fetch(since: nil))
        let merged = try XCStringsReader.read(data(of: download)).catalog

        #expect(merged == (try XCStringsReader.read(catalog).catalog))
    }

    @Test func returnsNothingWhenNoNewReleaseExists() async throws {
        serve("manifest.json", try fixture("manifest-single-file.json"))

        let download = try await provider().fetch(since: "1795798498")

        #expect(download == nil)
        #expect(CDNStub.requests(for: hash).map(\.path) == ["/\(hash)/manifest.json"])
    }

    @Test func throwsWhenTheCatalogIsNotInTheDistribution() async throws {
        serve("manifest.json", try fixture("manifest-single-file.json"))

        await #expect(throws: CrowdinError.catalogNotInDistribution("Other.xcstrings")) {
            try await provider(fileName: "Other.xcstrings").fetch(since: nil)
        }
    }

    @Test func throwsOnHTTPErrors() async throws {
        await #expect(throws: HTTPStatusError.self) {
            try await provider().fetch(since: nil)
        }
    }

    @Test func downloadsPerLanguageStringsWithAppleLanguageCodes() async throws {
        serve("manifest.json", stringsManifest(content: [
            "ru": ["/content/ru/.strings"],
            "zh-CN": ["/content/zh-CN/.strings", "/content/zh-CN/.stringsdict"],
            "es-US": ["/content/es-US/.strings"],
        ]))
        serve("languages.json", Data("""
            {"ru": {"osx_code": "ru.lproj"}, "zh-CN": {"osx_code": "zh-Hans.lproj"}, "es-US": {"osx_code": "es-US.lproj"}}
            """.utf8))
        serve("content/ru/.strings", Data(#""title" = "Заголовок";"#.utf8))
        serve("content/zh-CN/.strings", Data(#""title" = "标题";"#.utf8))
        serve("content/zh-CN/.stringsdict", Data("<plist/>".utf8))
        serve("content/es-US/.strings", Data(#""title" = "Título";"#.utf8))

        let download = try #require(try await provider().fetch(since: nil))

        #expect(download.version == "1795716016")
        #expect(try tables(of: download) == [
            "ru": .init(strings: Data(#""title" = "Заголовок";"#.utf8)),
            "zh-Hans": .init(strings: Data(#""title" = "标题";"#.utf8), stringsdict: Data("<plist/>".utf8)),
            "es-US": .init(strings: Data(#""title" = "Título";"#.utf8)),
        ])
    }

    @Test func prefersTheProjectsLanguageMappingAndFallsBackToCrowdinCodes() async throws {
        serve("manifest.json", stringsManifest(
            content: ["es-US": ["/content/es-US/Localizable.strings"], "vi": ["/content/vi/Localizable.strings"]],
            languageMapping: #"{"es-US": {"osx_code": "es-419.lproj"}}"#
        ))
        serve("content/es-US/Localizable.strings", Data())
        serve("content/vi/Localizable.strings", Data())

        let download = try #require(try await provider().fetch(since: nil))

        // No languages.json is served, so "vi" stays as Crowdin names it.
        #expect(try Set(tables(of: download).keys) == ["es-419", "vi"])
    }

    @Test func asksWhichTableWhenThereAreSeveral() async throws {
        let content = ["ru": ["/content/ru/Localizable.strings", "/content/ru/Localizable.stringsdict", "/content/ru/InfoPlist.strings"]]
        serve("manifest.json", stringsManifest(content: content))
        serve("content/ru/Localizable.strings", Data())
        serve("content/ru/Localizable.stringsdict", Data())

        await #expect(throws: CrowdinError.severalTables(["InfoPlist", "Localizable"])) {
            try await provider().fetch(since: nil)
        }
        let download = try #require(try await provider(fileName: "Localizable.strings").fetch(since: nil))
        #expect(try tables(of: download) == ["ru": .init(strings: Data(), stringsdict: Data())])
    }

    // MARK: - Helpers

    private func provider(fileName: String? = nil) -> CrowdinProvider {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CDNStub.self]
        return CrowdinProvider(
            distributionHash: hash,
            fileName: fileName,
            session: URLSession(configuration: configuration),
            baseURL: URL(string: "https://cdn.test")!
        )
    }

    private func serve(_ path: String, _ data: Data) {
        CDNStub.serve("/\(hash)/\(path)", data)
    }

    private func fixture(_ name: String) throws -> Data {
        let root = try #require(Bundle.module.resourceURL).appending(path: "Fixtures", directoryHint: .isDirectory)
        return try Data(contentsOf: root.appending(path: name))
    }

    private func data(of download: StringsDownload) throws -> Data {
        guard case .xcstrings(let data) = download.content else {
            Issue.record("Expected a String Catalog")
            return Data()
        }
        return data
    }

    private func tables(of download: StringsDownload) throws -> [String: StringsDownload.Table] {
        guard case .tables(let tables) = download.content else {
            Issue.record("Expected per-language tables")
            return [:]
        }
        return tables
    }

    /// A manifest shaped like a real `.strings` distribution, which names its file `/.strings`.
    private func stringsManifest(content: [String: [String]], languageMapping: String = "[]") -> Data {
        let manifest: [String: Any] = [
            "files": ["/.strings"],
            "languages": content.keys.sorted(),
            "language_mapping": try! JSONSerialization.jsonObject(with: Data(languageMapping.utf8)),
            "custom_languages": [],
            "timestamp": 1795716016,
            "content": content,
            "mapping": [],
        ]
        return try! JSONSerialization.data(withJSONObject: manifest)
    }

    /// The catalog with one language left in every string.
    private func only(_ language: String, in catalog: Data) throws -> Data {
        var root = try #require(try JSONSerialization.jsonObject(with: catalog) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: [String: Any]])
        root["strings"] = strings.mapValues { entry in
            var entry = entry
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            entry["localizations"] = localizations.filter { $0.key == language }
            return entry
        }
        return try JSONSerialization.data(withJSONObject: root)
    }
}

/// A fake CDN: serves data by path, answers 404 otherwise, and records the URLs it was asked for.
private final class CDNStub: URLProtocol, @unchecked Sendable {
    private static let files = OSAllocatedUnfairLock<[String: Data]>(initialState: [:])
    private static let received = OSAllocatedUnfairLock<[URL]>(initialState: [])

    static func serve(_ path: String, _ data: Data) {
        files.withLock { $0[path] = data }
    }

    static func requests(for hash: String) -> [URL] {
        received.withLock { $0.filter { $0.path.hasPrefix("/\(hash)/") } }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.received.withLock { $0.append(url) }
        let data = Self.files.withLock { $0[url.path] }
        let response = HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
