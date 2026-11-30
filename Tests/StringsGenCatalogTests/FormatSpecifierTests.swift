import StringsGenCatalog
import Testing

struct FormatSpecifierTests {
    @Test func readsPositionsAndTypes() {
        let specifiers = FormatSpecifier.scan("%1$@ invited %2$@, price %.2f, %lld items")

        #expect(specifiers.map(\.position) == [1, 2, nil, nil])
        #expect(specifiers.map(\.valueType) == ["@", "@", "f", "lld"])
        #expect(specifiers[2].precision == "2")
        #expect(specifiers.map(\.isNumeric) == [false, false, true, true])
    }

    @Test func readsStringsdictVariables() {
        let specifiers = FormatSpecifier.scan("%1$#@files@ in %2$#@folders@")

        #expect(specifiers.map(\.variable) == ["files", "folders"])
        #expect(specifiers.map(\.position) == [1, 2])
    }

    @Test(arguments: ["100%% done", "100% sure", "50%", "no specifiers"])
    func ignoresLiteralPercentSigns(text: String) {
        #expect(FormatSpecifier.scan(text).isEmpty)
    }

    @Test func numbersArgumentsInOrderUnlessPositional() {
        #expect(FormatSpecifier.arguments(in: "%@: %lld files in %@").map(\.argument) == [1, 2, 3])
        #expect(FormatSpecifier.arguments(in: "%2$@ has %1$lld cats").map(\.argument) == [2, 1])
    }

    @Test(arguments: [
        ("%@: %lld files in %@", "%1$@: %2$lld files in %3$@"),
        ("100%% of %d", "100%% of %1$d"),
        ("%2$@ has %1$lld cats", "%2$@ has %1$lld cats"),
        ("no specifiers", "no specifiers"),
    ])
    func makesSpecifiersPositional(input: String, expected: String) {
        #expect(FormatSpecifier.makingPositional(input) == expected)
    }
}
