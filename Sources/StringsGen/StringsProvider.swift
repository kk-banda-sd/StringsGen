import Foundation

/// A source of translations: Crowdin, your own backend, or any URL.
public protocol StringsProvider: Sendable {
    /// Downloads translations when they changed since `version`, the value the previous download reported.
    /// Returns `nil` when nothing changed.
    func fetch(since version: String?) async throws -> StringsDownload?
}

public struct StringsDownload: Sendable {
    public enum Content: Sendable {
        /// A String Catalog with any number of languages.
        case xcstrings(Data)
        /// `.strings`/`.stringsdict` files by Apple language code, as in `<code>.lproj`.
        case tables([String: Table])
    }

    /// One language's `.strings` and `.stringsdict`; either may be missing.
    public struct Table: Sendable, Equatable {
        public var strings: Data?
        public var stringsdict: Data?

        public init(strings: Data? = nil, stringsdict: Data? = nil) {
            self.strings = strings
            self.stringsdict = stringsdict
        }
    }

    public var content: Content
    /// Identifies this download, such as an ETag or a release timestamp; passed back to the next ``StringsProvider/fetch(since:)``.
    public var version: String

    public init(content: Content, version: String) {
        self.content = content
        self.version = version
    }
}
