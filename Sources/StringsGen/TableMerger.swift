import Foundation
import StringsGenCatalog

/// Builds the tables the runtime installs: the app's own strings as the base, downloaded translations on top.
///
/// Every language gets every key of the source table, because Foundation never falls back to another
/// language for a single missing key — it shows the symbol's `defaultValue` instead.
enum TableMerger {
    static func merge(
        base: StringCatalog,
        overlay: StringCatalog?
    ) -> (tables: [String: [String: LocalizedValue]], issues: [CatalogIssue]) {
        let sourceLanguage = base.sourceLanguage
        var issues: [CatalogIssue] = []

        let baseSource = base.table(for: sourceLanguage)
        // The app's own source strings define the keys and the arguments its code passes.
        let reference = baseSource.isEmpty ? (overlay?.table(for: sourceLanguage) ?? [:]) : baseSource

        var source: [String: LocalizedValue] = [:]
        for (key, localization) in reference {
            let expected = localization.value
            source[key] = accepted(overlay?.entries[key]?.localizations[sourceLanguage], against: expected, key: key, language: sourceLanguage, issues: &issues) ?? expected
        }

        let languages = base.languages.union(overlay?.languages ?? []).subtracting([sourceLanguage])
        var tables = [sourceLanguage: source]
        for language in languages {
            var table: [String: LocalizedValue] = [:]
            var translated = 0
            for (key, expected) in source {
                let downloaded = accepted(overlay?.entries[key]?.localizations[language], against: expected, key: key, language: language, issues: &issues)
                let bundled = shipped(base.entries[key]?.localizations[language], key: key, source: expected)
                if let value = downloaded ?? bundled {
                    table[key] = value
                    translated += 1
                } else {
                    table[key] = expected
                }
            }
            // A language with nothing translated would only duplicate the source; leaving it out lets Foundation fall back.
            if translated > 0 {
                tables[language] = table
            }
        }

        issues.sort { ($0.key, $0.language ?? "") < ($1.key, $1.language ?? "") }
        return (tables, issues)
    }

    /// A downloaded value, when it is finished and safe to format with the source's arguments.
    private static func accepted(
        _ localization: StringCatalog.Localization?,
        against source: LocalizedValue,
        key: String,
        language: String,
        issues: inout [CatalogIssue]
    ) -> LocalizedValue? {
        guard let localization, localization.state == .translated else { return nil }
        let value = fixingLiteralNewlines(localization.value, source: source)
            .resizingIntegers(to: source.argumentKinds() ?? [:])
        guard let reason = incompatibility(of: value, with: source) else { return value }
        issues.append(CatalogIssue(key: key, language: language, message: reason))
        return nil
    }

    /// A value compiled into the app, minus the `key = key` entries Xcode writes for untranslated varied strings.
    private static func shipped(_ localization: StringCatalog.Localization?, key: String, source: LocalizedValue) -> LocalizedValue? {
        guard let value = localization?.value else { return nil }
        if value == .text(key), source != .text(key) {
            return nil
        }
        return value
    }

    /// Why `value` cannot be formatted with the arguments `source` is given, or `nil` when it can.
    /// A translation may leave arguments out (a plural form without the number), but not add or retype them.
    private static func incompatibility(of value: LocalizedValue, with source: LocalizedValue) -> String? {
        guard let kinds = value.argumentKinds() else {
            return "References a variable it does not define, or reads one argument as two types"
        }
        let expected = source.argumentKinds() ?? [:]
        for (argument, kind) in kinds.sorted(by: { $0.key < $1.key }) where expected[argument] != kind {
            return "Argument \(argument) does not match the source string"
        }
        return nil
    }

    /// Some exports turn a line break into the two characters `\n`; restore it unless the source means them literally.
    private static func fixingLiteralNewlines(_ value: LocalizedValue, source: LocalizedValue) -> LocalizedValue {
        guard !source.containsLiteralNewline else { return value }
        return value.mapStrings { $0.replacingOccurrences(of: "\\n", with: "\n") }
    }
}

extension LocalizedValue {
    fileprivate var containsLiteralNewline: Bool {
        var found = false
        _ = mapStrings { text in
            found = found || text.contains("\\n")
            return text
        }
        return found
    }

    /// Gives integer specifiers the size the source reads the argument as. Translations keep `%lld` after the
    /// source moves to `%d` for Android, or the other way round; formatting them as they are would misread the argument.
    fileprivate func resizingIntegers(to kinds: [Int: ArgumentKind]) -> LocalizedValue {
        switch self {
        case .text(let text):
            return .text(Self.resizingIntegers(in: text, startingAt: 1, to: kinds))
        case .formatted(let format, let variables):
            var resized = variables
            for (specifier, argument) in FormatSpecifier.arguments(in: format) {
                guard let name = specifier.variable, let variable = variables[name] else { continue }
                resized[name] = PluralVariable(
                    valueType: variable.valueType.map { String(Self.resizingIntegers(in: "%" + $0, startingAt: argument, to: kinds).dropFirst()) },
                    forms: variable.forms.mapValues { Self.resizingIntegers(in: $0, startingAt: argument, to: kinds) }
                )
            }
            return .formatted(format: Self.resizingIntegers(in: format, startingAt: 1, to: kinds), variables: resized)
        case .device(let variants):
            return .device(variants.mapValues { $0.resizingIntegers(to: kinds) })
        }
    }

    private static func resizingIntegers(in format: String, startingAt first: Int, to kinds: [Int: ArgumentKind]) -> String {
        let integers: Set<ArgumentKind> = [.int32, .int64]
        var result = ""
        var cursor = format.startIndex
        for (specifier, argument) in FormatSpecifier.arguments(in: format, startingAt: first) where specifier.variable == nil {
            let kind = ArgumentKind(specifier)
            guard let wanted = kinds[argument], wanted != kind, integers.contains(kind), integers.contains(wanted) else { continue }
            var resized = specifier
            resized.length = wanted == .int64 ? "ll" : ""
            result += format[cursor..<specifier.range.lowerBound]
            result += (specifier.position.map { "%\($0)$" } ?? "%") + resized.withoutPosition.dropFirst()
            cursor = specifier.range.upperBound
        }
        return result + format[cursor...]
    }

    fileprivate func mapStrings(_ transform: (String) -> String) -> LocalizedValue {
        switch self {
        case .text(let text):
            .text(transform(text))
        case .formatted(let format, let variables):
            .formatted(
                format: transform(format),
                variables: variables.mapValues { PluralVariable(valueType: $0.valueType, forms: $0.forms.mapValues(transform)) }
            )
        case .device(let variants):
            .device(variants.mapValues { $0.mapStrings(transform) })
        }
    }
}
