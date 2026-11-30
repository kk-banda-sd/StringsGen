import Foundation
import StringsGenCatalog
import StringsGenSymbols
import Testing

/// `Fixtures/Xcode` holds Xcode's own symbols, regenerated with
/// `xcrun xcstringstool generate-symbols Fixtures/<Name>.xcstrings -o Fixtures/Xcode -l swift`.
struct XcodeParityTests {
    @Test(arguments: ["Localizable", "Symbols"])
    func matchesXcodeSymbolNamesAndParameters(name: String) throws {
        let (symbols, diagnostics) = try SymbolGenerator.symbols(for: table(name))
        #expect(diagnostics.isEmpty)

        let ours = Dictionary(uniqueKeysWithValues: symbols.map { ($0.key, $0.signature) })
        let xcode = try xcodeSignatures(in: text("Xcode/GeneratedStringSymbols_\(name).swift"))
        #expect(ours == xcode)
    }

    @Test func rejectsWhatXcodeRejects() throws {
        let (symbols, diagnostics) = try SymbolGenerator.symbols(for: table("SymbolErrors"))

        #expect(Set(diagnostics.map(\.key)) == [
            "Type", "self", "Protocol",
            "a.b", "aB", "a_b", "a/b\\c", "a+b=c",
            "fmt.s", "fmt.e", "fmt.c", "fmt.x", "fmt.i", "fmt.qd", "fmt.lx", "fmt.p", "fmt.Lf", "fmt.lli", "fmt.hd",
            "fmt.zd", "fmt.hhd",
        ])
        #expect(symbols.map(\.key) == ["valid"])
    }

    private func table(_ name: String) throws -> SymbolGenerator.Table {
        let data = try Data(contentsOf: fixtures().appending(path: "\(name).xcstrings"))
        return SymbolGenerator.Table(name: name, catalog: try XCStringsReader.read(data).catalog)
    }

    private func text(_ path: String) throws -> String {
        try String(contentsOf: fixtures().appending(path: path), encoding: .utf8)
    }

    private func fixtures() throws -> URL {
        try #require(Bundle.module.resourceURL).appending(path: "Fixtures", directoryHint: .isDirectory)
    }

    /// Key → declaration after `static var`/`static func`, read from Xcode's generated file.
    private func xcodeSignatures(in source: String) -> [String: String] {
        var signatures: [String: String] = [:]
        var key: String?
        for line in source.split(separator: "\n") {
            if let match = line.firstMatch(of: /Localized string for key “(.*)” in table/) {
                key = String(match.1)
            } else if let current = key, let match = line.firstMatch(of: /static var (.+): LocalizedStringResource \{/) {
                signatures[current] = String(match.1)
                key = nil
            } else if let current = key, let match = line.firstMatch(of: /static func (.+) -> LocalizedStringResource \{/) {
                signatures[current] = String(match.1)
                key = nil
            }
        }
        return signatures
    }
}
