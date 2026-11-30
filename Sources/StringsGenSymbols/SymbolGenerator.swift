import StringsGenCatalog

/// Generates the Swift file with `LocalizedStringResource` symbols and the `Str` namespace.
public enum SymbolGenerator {
    public struct Table: Sendable {
        /// Table name as Foundation knows it, e.g. `Localizable` for `Localizable.xcstrings`.
        public var name: String
        public var catalog: StringCatalog
        public var source: Source

        public init(name: String, catalog: StringCatalog, source: Source = .stringCatalog) {
            self.name = name
            self.catalog = catalog
            self.source = source
        }
    }

    public enum Source: Sendable {
        /// An `.xcstrings` file: symbols match Xcode's, for manually added strings only.
        case stringCatalog
        /// `.strings` and `.stringsdict` files, which Xcode generates nothing for: every key gets a symbol, and
        /// plural variables stay unlabeled, the way R.swift and SwiftGen call them.
        case stringsFiles
    }

    public struct Configuration: Sendable {
        /// Namespace with `String`-returning accessors for UIKit.
        public var namespace: String
        public var isPublic: Bool
        /// The `.lproj` folder symbols are read from when the source is `.strings` files; `Base` is the fallback.
        public var sourceLanguage: String

        public init(namespace: String = "Str", isPublic: Bool = false, sourceLanguage: String = "en") {
            self.namespace = namespace
            self.isPublic = isPublic
            self.sourceLanguage = sourceLanguage
        }
    }

    /// Runtime hooks the generated resources read; they live in the `StringsGen` module.
    static let localeExpression = ".stringsGen"
    static let bundleExpression = ".stringsGen"

    /// The default table gets top-level symbols; others are nested in a namespace named after the table, as in Xcode.
    static let defaultTable = "Localizable"

    public static func symbols(for table: Table) -> (symbols: [Symbol], diagnostics: [SymbolDiagnostic]) {
        SymbolBuilder.symbols(in: table.catalog, table: table.name, source: table.source)
    }

    public static func source(
        for tables: [Table],
        configuration: Configuration = Configuration()
    ) -> (source: String, diagnostics: [SymbolDiagnostic]) {
        var diagnostics: [SymbolDiagnostic] = []
        var sections: [(table: Table, symbols: [Symbol])] = []
        for table in tables.sorted(by: { order($0.name) < order($1.name) }) {
            let result = symbols(for: table)
            diagnostics += result.diagnostics
            // Catalogs such as InfoPlist.xcstrings hold no manual strings; an empty namespace would be noise.
            if table.name == defaultTable || !result.symbols.isEmpty {
                sections.append((table, result.symbols))
            }
        }
        return (SwiftSource(sections: sections, configuration: configuration).render(), diagnostics)
    }

    private static func order(_ table: String) -> String {
        table == defaultTable ? "" : table
    }
}
