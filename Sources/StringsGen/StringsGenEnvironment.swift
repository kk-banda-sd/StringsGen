#if canImport(SwiftUI)
import SwiftUI

extension View {
    /// Puts the app language into `\.locale` and `\.layoutDirection`; apply it once, at the root.
    ///
    /// `Text(resource)` takes its language from `\.locale`, not from the resource, so without this
    /// views would keep the system language after ``StringsStore/setLanguage(_:)``.
    public func stringsGenEnvironment(_ store: StringsStore = .shared) -> some View {
        modifier(StringsGenEnvironment(store: store))
    }
}

private struct StringsGenEnvironment: ViewModifier {
    let store: StringsStore

    func body(content: Content) -> some View {
        let locale = store.locale
        let isRightToLeft = locale.language.characterDirection == .rightToLeft
        content
            .environment(\.locale, locale)
            .environment(\.layoutDirection, isRightToLeft ? .rightToLeft : .leftToRight)
            // UIKit-backed lists stay mirrored after a live right-to-left → left-to-right switch;
            // rebuilding the hierarchy fixes it, and state resets only when the direction flips.
            .id(isRightToLeft)
    }
}
#endif
