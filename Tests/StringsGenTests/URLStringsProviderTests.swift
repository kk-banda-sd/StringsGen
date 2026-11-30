import Foundation
import StringsGen
import os
import Testing

struct URLStringsProviderTests {
    private let url = URL(string: "https://strings.test/\(UUID().uuidString)/Localizable.xcstrings")!
    private let catalog = Data(#"{"sourceLanguage":"en","strings":{},"version":"1.0"}"#.utf8)

    @Test func returnsTheCatalogWithItsETag() async throws {
        StubURLProtocol.respond(to: url) { _ in (200, ["ETag": #""abc""#], catalog) }

        let download = try #require(try await provider().fetch(since: nil))

        #expect(download.version == #""abc""#)
        guard case .xcstrings(let data) = download.content else { return }
        #expect(data == catalog)
    }

    @Test func sendsTheVersionBackAndTreatsNotModifiedAsUnchanged() async throws {
        let sent = OSAllocatedUnfairLock<String?>(initialState: nil)
        StubURLProtocol.respond(to: url) { request in
            sent.withLock { $0 = request.value(forHTTPHeaderField: "If-None-Match") }
            return (304, [:], Data())
        }

        let download = try await provider().fetch(since: #""abc""#)

        #expect(download == nil)
        #expect(sent.withLock { $0 } == #""abc""#)
    }

    @Test func usesAContentHashWithoutAnETag() async throws {
        StubURLProtocol.respond(to: url) { _ in (200, [:], catalog) }

        let first = try #require(try await provider().fetch(since: nil))
        let second = try await provider().fetch(since: first.version)

        #expect(first.version.count == 64)
        #expect(second == nil)
    }

    @Test func throwsOnServerErrors() async throws {
        StubURLProtocol.respond(to: url) { _ in (503, [:], Data()) }

        await #expect(throws: HTTPStatusError.self) {
            try await provider().fetch(since: nil)
        }
    }

    private func provider() -> URLStringsProvider {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLStringsProvider(url: url, session: URLSession(configuration: configuration))
    }
}

/// Serves canned responses per URL, so tests running in parallel do not share one.
private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) -> (status: Int, headers: [String: String], body: Data)

    private static let handlers = OSAllocatedUnfairLock<[URL: Handler]>(initialState: [:])

    static func respond(to url: URL, with handler: @escaping Handler) {
        handlers.withLock { $0[url] = handler }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url, let handler = Self.handlers.withLock({ $0[url] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let (status, headers, body) = handler(request)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
