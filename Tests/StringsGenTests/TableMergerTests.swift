@testable import StringsGen
import StringsGenCatalog
import Testing

struct TableMergerTests {
    @Test func putsDownloadedTranslationsOverTheAppStrings() throws {
        let overlay = try Fixture.download("Crowdin")
        let (tables, issues) = TableMerger.merge(base: try Fixture.base("Localizable"), overlay: overlay)

        let english = try #require(tables["en"])
        let russian = try #require(tables["ru"])
        #expect(Set(tables.keys) == ["en", "ru"])
        #expect(Set(russian.keys) == Set(english.keys))
        #expect(russian["tab.bar.home"] == .text("Главная"))
        #expect(russian["files.in.folders"] == overlay.entries["files.in.folders"]?.localizations["ru"]?.value)
        // Untranslated in Crowdin (state "new"), so English stays.
        #expect(russian["untranslated.key"] == english["untranslated.key"])
        // Translated with `%@` for a `%lld` argument, so rejected.
        #expect(russian["broken.specifier"] == english["broken.specifier"])
        #expect(issues.map(\.key) == ["broken.specifier"])
    }

    @Test func rejectsTranslationsThatLostTheirSubstitutions() throws {
        let (tables, issues) = TableMerger.merge(
            base: try Fixture.base("Localizable"),
            overlay: try Fixture.download("CrowdinWithoutSubstitutions")
        )

        #expect(tables["ru"]?["files.in.folders"] == tables["en"]?["files.in.folders"])
        #expect(issues.contains { $0.key == "files.in.folders" && $0.language == "ru" })
    }

    @Test func ignoresPlaceholdersXcodeWritesForUntranslatedStrings() throws {
        let (tables, _) = TableMerger.merge(base: try Fixture.base("Variations"), overlay: nil)

        // Xcode compiles "price.plural" = "price.plural" into de.lproj because German has no translation.
        #expect(tables["de"]?["price.plural"] == tables["en"]?["price.plural"])
        #expect(tables["de"]?["device.title"] == .device([.iphone: .text("Hier tippen"), .other: .text("Hier auswählen")]))
    }

    @Test func restoresLiteralNewlines() throws {
        let overlay = StringCatalog(sourceLanguage: "en", tables: [
            "ru": ["multiline.text": .init(.text("Первая строка\\nВторая строка"))],
        ])
        let (tables, _) = TableMerger.merge(base: try Fixture.base("Localizable"), overlay: overlay)

        #expect(tables["ru"]?["multiline.text"] == .text("Первая строка\nВторая строка"))
    }

    @Test func allowsLeavingArgumentsOutButNotRetypingThem() throws {
        let plural = LocalizedValue.formatted(format: "%#@value@", variables: ["value": PluralVariable(
            valueType: "lld",
            forms: [.one: "Один элемент", .few: "%lld элемента", .many: "%lld элементов", .other: "%lld элемента"]
        )])
        let overlay = StringCatalog(sourceLanguage: "en", tables: [
            "ru": [
                "items.count": .init(plural),
                "greeting.name": .init(.text("Привет, %d!")),
            ],
        ])
        let (tables, issues) = TableMerger.merge(base: try Fixture.base("Localizable"), overlay: overlay)

        #expect(tables["ru"]?["items.count"] == plural)
        #expect(tables["ru"]?["greeting.name"] == tables["en"]?["greeting.name"])
        #expect(issues.map(\.key) == ["greeting.name"])
    }

    @Test func givesTranslationsTheSourcesIntegerSize() throws {
        func plural(_ valueType: String, _ forms: [PluralCategory: String]) -> LocalizedValue {
            .formatted(format: "%1$#@days@ from %2$@", variables: ["days": PluralVariable(valueType: valueType, forms: forms)])
        }
        let base = StringCatalog(sourceLanguage: "en", tables: ["en": [
            "days": .init(plural("d", [.one: "%d day", .other: "%d days"])),
            "seats": .init(.text("%d of %lld seats")),
        ]])
        let overlay = StringCatalog(sourceLanguage: "en", tables: ["ru": [
            "days": .init(plural("lld", [.one: "%lld день", .few: "%lld дня", .other: "%lld дней"])),
            "seats": .init(.text("%2$d мест, занято %1$lld")),
        ]])

        let (tables, issues) = TableMerger.merge(base: base, overlay: overlay)

        #expect(issues.isEmpty)
        #expect(tables["ru"]?["days"] == plural("d", [.one: "%d день", .few: "%d дня", .other: "%d дней"]))
        #expect(tables["ru"]?["seats"] == .text("%2$lld мест, занято %1$d"))
    }

    @Test func leavesOutLanguagesWithNothingTranslated() throws {
        let overlay = StringCatalog(sourceLanguage: "en", tables: [
            "de": ["tab.bar.home": .init(.text("Home"), state: .new)],
        ])
        let (tables, _) = TableMerger.merge(base: try Fixture.base("Localizable"), overlay: overlay)

        #expect(Set(tables.keys) == ["en"])
    }

    @Test func takesCorrectedSourceTextFromTheDownload() throws {
        let overlay = StringCatalog(sourceLanguage: "en", tables: [
            "en": [
                "tab.bar.home": .init(.text("Home page")),
                "greeting.name": .init(.text("Hello, %lld!")),
            ],
        ])
        let (tables, issues) = TableMerger.merge(base: try Fixture.base("Localizable"), overlay: overlay)

        #expect(tables["en"]?["tab.bar.home"] == .text("Home page"))
        #expect(tables["en"]?["greeting.name"] == .text("Hello, %@!"))
        #expect(issues.map(\.key) == ["greeting.name"])
    }
}
