import Foundation
import StringsGenCatalog
import Testing

struct StringsTableReaderTests {
    @Test(arguments: ["Legacy/utf8.strings", "Legacy/utf16.strings"])
    func readsTextStrings(path: String) throws {
        let (table, issues) = try StringsTableReader.read(strings: Fixture.data(path), stringsdict: nil)

        #expect(issues.isEmpty)
        #expect(table.mapValues(\.value) == [
            "tab.bar.home": .text("Главная"),
            "multi": .text("Line 1\nLine 2"),
            "quote": .text("Say \"hi\""),
        ])
        #expect(table.values.allSatisfy { $0.state == .translated })
    }

    @Test func prefersStringsdictOverStrings() throws {
        let (table, _) = try StringsTableReader.read(
            strings: plist(["items.count": "ignored", "title": "Title"]),
            stringsdict: plist(["items.count": [
                "NSStringLocalizedFormatKey": "%#@value@",
                "value": [
                    "NSStringFormatSpecTypeKey": "NSStringPluralRuleType",
                    "NSStringFormatValueTypeKey": "lld",
                    "one": "%lld item",
                    "other": "%lld items",
                ],
            ]])
        )

        #expect(table.mapValues(\.value) == [
            "items.count": .formatted(
                format: "%#@value@",
                variables: ["value": PluralVariable(valueType: "lld", forms: [.one: "%lld item", .other: "%lld items"])]
            ),
            "title": .text("Title"),
        ])
    }

    @Test func takesDeviceFallbackFromStrings() throws {
        let (table, _) = try StringsTableReader.read(
            strings: plist(["hint": "Select here"]),
            stringsdict: plist(["hint": ["NSStringDeviceSpecificRuleType": ["iphone": "Tap here", "mac": "Click here"]]])
        )

        #expect(table["hint"]?.value == .device([
            .iphone: .text("Tap here"),
            .mac: .text("Click here"),
            .other: .text("Select here"),
        ]))
    }

    @Test func skipsUnsupportedRulesAndKeepsStringsValue() throws {
        let (table, issues) = try StringsTableReader.read(
            strings: plist(["width": "Fallback"]),
            stringsdict: plist(["width": [
                "NSStringLocalizedFormatKey": "%#@value@",
                "value": ["NSStringFormatSpecTypeKey": "NSStringVariableWidthRuleType", "1": "Short"],
            ]])
        )

        #expect(issues.map(\.key) == ["width"])
        #expect(table["width"]?.value == .text("Fallback"))
    }

    @Test func treatsEmptyFilesAsEmptyTables() throws {
        let (table, issues) = try StringsTableReader.read(strings: Data(), stringsdict: nil)
        #expect(table.isEmpty)
        #expect(issues.isEmpty)
    }

    @Test func rejectsNonDictionaryRoot() {
        #expect(throws: CatalogReadError.unexpectedRoot(expected: "dictionary")) {
            try StringsTableReader.read(strings: plist(["a", "b"]), stringsdict: nil)
        }
    }

    private func plist(_ value: Any) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
    }
}
