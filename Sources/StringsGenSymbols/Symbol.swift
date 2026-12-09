import Foundation
import StringsGenCatalog

/// One generated accessor: a `LocalizedStringResource` and its `Str` counterpart.
public struct Symbol: Hashable, Sendable {
    public var key: String
    /// Swift identifier, with backticks when it is a keyword.
    public var name: String
    public var parameters: [Parameter]
    /// Contents of the Swift string literal passed as `defaultValue`, interpolations included.
    public var defaultValue: String
    public var comment: String?

    public struct Parameter: Hashable, Sendable {
        /// Argument label; `nil` renders as `_`.
        public var label: String?
        public var name: String
        public var type: String
    }

    /// The declaration after `static var`/`static func`, e.g. `itemsCount(_ arg1: Int)`.
    public var signature: String {
        guard !parameters.isEmpty else { return name }
        let list = parameters.map { parameter in
            switch parameter.label {
            case nil: "_ \(parameter.name): \(parameter.type)"
            case parameter.name: "\(parameter.name): \(parameter.type)"
            case let label?: "\(label) \(parameter.name): \(parameter.type)"
            }
        }
        return "\(name)(\(list.joined(separator: ", ")))"
    }
}

/// A string that gets no symbol; Xcode stops the build for the same cases.
public struct SymbolDiagnostic: Hashable, Sendable, CustomStringConvertible {
    public var table: String
    public var key: String
    public var message: String

    public var description: String {
        "\(table).\(key): \(message)"
    }
}

enum SymbolBuilder {
    static func symbols(
        in catalog: StringCatalog,
        table: String,
        source: SymbolGenerator.Source
    ) -> (symbols: [Symbol], diagnostics: [SymbolDiagnostic]) {
        var symbols: [Symbol] = []
        var diagnostics: [SymbolDiagnostic] = []

        // Xcode only generates symbols for strings added by hand, not for ones extracted from code.
        for (key, entry) in catalog.entries where source == .stringsFiles || entry.extractionState == "manual" {
            do {
                symbols.append(try symbol(key: key, entry: entry, sourceLanguage: catalog.sourceLanguage, source: source))
            } catch {
                diagnostics.append(SymbolDiagnostic(table: table, key: key, message: error.message))
            }
        }

        let keysByName = Dictionary(grouping: symbols, by: \.name).mapValues { $0.map(\.key).sorted() }
        symbols.removeAll { symbol in
            let keys = keysByName[symbol.name] ?? []
            guard keys.count > 1 else { return false }
            let others = keys.filter { $0 != symbol.key }.map { "“\($0)”" }.joined(separator: ", ")
            diagnostics.append(SymbolDiagnostic(table: table, key: symbol.key, message: "Generates the same symbol as \(others)"))
            return true
        }

        symbols.sort { $0.key < $1.key }
        diagnostics.sort { $0.key < $1.key }
        return (symbols, diagnostics)
    }

    private static func symbol(
        key: String,
        entry: StringCatalog.Entry,
        sourceLanguage: String,
        source: SymbolGenerator.Source
    ) throws(SymbolFailure) -> Symbol {
        let name = SymbolName.escaped(try SymbolName.make(for: key))
        // Foundation shows the key itself when a string has no source value.
        let value = entry.localizations[sourceLanguage]?.value ?? .text(key)

        var arguments = Arguments(source: source)
        try arguments.collect(value)
        let parameters = try arguments.parameters()

        return Symbol(
            key: key,
            name: name,
            parameters: parameters,
            defaultValue: defaultValue(for: value, arguments: arguments, parameters: parameters),
            comment: entry.comment
        )
    }

    /// The English text with interpolated arguments. When the text uses arguments out of order,
    /// it falls back to Xcode's argument-only value: interpolation order becomes argument order.
    private static func defaultValue(for value: LocalizedValue, arguments: Arguments, parameters: [Symbol.Parameter]) -> String {
        let format = representative(value)
        guard !parameters.isEmpty else {
            return SwiftLiteral.escaped(format)
        }

        let used = FormatSpecifier.arguments(in: format)
        guard used.map(\.argument) == Array(1...parameters.count) else {
            return parameters.indices
                .map { interpolation(parameters[$0], specifier: arguments.specifiers[$0 + 1]) }
                .joined()
        }

        var result = ""
        var cursor = format.startIndex
        for (specifier, argument) in used {
            result += literal(format[cursor..<specifier.range.lowerBound])
            result += interpolation(parameters[argument - 1], specifier: specifier.withoutPosition)
            cursor = specifier.range.upperBound
        }
        return result + literal(format[cursor...])
    }

    private static func representative(_ value: LocalizedValue) -> String {
        switch value {
        case .text(let text):
            return text
        case .formatted(let format, let variables):
            var result = ""
            var cursor = format.startIndex
            for specifier in FormatSpecifier.scan(format) {
                guard let name = specifier.variable, let variable = variables[name] else { continue }
                result += format[cursor..<specifier.range.lowerBound]
                result += variable.forms[.other] ?? PluralCategory.allCases.reversed().lazy.compactMap { variable.forms[$0] }.first ?? ""
                cursor = specifier.range.upperBound
            }
            return result + format[cursor...]
        case .device(let variants):
            let chosen = variants[.other] ?? DeviceCategory.allCases.lazy.compactMap { variants[$0] }.first
            return chosen.map(representative) ?? ""
        }
    }

    private static func interpolation(_ parameter: Symbol.Parameter, specifier: String?) -> String {
        guard parameter.type != "String", let specifier else {
            return "\\(\(parameter.name))"
        }
        return "\\(\(parameter.name), specifier: \"\(specifier)\")"
    }

    // Interpolated localization values escape `%` themselves, so the format's `%%` becomes `%`.
    private static func literal(_ text: Substring) -> String {
        SwiftLiteral.escaped(text.replacingOccurrences(of: "%%", with: "%"))
    }
}

/// Arguments of a string, by position, gathered from its format and every plural or device form.
struct Arguments {
    /// Whether `.stringsdict` variables name their argument, as substitutions do in a String Catalog.
    var labelsVariables: Bool
    var swiftTypes: [String: String]
    private(set) var types: [Int: String] = [:]
    private(set) var labels: [Int: String] = [:]
    /// First specifier seen for each argument, without position.
    private(set) var specifiers: [Int: String] = [:]

    init(source: SymbolGenerator.Source) {
        labelsVariables = source == .stringCatalog
        swiftTypes = source == .stringCatalog ? Self.xcodeTypes : Self.stringsFileTypes
    }

    mutating func collect(_ value: LocalizedValue) throws(SymbolFailure) {
        switch value {
        case .text(let text):
            try scan(text, startingAt: 1)
        case .formatted(let format, let variables):
            for (specifier, argument) in FormatSpecifier.arguments(in: format) {
                guard let name = specifier.variable else {
                    try record(specifier, argument: argument)
                    continue
                }
                guard let variable = variables[name] else {
                    throw SymbolFailure("Format references unknown variable \(name)")
                }
                if labelsVariables, !Self.isWholePlural(format, variable: name) {
                    labels[argument] = name
                }
                for form in variable.forms.values {
                    try scan(form, startingAt: argument)
                }
                if types[argument] == nil, let valueType = variable.valueType, let type = swiftTypes[valueType] {
                    types[argument] = type
                    specifiers[argument] = "%" + valueType
                }
            }
        case .device(let variants):
            for variant in variants.values {
                try collect(variant)
            }
        }
    }

    func parameters() throws(SymbolFailure) -> [Symbol.Parameter] {
        guard let last = types.keys.max() else { return [] }
        return try (1...last).map { (argument) throws(SymbolFailure) in
            guard let type = types[argument] else {
                throw SymbolFailure("Argument \(argument) is never used")
            }
            let label = labels[argument].map(SymbolName.escaped)
            return Symbol.Parameter(label: label, name: label ?? "arg\(argument)", type: type)
        }
    }

    private mutating func scan(_ format: String, startingAt first: Int) throws(SymbolFailure) {
        for (specifier, argument) in FormatSpecifier.arguments(in: format, startingAt: first) where specifier.variable == nil {
            try record(specifier, argument: argument)
        }
    }

    private mutating func record(_ specifier: FormatSpecifier, argument: Int) throws(SymbolFailure) {
        guard let type = swiftTypes[specifier.valueType] else {
            throw SymbolFailure("Unable to create a Swift type from the format specifier “\(specifier.withoutPosition)”")
        }
        if let existing = types[argument], existing != type {
            throw SymbolFailure("Argument \(argument) is used as both \(existing) and \(type)")
        }
        types[argument] = type
        specifiers[argument] = specifiers[argument] ?? specifier.withoutPosition
    }

    /// A top-level plural compiles to a single `value` variable; Xcode labels its argument `_ argN`.
    private static func isWholePlural(_ format: String, variable: String) -> Bool {
        let specifiers = FormatSpecifier.scan(format)
        return variable == "value"
            && specifiers.count == 1
            && specifiers[0].range == format.startIndex..<format.endIndex
    }

    /// The types Xcode maps format specifiers to; anything else fails the build there too.
    static let xcodeTypes: [String: String] = [
        "d": "Int32", "ld": "Int", "lld": "Int",
        "u": "UInt32", "lu": "UInt", "llu": "UInt",
        "f": "Float", "lf": "Double", "g": "Double",
        "@": "String",
    ]

    /// `.strings` files are shared with Android, which only knows `%d`, so it takes `Int` as with R.swift.
    /// Foundation reads the low half of the 64-bit argument, right for any value that fits in `Int32`.
    static let stringsFileTypes = xcodeTypes.merging(["d": "Int", "i": "Int"]) { $1 }
}
