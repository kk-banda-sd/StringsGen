# StringsGen Example

An iOS app that uses the package the way an app would: the build tool plugin generates the symbols from
`Localizable.xcstrings` (English only), and translations arrive over the air from a Crowdin distribution.

Before the first build, create `StringsGenExample/LocalSettings.swift` (ignored by git) with your distribution hash:

```swift
enum LocalSettings {
    static let crowdinDistributionHash = "<distribution hash>"
}
```

The distribution must export the catalog in its original format; see the main README.

What to look at:

- the Russian translation appears on first launch, without an app update;
- switching the language changes SwiftUI text, the navigation title and the UIKit label without a restart;
- `untranslatedKey` and `brokenSpecifier` stay English: the first is not translated, the second's translation uses a wrong specifier and is rejected;
- the chosen language survives a relaunch.
