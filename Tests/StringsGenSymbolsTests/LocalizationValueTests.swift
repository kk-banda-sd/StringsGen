import Foundation
import Testing

/// Foundation behaviour the generated `defaultValue` relies on.
struct LocalizationValueTests {
    private let english = Locale(identifier: "en_US")

    @Test func literalPercentStaysSingleNextToArguments() {
        let count = 5
        let resource = LocalizedStringResource(
            "stringsgen.tests.missing.percent",
            defaultValue: "100% of \(count, specifier: "%lld")",
            table: "Missing",
            locale: english,
            bundle: .main
        )

        #expect(String(localized: resource) == "100% of 5")
    }

    @Test func specifierKeepsPrecision() {
        let price: Float = 3.5
        let resource = LocalizedStringResource(
            "stringsgen.tests.missing.price",
            defaultValue: "Price: \(price, specifier: "%.2f")",
            table: "Missing",
            locale: english,
            bundle: .main
        )

        #expect(String(localized: resource) == "Price: 3.50")
    }
}
