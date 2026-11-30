import Foundation

// Generated symbols pass these, so every resource reads the shared store and is observed through it.

extension LocalizedStringResource.BundleDescription {
    /// The installed strings bundle, or the app bundle when installing failed.
    public static var stringsGen: Self {
        StringsStore.shared.bundleURL.map { .atURL($0) } ?? .main
    }
}

extension Locale {
    /// The app language with the device region.
    public static var stringsGen: Locale {
        StringsStore.shared.locale
    }
}
