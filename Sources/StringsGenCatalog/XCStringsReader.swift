import Foundation

/// Reads `.xcstrings` and compiles every localization the way `xcstringstool compile` does.
public enum XCStringsReader {
    public static func read(_ data: Data) throws -> (catalog: StringCatalog, issues: [CatalogIssue]) {
        let file = try JSONDecoder().decode(File.self, from: data)
        var catalog = StringCatalog(sourceLanguage: file.sourceLanguage)
        var issues: [CatalogIssue] = []

        for (key, string) in file.strings {
            var entry = StringCatalog.Entry(
                comment: string.comment,
                extractionState: string.extractionState,
                shouldTranslate: string.shouldTranslate ?? true
            )
            for (language, node) in string.localizations ?? [:] {
                var states: [TranslationState] = []
                do {
                    let value = try compile(node, states: &states)
                    entry.localizations[language] = StringCatalog.Localization(value, state: .least(of: states))
                } catch {
                    issues.append(CatalogIssue(key: key, language: language, message: error.message))
                }
            }
            catalog.entries[key] = entry
        }

        issues.sort { ($0.key, $0.language ?? "") < ($1.key, $1.language ?? "") }
        return (catalog, issues)
    }

    private static func compile(_ node: Node, states: inout [TranslationState]) throws(CompileFailure) -> LocalizedValue {
        if let device = node.variations?.device {
            return try compileDevice(device, states: &states)
        }
        if let plural = node.variations?.plural {
            return try compilePlural(forms(plural, states: &states))
        }
        guard let unit = node.stringUnit else {
            throw CompileFailure("No value")
        }
        states.append(unit.translationState)
        guard let substitutions = node.substitutions, !substitutions.isEmpty else {
            return .text(unit.value)
        }
        return try compileSubstitutions(unit.value, substitutions, states: &states)
    }

    private static func compileDevice(
        _ variants: [String: Node],
        states: inout [TranslationState]
    ) throws(CompileFailure) -> LocalizedValue {
        var compiled: [DeviceCategory: LocalizedValue] = [:]
        for (name, node) in variants {
            guard let device = DeviceCategory(rawValue: name) else {
                throw CompileFailure("Unknown device \(name)")
            }
            guard node.variations?.device == nil else {
                throw CompileFailure("Device variations cannot be nested")
            }
            let value = try compile(node, states: &states)
            if device == .other, !value.isText {
                throw CompileFailure("Fallback value cannot be further varied")
            }
            compiled[device] = value
        }
        return .device(compiled)
    }

    /// A top-level plural becomes the variable `value` bound to the string's only numeric argument.
    private static func compilePlural(_ forms: [PluralCategory: String]) throws(CompileFailure) -> LocalizedValue {
        var number: (valueType: String, argument: Int)?
        for (_, form) in forms {
            let numeric = FormatSpecifier.arguments(in: form).filter { $0.specifier.isNumeric }
            guard numeric.count <= 1 else {
                throw CompileFailure("More than one numerical specifier")
            }
            guard let found = numeric.first else { continue }
            if let number, number != (found.specifier.valueType, found.argument) {
                throw CompileFailure("Plural forms disagree on the number argument")
            }
            number = (found.specifier.valueType, found.argument)
        }
        guard let number else {
            throw CompileFailure("Plural variation must reference the number")
        }
        if number.argument == 1 {
            return .formatted(
                format: "%#@value@",
                variables: ["value": PluralVariable(valueType: number.valueType, forms: forms)]
            )
        }
        return .formatted(
            format: "%\(number.argument)$#@value@",
            variables: ["value": PluralVariable(valueType: number.valueType, forms: forms.mapValues(FormatSpecifier.makingPositional))]
        )
    }

    private static func compileSubstitutions(
        _ format: String,
        _ substitutions: [String: Substitution],
        states: inout [TranslationState]
    ) throws(CompileFailure) -> LocalizedValue {
        var format = format
        var variables: [String: PluralVariable] = [:]
        for (name, substitution) in substitutions {
            guard let plural = substitution.variations.plural else {
                throw CompileFailure("Substitution \(name) has no plural variations")
            }
            let argument: String
            if let position = substitution.argNum {
                format = format.replacingOccurrences(of: "%#@\(name)@", with: "%\(position)$#@\(name)@")
                argument = "%\(position)$\(substitution.formatSpecifier)"
            } else {
                argument = "%\(substitution.formatSpecifier)"
            }
            variables[name] = PluralVariable(
                valueType: substitution.formatSpecifier,
                forms: try forms(plural, states: &states).mapValues { $0.replacingOccurrences(of: "%arg", with: argument) }
            )
        }
        return .formatted(format: format, variables: variables)
    }

    private static func forms(
        _ plural: [String: Node],
        states: inout [TranslationState]
    ) throws(CompileFailure) -> [PluralCategory: String] {
        var forms: [PluralCategory: String] = [:]
        for (name, node) in plural {
            guard let category = PluralCategory(rawValue: name) else {
                throw CompileFailure("Unknown plural category \(name)")
            }
            guard let unit = node.stringUnit, node.variations == nil else {
                throw CompileFailure("Plural form \(name) must be a plain string")
            }
            states.append(unit.translationState)
            forms[category] = unit.value
        }
        return forms
    }
}

extension LocalizedValue {
    fileprivate var isText: Bool {
        if case .text = self { true } else { false }
    }
}

private struct CompileFailure: Error {
    var message: String

    init(_ message: String) {
        self.message = message
    }
}

// MARK: - File format

extension XCStringsReader {
    private struct File: Decodable {
        var sourceLanguage: String
        var strings: [String: StringEntry]
    }

    private struct StringEntry: Decodable {
        var comment: String?
        var extractionState: String?
        var shouldTranslate: Bool?
        var localizations: [String: Node]?
    }

    private struct Node: Decodable {
        var stringUnit: StringUnit?
        var variations: Variations?
        var substitutions: [String: Substitution]?
    }

    private struct StringUnit: Decodable {
        var state: String?
        var value: String

        var translationState: TranslationState {
            state.map(TranslationState.init(rawValue:)) ?? .translated
        }
    }

    private struct Variations: Decodable {
        var plural: [String: Node]?
        var device: [String: Node]?
    }

    private struct Substitution: Decodable {
        var argNum: Int?
        var formatSpecifier: String
        var variations: Variations
    }
}
