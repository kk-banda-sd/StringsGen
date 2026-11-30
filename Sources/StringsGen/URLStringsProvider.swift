import CryptoKit
import Foundation

/// Downloads a String Catalog from a fixed URL, such as your own backend or a file published by CI.
///
/// The version is the response's `ETag`, sent back as `If-None-Match`; without an `ETag` it is a hash of the content.
public struct URLStringsProvider: StringsProvider {
    public var url: URL
    public var session: URLSession

    public init(url: URL, session: URLSession = .shared) {
        self.url = url
        self.session = session
    }

    public func fetch(since version: String?) async throws -> StringsDownload? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        if let version {
            request.setValue(version, forHTTPHeaderField: "If-None-Match")
        }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if status == 304 {
            return nil
        }
        guard (200..<300).contains(status) else {
            throw HTTPStatusError(statusCode: status, url: url)
        }

        let tag = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "ETag")
        let downloaded = tag ?? SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return downloaded == version ? nil : StringsDownload(content: .xcstrings(data), version: downloaded)
    }
}

public struct HTTPStatusError: Error, CustomStringConvertible {
    public var statusCode: Int
    public var url: URL

    public init(statusCode: Int, url: URL) {
        self.statusCode = statusCode
        self.url = url
    }

    public var description: String {
        "HTTP \(statusCode) for \(url.absoluteString)"
    }
}
