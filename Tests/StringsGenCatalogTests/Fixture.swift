import Foundation
import StringsGenCatalog
import Testing

/// Test data in `Fixtures/`. `Compiled/<Name>` holds Apple's output for `<Name>.xcstrings`, regenerated with
/// `xcrun xcstringstool compile Fixtures/<Name>.xcstrings -o Fixtures/Compiled/<Name>`.
enum Fixture {
    static func data(_ path: String) throws -> Data {
        try Data(contentsOf: root().appending(path: path))
    }

    static func compiledLanguages(_ name: String) throws -> Set<String> {
        let folder = try root().appending(path: "Compiled/\(name)", directoryHint: .isDirectory)
        let items = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        return Set(items.filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(".lproj".count)) })
    }

    static func compiledTable(_ name: String, language: String) throws -> [String: StringCatalog.Localization] {
        let base = "Compiled/\(name)/\(language).lproj/\(name)"
        let result = try StringsTableReader.read(
            strings: try? data(base + ".strings"),
            stringsdict: try? data(base + ".stringsdict")
        )
        #expect(result.issues.isEmpty)
        return result.table
    }

    private static func root() throws -> URL {
        try #require(Bundle.module.resourceURL).appending(path: "Fixtures", directoryHint: .isDirectory)
    }
}
