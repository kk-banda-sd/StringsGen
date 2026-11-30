import Foundation
@testable import StringsGen
import StringsGenCatalog
import Testing

/// `Base/<Table>` stands in for an app bundle with Xcode-compiled tables; the `.xcstrings` files are Crowdin downloads.
enum Fixture {
    static func base(_ table: String) throws -> StringCatalog {
        let result = try TableReader.read(resourcesAt: resources(table), table: table, sourceLanguage: "en")
        #expect(result.issues.isEmpty)
        return result.catalog
    }

    /// The folder that plays the app's resources for `table`.
    static func resources(_ table: String) throws -> URL {
        try root().appending(path: "Base/\(table)", directoryHint: .isDirectory)
    }

    static func download(_ name: String) throws -> StringCatalog {
        try XCStringsReader.read(data("\(name).xcstrings")).catalog
    }

    static func data(_ path: String) throws -> Data {
        try Data(contentsOf: root().appending(path: path))
    }

    static func temporaryBundle() -> URL {
        // A fresh path every time: Foundation caches bundles by path.
        FileManager.default.temporaryDirectory.appending(path: "StringsGenTests-\(UUID().uuidString).bundle", directoryHint: .isDirectory)
    }

    private static func root() throws -> URL {
        try #require(Bundle.module.resourceURL).appending(path: "Fixtures", directoryHint: .isDirectory)
    }
}
