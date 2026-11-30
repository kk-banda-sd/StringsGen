import Foundation
import StringsGenCatalog

/// Writes tables as a real bundle: `<language>.lproj/<table>.strings` and `.stringsdict`, the files Foundation looks strings up in.
enum TableWriter {
    static func write(
        _ tables: [String: [String: LocalizedValue]],
        table: String,
        developmentLanguage: String,
        to bundle: URL
    ) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: bundle, withIntermediateDirectories: true)
        // Without a development region a bundle has no language to fall back to.
        try plist(["CFBundleDevelopmentRegion": developmentLanguage, "CFBundlePackageType": "BNDL"])
            .write(to: bundle.appending(path: "Info.plist"))

        for (language, values) in tables {
            var strings: [String: String] = [:]
            var rules: [String: Any] = [:]
            for (key, value) in values {
                switch value {
                case .text(let text):
                    strings[key] = text
                case .formatted:
                    rules[key] = rule(for: value)
                case .device(let variants):
                    rules[key] = [Keys.deviceRule: variants.filter { $0.key != .other }.reduce(into: [String: Any]()) {
                        $0[$1.key.rawValue] = rule(for: $1.value)
                    }]
                    if case .text(let fallback) = variants[.other] {
                        strings[key] = fallback
                    }
                }
            }

            let folder = bundle.appending(path: "\(language).lproj", directoryHint: .isDirectory)
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try plist(strings).write(to: folder.appending(path: "\(table).strings"))
            if !rules.isEmpty {
                try plist(rules).write(to: folder.appending(path: "\(table).stringsdict"))
            }
        }
    }

    /// The `.stringsdict` form of a value; plain text stays a string, as inside device rules.
    private static func rule(for value: LocalizedValue) -> Any {
        switch value {
        case .text(let text):
            return text
        case .formatted(let format, let variables):
            var rule: [String: Any] = [Keys.format: format]
            for (name, variable) in variables {
                var entry: [String: String] = [Keys.specType: Keys.pluralRule]
                entry[Keys.valueType] = variable.valueType
                for (category, form) in variable.forms {
                    entry[category.rawValue] = form
                }
                rule[name] = entry
            }
            return rule
        case .device(let variants):
            return variants[.other].map(rule(for:)) ?? ""
        }
    }

    private static func plist(_ value: Any) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
    }

    private enum Keys {
        static let format = "NSStringLocalizedFormatKey"
        static let specType = "NSStringFormatSpecTypeKey"
        static let valueType = "NSStringFormatValueTypeKey"
        static let pluralRule = "NSStringPluralRuleType"
        static let deviceRule = "NSStringDeviceSpecificRuleType"
    }
}
