import Foundation

/// Reads one language's `.strings` and `.stringsdict`, in text or binary plist form.
public enum StringsTableReader {
    public static func read(
        strings: Data?,
        stringsdict: Data?
    ) throws -> (table: [String: StringCatalog.Localization], issues: [CatalogIssue]) {
        let plain = try strings.map(dictionary) ?? [:]
        let rules = try stringsdict.map(dictionary) ?? [:]
        var table: [String: StringCatalog.Localization] = [:]
        var issues: [CatalogIssue] = []

        for (key, rule) in rules {
            do {
                table[key] = StringCatalog.Localization(try value(fromRule: rule, fallback: plain[key] as? String))
            } catch {
                issues.append(CatalogIssue(key: key, language: nil, message: error.message))
            }
        }
        // Foundation prefers `.stringsdict`, so `.strings` only fills the keys it lacks.
        for (key, text) in plain where table[key] == nil {
            guard let text = text as? String else {
                issues.append(CatalogIssue(key: key, language: nil, message: "Value is not a string"))
                continue
            }
            table[key] = StringCatalog.Localization(.text(text))
        }

        issues.sort { $0.key < $1.key }
        return (table, issues)
    }

    private static func dictionary(_ data: Data) throws -> [String: Any] {
        guard !data.isEmpty else { return [:] }
        let value = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let dictionary = value as? [String: Any] else {
            throw CatalogReadError.unexpectedRoot(expected: "dictionary")
        }
        return dictionary
    }

    private static func value(fromRule rule: Any, fallback: String?) throws(RuleFailure) -> LocalizedValue {
        guard let rule = rule as? [String: Any] else {
            throw RuleFailure("Entry is not a dictionary")
        }
        guard let device = rule[Keys.deviceRule] else {
            return try formatted(rule)
        }
        guard let device = device as? [String: Any] else {
            throw RuleFailure("\(Keys.deviceRule) is not a dictionary")
        }
        var variants: [DeviceCategory: LocalizedValue] = [:]
        for (name, variant) in device {
            guard let category = DeviceCategory(rawValue: name) else {
                throw RuleFailure("Unknown device \(name)")
            }
            if let text = variant as? String {
                variants[category] = .text(text)
            } else if let nested = variant as? [String: Any] {
                variants[category] = try formatted(nested)
            } else {
                throw RuleFailure("Device \(name) has an unsupported value")
            }
        }
        if variants[.other] == nil, let fallback {
            variants[.other] = .text(fallback)
        }
        return .device(variants)
    }

    private static func formatted(_ rule: [String: Any]) throws(RuleFailure) -> LocalizedValue {
        guard let format = rule[Keys.format] as? String else {
            throw RuleFailure("Missing \(Keys.format)")
        }
        var variables: [String: PluralVariable] = [:]
        for (name, variable) in rule where name != Keys.format {
            guard let variable = variable as? [String: Any] else {
                throw RuleFailure("Variable \(name) is not a dictionary")
            }
            let type = variable[Keys.specType] as? String
            guard type == Keys.pluralRule else {
                throw RuleFailure("Variable \(name) uses unsupported rule \(type ?? "nil")")
            }
            var forms: [PluralCategory: String] = [:]
            for category in PluralCategory.allCases {
                forms[category] = variable[category.rawValue] as? String
            }
            variables[name] = PluralVariable(valueType: variable[Keys.valueType] as? String, forms: forms)
        }
        return .formatted(format: format, variables: variables)
    }

    private enum Keys {
        static let format = "NSStringLocalizedFormatKey"
        static let specType = "NSStringFormatSpecTypeKey"
        static let valueType = "NSStringFormatValueTypeKey"
        static let pluralRule = "NSStringPluralRuleType"
        static let deviceRule = "NSStringDeviceSpecificRuleType"
    }
}

private struct RuleFailure: Error {
    var message: String

    init(_ message: String) {
        self.message = message
    }
}
