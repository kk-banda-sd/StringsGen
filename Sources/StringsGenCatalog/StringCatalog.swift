import Foundation

/// Localized strings of one table, independent of the file format they came from.
///
/// Values are kept in the compiled shape Foundation looks strings up in — the one
/// `xcstringstool compile` produces — so `.xcstrings` and `.strings`/`.stringsdict`
/// sources compare and merge directly.
public struct StringCatalog: Hashable, Sendable {
    public var sourceLanguage: String
    public var entries: [String: Entry]

    public init(sourceLanguage: String, entries: [String: Entry] = [:]) {
        self.sourceLanguage = sourceLanguage
        self.entries = entries
    }

    /// Builds a catalog from per-language tables, such as the `.lproj` folders of a bundle.
    public init(sourceLanguage: String, tables: [String: [String: Localization]]) {
        self.init(sourceLanguage: sourceLanguage)
        for (language, table) in tables {
            for (key, localization) in table {
                entries[key, default: Entry()].localizations[language] = localization
            }
        }
    }

    public var languages: Set<String> {
        entries.values.reduce(into: []) { $0.formUnion($1.localizations.keys) }
    }

    /// All localizations of one language, keyed by string key.
    public func table(for language: String) -> [String: Localization] {
        entries.compactMapValues { $0.localizations[language] }
    }
}

extension StringCatalog {
    public struct Entry: Hashable, Sendable {
        public var comment: String?
        /// Raw `extractionState`; `"manual"` marks the strings Xcode generates symbols for.
        public var extractionState: String?
        public var shouldTranslate: Bool
        public var localizations: [String: Localization]

        public init(
            comment: String? = nil,
            extractionState: String? = nil,
            shouldTranslate: Bool = true,
            localizations: [String: Localization] = [:]
        ) {
            self.comment = comment
            self.extractionState = extractionState
            self.shouldTranslate = shouldTranslate
            self.localizations = localizations
        }
    }

    public struct Localization: Hashable, Sendable {
        public var value: LocalizedValue
        /// The least finished state among the value's parts; `.strings` tables are always translated.
        public var state: TranslationState

        public init(_ value: LocalizedValue, state: TranslationState = .translated) {
            self.value = value
            self.state = state
        }
    }
}

public indirect enum LocalizedValue: Hashable, Sendable {
    /// A plain `.strings` value.
    case text(String)
    /// A `.stringsdict` entry: `NSStringLocalizedFormatKey` and the plural variables it references.
    case formatted(format: String, variables: [String: PluralVariable])
    /// Device-specific variants; `.other` is the fallback, which compiles into `.strings`.
    case device([DeviceCategory: LocalizedValue])
}

public struct PluralVariable: Hashable, Sendable {
    /// `NSStringFormatValueTypeKey`, such as `lld`.
    public var valueType: String?
    public var forms: [PluralCategory: String]

    public init(valueType: String?, forms: [PluralCategory: String]) {
        self.valueType = valueType
        self.forms = forms
    }
}

public enum PluralCategory: String, CaseIterable, Sendable {
    case zero, one, two, few, many, other
}

public enum DeviceCategory: String, CaseIterable, Sendable {
    case appletv, applevision, applewatch, ipad, iphone, ipod, mac, other
}

public struct TranslationState: RawRepresentable, Hashable, Sendable {
    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let translated = Self(rawValue: "translated")
    public static let needsReview = Self(rawValue: "needs_review")
    public static let new = Self(rawValue: "new")
    public static let stale = Self(rawValue: "stale")

    /// The least finished of several states, so one untranslated plural form marks the whole value.
    static func least(of states: some Sequence<TranslationState>) -> TranslationState {
        states.min { $0.rank < $1.rank } ?? .translated
    }

    private var rank: Int {
        switch self {
        case .new: 0
        case .stale: 1
        case .needsReview: 2
        case .translated: 4
        default: 3
        }
    }
}

/// A string that could not be read and was skipped.
public struct CatalogIssue: Hashable, Sendable, CustomStringConvertible {
    public var key: String
    public var language: String?
    public var message: String

    public init(key: String, language: String?, message: String) {
        self.key = key
        self.language = language
        self.message = message
    }

    public var description: String {
        if let language {
            "\(key) [\(language)]: \(message)"
        } else {
            "\(key): \(message)"
        }
    }
}

public enum CatalogReadError: Error, Equatable {
    case unexpectedRoot(expected: String)
}
