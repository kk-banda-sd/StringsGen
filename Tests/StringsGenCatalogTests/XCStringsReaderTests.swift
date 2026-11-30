import Foundation
import StringsGenCatalog
import Testing

struct XCStringsReaderTests {
    @Test(arguments: ["Localizable", "Crowdin", "Variations", "Plurals"])
    func matchesXcodeCompiler(name: String) throws {
        let (catalog, issues) = try XCStringsReader.read(Fixture.data("\(name).xcstrings"))
        #expect(issues.isEmpty)
        let languages = try Fixture.compiledLanguages(name)
        #expect(catalog.languages == languages)

        for language in languages {
            let actual = catalog.table(for: language).mapValues(\.value)
            // For varied strings a language lacks, xcstringstool writes key = key into `.strings`; that is no translation.
            let expected = try Fixture.compiledTable(name, language: language)
                .filter { key, localization in actual[key] != nil || localization.value != .text(key) }
                .mapValues(\.value)
            #expect(actual == expected, "\(name) [\(language)]")
        }
    }

    @Test func movesNumberToItsPositionWhenItIsNotFirst() throws {
        let (catalog, _) = try XCStringsReader.read(Fixture.data("Plurals.xcstrings"))

        let value = catalog.entries["mixed"]?.localizations["en"]?.value
        #expect(value == .formatted(
            format: "%2$#@value@",
            variables: ["value": PluralVariable(valueType: "lld", forms: [.one: "%1$@: one file", .other: "%1$@: %2$lld files"])]
        ))
    }

    @Test func reportsLeastFinishedState() throws {
        let (variations, _) = try XCStringsReader.read(Fixture.data("Variations.xcstrings"))
        let german = variations.table(for: "de").mapValues(\.state)
        #expect(german["state.new"] == .new)
        #expect(german["state.review"] == .needsReview)
        #expect(german["state.stale"] == .stale)
        #expect(variations.entries["state.new"]?.localizations["en"]?.state == .translated)
        #expect(variations.entries["device.title"]?.localizations["de"]?.state == .needsReview)

        let (crowdin, _) = try XCStringsReader.read(Fixture.data("Crowdin.xcstrings"))
        #expect(crowdin.entries["untranslated.key"]?.localizations["ru"]?.state == .new)
        #expect(crowdin.entries["files.in.folders"]?.localizations["ru"]?.state == .translated)
    }

    @Test func keepsEntryMetadata() throws {
        let (localizable, _) = try XCStringsReader.read(Fixture.data("Localizable.xcstrings"))
        let home = try #require(localizable.entries["tab.bar.home"])
        #expect(home.comment == "Test: plain dotted key.")
        #expect(home.extractionState == "manual")
        #expect(home.shouldTranslate)

        let (variations, _) = try XCStringsReader.read(Fixture.data("Variations.xcstrings"))
        #expect(variations.entries["untranslatable"]?.shouldTranslate == false)
        #expect(variations.entries["Extracted literal"]?.localizations.isEmpty == true)
    }

    @Test func skipsWhatXcodeRejects() throws {
        let (catalog, issues) = try XCStringsReader.read(Fixture.data("Invalid.xcstrings"))
        #expect(issues.map(\.key) == ["no.number", "two.numbers", "varied.fallback"])
        #expect(issues.allSatisfy { $0.language == "en" })
        #expect(catalog.table(for: "en").keys.sorted() == ["valid"])
    }
}
