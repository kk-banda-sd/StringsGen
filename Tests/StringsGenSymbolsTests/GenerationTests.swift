import Foundation
import StringsGenSymbols
import Testing

struct GenerationTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "StringsGenTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    @Test func parsesArguments() throws {
        let generation = try Generation(arguments: ["--output", "/out/S.swift", "--config", "/c.json", "/a.xcstrings", "/b.xcstrings"])

        #expect(generation.output.path == "/out/S.swift")
        #expect(generation.configuration?.path == "/c.json")
        #expect(generation.inputs.map(\.path) == ["/a.xcstrings", "/b.xcstrings"])
    }

    @Test(arguments: [
        ["/a.xcstrings"],
        ["--output", "/out/S.swift"],
        ["--output"],
        ["--verbose", "--output", "/out/S.swift", "/a.xcstrings"],
    ])
    func rejectsBadArguments(arguments: [String]) {
        #expect(throws: Generation.UsageError.self) {
            try Generation(arguments: arguments)
        }
    }

    @Test func writesSourceOnlyWhenItChanges() throws {
        let catalog = try write(catalogData(["title": "Title"]), to: "Localizable.xcstrings")
        let output = directory.appending(path: "Generated/StringsGen.swift")
        let generation = Generation(inputs: [catalog], output: output)

        #expect(try generation.run().isEmpty)
        let source = try String(contentsOf: output, encoding: .utf8)
        #expect(source.contains("static var title: LocalizedStringResource {"))

        let past = Date(timeIntervalSince1970: 0)
        try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: output.path)
        _ = try generation.run()
        #expect(try modificationDate(of: output) == past)

        _ = try write(catalogData(["title": "Title", "subtitle": "Subtitle"]), to: "Localizable.xcstrings")
        _ = try generation.run()
        #expect(try modificationDate(of: output) != past)
    }

    @Test func reportsErrorsAgainstTheirCatalog() throws {
        let catalog = try write(catalogData(["Type": "Type", "valid": "Valid"]), to: "Localizable.xcstrings")
        let messages = try Generation(inputs: [catalog], output: directory.appending(path: "S.swift")).run()

        #expect(messages.map(\.severity) == [.error])
        #expect(messages.first?.description.hasPrefix("\(catalog.path(percentEncoded: false)): error: Type: ") == true)
    }

    @Test func readsConfiguration() throws {
        let catalog = try write(catalogData(["title": "Title"]), to: "Localizable.xcstrings")
        let configuration = try write(Data(#"{"namespace": "L10n", "public": true}"#.utf8), to: "stringsgen.json")
        let output = directory.appending(path: "S.swift")

        _ = try Generation(inputs: [catalog], configuration: configuration, output: output).run()
        let source = try String(contentsOf: output, encoding: .utf8)

        #expect(source.contains("nonisolated public enum L10n {"))
    }

    @Test func omitsCatalogsWithoutManualStrings() throws {
        let localizable = try write(catalogData(["title": "Title"]), to: "Localizable.xcstrings")
        let infoPlist = try write(catalogData(["CFBundleName": "App"], manual: false), to: "InfoPlist.xcstrings")
        let output = directory.appending(path: "S.swift")

        _ = try Generation(inputs: [localizable, infoPlist], output: output).run()

        #expect(try !String(contentsOf: output, encoding: .utf8).contains("InfoPlist"))
    }

    @Test func generatesSymbolsForEveryKeyOfStringsFiles() throws {
        let strings = try write("""
            /* Home tab */
            "tab.bar.home" = "Home";
            "greeting.name" = "Hello, %@!";
            """, to: "en.lproj/Localizable.strings")
        let stringsdict = try write(PropertyListSerialization.data(fromPropertyList: ["items.count": [
            "NSStringLocalizedFormatKey": "%#@items@",
            "items": [
                "NSStringFormatSpecTypeKey": "NSStringPluralRuleType",
                "NSStringFormatValueTypeKey": "lld",
                "one": "%lld item",
                "other": "%lld items",
            ],
        ]], format: .xml, options: 0), to: "en.lproj/Localizable.stringsdict")
        let german = try write(#""tab.bar.home" = "Start";"#, to: "de.lproj/Localizable.strings")

        let (source, messages) = try generate([strings, stringsdict, german])

        #expect(messages.isEmpty)
        #expect(source.contains("static var tabBarHome: LocalizedStringResource {"))
        #expect(source.contains(#"defaultValue: "Home","#))
        #expect(source.contains("static func greetingName(_ arg1: String) -> LocalizedStringResource {"))
        // Unlike a catalog substitution, a .stringsdict variable does not become an argument label.
        #expect(source.contains("static func itemsCount(_ arg1: Int) -> LocalizedStringResource {"))
        #expect(source.contains(#"defaultValue: "\(arg1, specifier: "%lld") items","#))
    }

    @Test func takesIntForPlainIntegerSpecifiersOfStringsFiles() throws {
        let strings = try write(#""seats.left" = "%d seats left, %i booked";"#, to: "en.lproj/Localizable.strings")
        let stringsdict = try write(PropertyListSerialization.data(fromPropertyList: ["days.count": [
            "NSStringLocalizedFormatKey": "%#@days@",
            "days": [
                "NSStringFormatSpecTypeKey": "NSStringPluralRuleType",
                "NSStringFormatValueTypeKey": "d",
                "one": "%d day",
                "other": "%d days",
            ],
        ]], format: .xml, options: 0), to: "en.lproj/Localizable.stringsdict")

        let (source, messages) = try generate([strings, stringsdict])

        #expect(messages.isEmpty)
        #expect(source.contains("static func seatsLeft(_ arg1: Int, _ arg2: Int) -> LocalizedStringResource {"))
        #expect(source.contains(#"defaultValue: "\(arg1, specifier: "%d") seats left, \(arg2, specifier: "%i") booked","#))
        #expect(source.contains("static func daysCount(_ arg1: Int) -> LocalizedStringResource {"))
    }

    @Test func readsBaseWhenTheSourceLanguageHasNoFolderAndSkipsInfoPlist() throws {
        let base = try write(#""title" = "Title";"#, to: "Base.lproj/Localizable.strings")
        let infoPlist = try write(#""CFBundleDisplayName" = "App";"#, to: "en.lproj/InfoPlist.strings")

        let (source, messages) = try generate([base, infoPlist])

        #expect(messages.isEmpty)
        #expect(source.contains("static var title: LocalizedStringResource {"))
        #expect(!source.contains("InfoPlist"))
    }

    @Test func readsTheConfiguredSourceLanguage() throws {
        let english = try write(#""title" = "Title";"#, to: "en.lproj/Localizable.strings")
        let german = try write(#""title" = "Titel";"#, to: "de.lproj/Localizable.strings")
        let configuration = try write(#"{"sourceLanguage": "de"}"#, to: "stringsgen.json")

        let (source, _) = try generate([english, german], configuration: configuration)

        #expect(source.contains(#"defaultValue: "Titel","#))
    }

    @Test func rejectsATableDefinedTwice() throws {
        let catalog = try write(catalogData(["title": "Title"]), to: "Localizable.xcstrings")
        let strings = try write(#""title" = "Title";"#, to: "en.lproj/Localizable.strings")

        let (_, messages) = try generate([catalog, strings])

        #expect(messages.map(\.severity) == [.error])
        #expect(messages.first?.text.hasPrefix("Table Localizable is also defined in") == true)
    }

    // MARK: - Helpers

    private func catalogData(_ strings: [String: String], manual: Bool = true) throws -> Data {
        let entries = strings.mapValues { value -> [String: Any] in
            var entry: [String: Any] = ["localizations": ["en": ["stringUnit": ["state": "translated", "value": value]]]]
            if manual {
                entry["extractionState"] = "manual"
            }
            return entry
        }
        return try JSONSerialization.data(withJSONObject: ["sourceLanguage": "en", "version": "1.0", "strings": entries])
    }

    private func write(_ data: Data, to name: String) throws -> URL {
        let url = directory.appending(path: name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    private func write(_ text: String, to name: String) throws -> URL {
        try write(Data(text.utf8), to: name)
    }

    private func generate(_ inputs: [URL], configuration: URL? = nil) throws -> (source: String, messages: [Generation.Message]) {
        let output = directory.appending(path: "S.swift")
        let messages = try Generation(inputs: inputs, configuration: configuration, output: output).run()
        return (try String(contentsOf: output, encoding: .utf8), messages)
    }

    private func modificationDate(of url: URL) throws -> Date? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }
}
