// 
// GeneratedStringSymbols_Localizable.swift
// Auto-Generated symbols for localized strings defined in “Localizable.xcstrings”.
// 

import Foundation

#if SWIFT_PACKAGE
private nonisolated let resourceBundle = Foundation.Bundle.module
@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
private nonisolated let resourceBundleDescription = LocalizedStringResource.BundleDescription.atURL(resourceBundle.bundleURL)
#else

private class ResourceBundleClass {}
@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
private nonisolated let resourceBundleDescription = LocalizedStringResource.BundleDescription.forClass(ResourceBundleClass.self)
#endif

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
nonisolated extension LocalizedStringResource {
    /**
     Test: symbol naming for a key with a space and capitals.
     
     Localized string for key “Sign In” in table “Localizable.xcstrings”.
     */
    static var signIn: LocalizedStringResource {
        LocalizedStringResource("Sign In", table: "Localizable", bundle: resourceBundleDescription)
    }

    /**
     Test: the translation deliberately uses a different specifier and must be rejected.
     
     Localized string for key “broken.specifier” in table “Localizable.xcstrings”.
     */
    static func brokenSpecifier(_ arg1: Int) -> LocalizedStringResource {
        LocalizedStringResource("broken.specifier", defaultValue: "\(arg1, specifier: "%lld")", table: "Localizable", bundle: resourceBundleDescription)
    }

    /**
     Test: two plural substitutions with positional arguments.
     
     Localized string for key “files.in.folders” in table “Localizable.xcstrings”.
     */
    static func filesInFolders(files: Int, folders: Int) -> LocalizedStringResource {
        LocalizedStringResource("files.in.folders", defaultValue: "\(files, specifier: "%lld")\(folders, specifier: "%lld")", table: "Localizable", bundle: resourceBundleDescription)
    }

    /**
     Test: string argument.
     
     Localized string for key “greeting.name” in table “Localizable.xcstrings”.
     */
    static func greetingName(_ arg1: String) -> LocalizedStringResource {
        LocalizedStringResource("greeting.name", defaultValue: "\(arg1)", table: "Localizable", bundle: resourceBundleDescription)
    }

    /**
     Test: positional arguments; the translation may reorder them.
     
     Localized string for key “invite.message” in table “Localizable.xcstrings”.
     */
    static func inviteMessage(_ arg1: String, _ arg2: String) -> LocalizedStringResource {
        LocalizedStringResource("invite.message", defaultValue: "\(arg1)\(arg2)", table: "Localizable", bundle: resourceBundleDescription)
    }

    /**
     Test: plural.
     
     Localized string for key “items.count” in table “Localizable.xcstrings”.
     */
    static func itemsCount(_ arg1: Int) -> LocalizedStringResource {
        LocalizedStringResource("items.count", defaultValue: "\(arg1, specifier: "%lld")", table: "Localizable", bundle: resourceBundleDescription)
    }

    /**
     Test: real line break in the value.
     
     Localized string for key “multiline.text” in table “Localizable.xcstrings”.
     */
    static var multilineText: LocalizedStringResource {
        LocalizedStringResource("multiline.text", table: "Localizable", bundle: resourceBundleDescription)
    }

    /**
     Test: floating-point argument with precision.
     
     Localized string for key “price.value” in table “Localizable.xcstrings”.
     */
    static func priceValue(_ arg1: Float) -> LocalizedStringResource {
        LocalizedStringResource("price.value", defaultValue: "\(arg1, specifier: "%.2f")", table: "Localizable", bundle: resourceBundleDescription)
    }

    /**
     Test: symbol naming for a snake_case key.
     
     Localized string for key “settings_title” in table “Localizable.xcstrings”.
     */
    static var settingsTitle: LocalizedStringResource {
        LocalizedStringResource("settings_title", table: "Localizable", bundle: resourceBundleDescription)
    }

    /**
     Test: plain dotted key.
     
     Localized string for key “tab.bar.home” in table “Localizable.xcstrings”.
     */
    static var tabBarHome: LocalizedStringResource {
        LocalizedStringResource("tab.bar.home", table: "Localizable", bundle: resourceBundleDescription)
    }

    /**
     Test: Markdown in the value.
     
     Localized string for key “terms.markdown” in table “Localizable.xcstrings”.
     */
    static var termsMarkdown: LocalizedStringResource {
        LocalizedStringResource("terms.markdown", table: "Localizable", bundle: resourceBundleDescription)
    }

    /**
     Test: leave untranslated in Crowdin to check the English fallback.
     
     Localized string for key “untranslated.key” in table “Localizable.xcstrings”.
     */
    static var untranslatedKey: LocalizedStringResource {
        LocalizedStringResource("untranslated.key", table: "Localizable", bundle: resourceBundleDescription)
    }
}