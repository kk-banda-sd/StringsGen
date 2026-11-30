import Foundation
@testable import StringsGen
import StringsGenCatalog
import Testing

struct TableWriterTests {
    @Test func writesTablesThatReadBackUnchanged() throws {
        let (tables, _) = TableMerger.merge(base: try Fixture.base("Variations"), overlay: try Fixture.download("Crowdin"))
        let bundle = Fixture.temporaryBundle()

        try TableWriter.write(tables, table: "Variations", developmentLanguage: "en", to: bundle)
        let written = try TableReader.read(resourcesAt: bundle, table: "Variations", sourceLanguage: "en").catalog

        for (language, table) in tables {
            #expect(written.table(for: language).mapValues(\.value) == table, "\(language)")
        }
    }

    @Test(arguments: [
        ("ru", "3 элемента", "2 файла в 1 папке", "Only in English"),
        ("en", "3 items", "2 files in 1 folder", "Only in English"),
        // Not in the bundle at all: Foundation falls back to the development language.
        ("fr", "3 items", "2 files in 1 folder", "Only in English"),
    ])
    func foundationFindsStringsInTheWrittenBundle(language: String, items: String, files: String, untranslated: String) throws {
        let (tables, _) = TableMerger.merge(base: try Fixture.base("Localizable"), overlay: try Fixture.download("Crowdin"))
        let url = Fixture.temporaryBundle()
        try TableWriter.write(tables, table: "Localizable", developmentLanguage: "en", to: url)

        let locale = Locale(identifier: language)
        func string(_ key: StaticString, _ defaultValue: String.LocalizationValue) -> String {
            String(localized: LocalizedStringResource(key, defaultValue: defaultValue, table: "Localizable", locale: locale, bundle: .atURL(url)))
        }

        #expect(string("items.count", "\(3) items [d]") == items)
        #expect(string("files.in.folders", "\(2) files in \(1) folders [d]") == files)
        #expect(string("untranslated.key", "Only in English [d]") == untranslated)
    }
}
