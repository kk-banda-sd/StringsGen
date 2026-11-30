import Foundation
import StringsGen

/// Downloads translations from a Crowdin over-the-air distribution, without the Crowdin SDK.
///
/// Works with both kinds of distribution:
/// - a String Catalog, exported in its original format (a Target File Bundle with "Original format";
///   Crowdin's "Apple Strings Catalog Exporter" drops plural substitutions);
/// - `.strings`/`.stringsdict` files, one set per language. Crowdin's language codes (`zh-CN`, `es-ES`) are
///   turned into Apple ones (`zh-Hans`, `es`) with the distribution's own language list.
public struct CrowdinProvider: StringsProvider {
    public var distributionHash: String
    /// The file to download when the distribution has several, such as `Localizable.xcstrings` or
    /// `Localizable.strings` (its `.stringsdict` comes along). `nil` takes the only one there is.
    public var fileName: String?
    public var session: URLSession
    public var baseURL: URL

    public init(
        distributionHash: String,
        fileName: String? = nil,
        session: URLSession = .shared,
        baseURL: URL = URL(string: "https://distributions.crowdin.net")!
    ) {
        self.distributionHash = distributionHash
        self.fileName = fileName
        self.session = session
        self.baseURL = baseURL
    }

    /// The version is the distribution's release timestamp: unchanged means nothing was released.
    public func fetch(since version: String?) async throws -> StringsDownload? {
        let manifest = try JSONDecoder().decode(Manifest.self, from: await get("manifest.json"))
        let release = String(manifest.timestamp)
        guard release != version else { return nil }

        let content = manifest.content.mapValues { $0.filter(matches) }.filter { !$0.value.isEmpty }
        let catalogs = Set(content.values.joined()).filter { $0.hasSuffix(".xcstrings") }
        if !catalogs.isEmpty {
            return StringsDownload(content: .xcstrings(try await catalog(at: catalogs.sorted(), manifest: manifest)), version: release)
        }

        let tables = content.mapValues { $0.filter { Self.table(of: $0) != nil } }.filter { !$0.value.isEmpty }
        guard !tables.isEmpty else {
            throw CrowdinError.catalogNotInDistribution(fileName ?? "any string table")
        }
        let names = Set(tables.values.joined().compactMap(Self.table))
        guard names.count == 1 else {
            throw CrowdinError.severalTables(names.sorted())
        }
        return StringsDownload(content: .tables(try await download(tables, manifest: manifest)), version: release)
    }

    /// Depending on the export settings, one catalog holds every language or each language has its own.
    private func catalog(at paths: [String], manifest: Manifest) async throws -> Data {
        var files: [Data] = []
        var languages: Set<String> = []
        for path in paths where !languages.isSuperset(of: manifest.languages) {
            let file = try await get(path, timestamp: manifest.timestamp)
            languages.formUnion(try CatalogJSON.languages(in: file))
            files.append(file)
        }
        return try CatalogJSON.merge(files)
    }

    private func download(_ tables: [String: [String]], manifest: Manifest) async throws -> [String: StringsDownload.Table] {
        let codes = await appleLanguageCodes(manifest)
        // A distribution has a file per language, so the files are fetched together.
        return try await withThrowingTaskGroup(of: (String, StringsDownload.Table).self) { group in
            for (language, paths) in tables {
                group.addTask {
                    var table = StringsDownload.Table()
                    for path in paths {
                        let data = try await get(path, timestamp: manifest.timestamp)
                        if path.hasSuffix(".stringsdict") {
                            table.stringsdict = data
                        } else {
                            table.strings = data
                        }
                    }
                    return (codes[language] ?? language, table)
                }
            }
            var result: [String: StringsDownload.Table] = [:]
            for try await (language, table) in group {
                result[language] = table
            }
            return result
        }
    }

    /// Crowdin language ID → `.lproj` name, from the project's language mapping or the distribution's language list.
    private func appleLanguageCodes(_ manifest: Manifest) async -> [String: String] {
        var codes: [String: String] = [:]
        if let data = try? await get("languages.json"),
           let languages = try? JSONDecoder().decode([String: Language].self, from: data) {
            codes = languages.compactMapValues { $0.osxCode.map(Self.withoutLproj) }
        }
        for (language, mapping) in manifest.languageMapping {
            if let code = mapping["osx_code"] {
                codes[language] = Self.withoutLproj(code)
            }
        }
        return codes
    }

    private func matches(_ path: String) -> Bool {
        guard let fileName else { return true }
        let name = Self.fileName(of: path)
        if name == fileName {
            return true
        }
        // `Localizable.strings` also brings `Localizable.stringsdict`.
        return Self.table(of: name).map { $0 == Self.table(of: fileName) } ?? false
    }

    private static func fileName(of path: String) -> String {
        String(path.split(separator: "/").last ?? "")
    }

    /// The table a `.strings` or `.stringsdict` path belongs to; Crowdin may export it with no name at all (`/.strings`).
    private static func table(of path: String) -> String? {
        let name = fileName(of: path)
        for suffix in [".stringsdict", ".strings"] where name.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return nil
    }

    private static func withoutLproj(_ code: String) -> String {
        code.hasSuffix(".lproj") ? String(code.dropLast(".lproj".count)) : code
    }

    private func get(_ path: String, timestamp: Int? = nil) async throws -> Data {
        let relative = String(path.drop { $0 == "/" })
        var components = URLComponents(url: baseURL.appending(path: "\(distributionHash)/\(relative)"), resolvingAgainstBaseURL: false)
        // The timestamp makes every release a new URL, past any CDN cache.
        components?.queryItems = timestamp.map { [URLQueryItem(name: "timestamp", value: String($0))] }
        guard let url = components?.url else {
            throw URLError(.badURL)
        }

        let (data, response) = try await session.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(status) else {
            throw HTTPStatusError(statusCode: status, url: url)
        }
        return data
    }
}

public enum CrowdinError: Error, Equatable {
    case catalogNotInDistribution(String)
    /// The distribution exports several `.strings` tables; pick one with `fileName`.
    case severalTables([String])
}

extension CrowdinProvider {
    /// The parts of `manifest.json` the provider needs.
    struct Manifest: Decodable {
        var languages: [String]
        var timestamp: Int
        var content: [String: [String]]
        /// Custom codes set in the project; Crowdin sends an empty array when there are none.
        var languageMapping: [String: [String: String]]

        private enum CodingKeys: String, CodingKey {
            case languages, timestamp, content
            case languageMapping = "language_mapping"
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            languages = try container.decode([String].self, forKey: .languages)
            timestamp = try container.decode(Int.self, forKey: .timestamp)
            content = try container.decode([String: [String]].self, forKey: .content)
            languageMapping = (try? container.decode([String: [String: String]].self, forKey: .languageMapping)) ?? [:]
        }
    }

    /// An entry of the distribution's `languages.json`.
    struct Language: Decodable {
        var osxCode: String?

        private enum CodingKeys: String, CodingKey {
            case osxCode = "osx_code"
        }
    }
}

/// Works on catalog JSON directly, so files are combined without dropping fields the reader does not model.
enum CatalogJSON {
    static func languages(in data: Data) throws -> Set<String> {
        let strings = try object(data)["strings"] as? [String: Any] ?? [:]
        return strings.values.reduce(into: []) { languages, entry in
            let localizations = (entry as? [String: Any])?["localizations"] as? [String: Any] ?? [:]
            languages.formUnion(localizations.keys)
        }
    }

    /// Combines catalogs that each hold some languages; the first file wins where two define the same one.
    static func merge(_ files: [Data]) throws -> Data {
        guard let first = files.first else { return Data() }
        guard files.count > 1 else { return first }

        var root = try object(first)
        var strings = root["strings"] as? [String: Any] ?? [:]
        for file in files.dropFirst() {
            for (key, value) in try object(file)["strings"] as? [String: Any] ?? [:] {
                let incoming = value as? [String: Any] ?? [:]
                var entry = strings[key] as? [String: Any] ?? incoming
                var localizations = entry["localizations"] as? [String: Any] ?? [:]
                localizations.merge(incoming["localizations"] as? [String: Any] ?? [:]) { current, _ in current }
                entry["localizations"] = localizations
                strings[key] = entry
            }
        }
        root["strings"] = strings
        return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return object
    }
}
