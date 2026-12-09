# StringsGen

Type-safe String Catalog symbols with over-the-air translations for SwiftUI and UIKit.

- **Keep your call sites.** A build tool plugin generates the same `Text(.someKey)` symbols Xcode does — plus an English default value and a bundle that can change at runtime.
- **UIKit gets `Str.someKey`**, a short namespace returning `String`.
- **Ship English, download the rest.** Translations come from Crowdin's CDN or any URL and are installed as a real bundle, so plurals, Markdown, `\.locale` and right-to-left layout work as with strings compiled into the app.
- **Switch the language in the app** without a restart; SwiftUI and UIKit update through Observation.
- No swizzling, no private API, no dependencies.

Requirements: iOS 17, Xcode 26 (Swift 6.2).

## How it works

Crowdin's and other vendors' SDKs swizzle `Bundle.localizedString(forKey:value:table:)`. `Text(.key)`, `String(localized:)` and Xcode's generated symbols never call it, so over-the-air strings do not reach SwiftUI.

StringsGen goes the other way:

1. **At build time** the plugin reads `Localizable.xcstrings` and generates `LocalizedStringResource` symbols with the names Xcode would use. Each one carries the English text as its default value and points at `bundle: .stringsGen, locale: .stringsGen`.
2. **At runtime** `StringsStore` builds a real `.bundle` — `<language>.lproj/Localizable.strings` and `.stringsdict` — from the app's own compiled strings and the latest download, the same files Xcode compiles a catalog into. Foundation looks strings up there as it would in the app bundle.
3. **Reading** `.stringsGen` is observed, so views showing a symbol redraw when the bundle or the language changes.

## Installation

### 1. Add the package

In Xcode: **File → Add Package Dependencies…**, enter `https://github.com/kk-banda-sd/StringsGen`, choose *Up to Next Major Version* from `1.0.0`, and add:

- `StringsGen` to the app target;
- `StringsGenCrowdin` too, if translations come from Crowdin.

Add the package from its URL. Xcode does not offer build tool plugins of a package added as a local folder ([Apple Developer Forums](https://developer.apple.com/forums/thread/739779)), although `xcodebuild` runs them.

### 2. Turn on the plugin

Target → **Build Phases → Run Build Tool Plug-ins → +** → `StringsGenPlugin`.

On the first build Xcode asks to **Trust & Enable** the plugin. On CI, pass `-skipPackagePluginValidation` to `xcodebuild`.

### 3. Turn off Xcode's own symbols

Target → **Build Settings → Generate String Catalog Symbols → No** (`STRING_CATALOG_GENERATE_SYMBOLS = NO`). Both generators declare the same names otherwise. Projects on `.strings` files have nothing to turn off.

### 4. Declare the languages

The app bundle only has English, so tell iOS which languages the app speaks; otherwise it treats the app as English-only, and `Locale.current` and system UI stay English. In `Info.plist`:

```xml
<key>CFBundleLocalizations</key>
<array>
    <string>en</string>
    <string>de</string>
    <string>ru</string>
</array>
```

### 5. UIKit on iOS 18

For UIKit views to update by themselves, enable observation tracking (on by default from iOS 26; iOS 17 has none, see [UIKit](#uikit)):

```xml
<key>UIObservationTrackingEnabled</key>
<true/>
```

## Usage

### SwiftUI

```swift
import StringsGen
import StringsGenCrowdin
import SwiftUI

@main
struct MyApp: App {
    private let crowdin = CrowdinProvider(distributionHash: "<distribution hash>")

    var body: some Scene {
        WindowGroup {
            RootView()
                .stringsGenEnvironment()
                .task { _ = try? await StringsStore.shared.update(from: crowdin) }
        }
    }
}
```

`.stringsGenEnvironment()` puts the app language into `\.locale` and `\.layoutDirection`. Apply it once, at the root: `Text` takes its language from `\.locale`, not from the resource.

Call sites stay as they are:

```swift
Text(.tabBarHome)
Text(.itemsCount(count))
Text(.filesInFolders(files: 2, folders: 1))
```

Call `update(from:)` again whenever it suits you, for example when the app returns to the foreground. It checks the provider at most once per `updateInterval` (15 minutes by default) unless you pass `force: true`.

### UIKit

Nothing SwiftUI-specific is needed: `Str` reads the same store.

**Start and update** in the app delegate and the scene delegate:

```swift
import StringsGen
import StringsGenCrowdin
import UIKit

let crowdin = CrowdinProvider(distributionHash: "<distribution hash>")

final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Only to change defaults, and before any string is read.
        StringsStore.configure(.init(applyPolicy: .atNextLaunch))
        return true
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    func sceneDidBecomeActive(_ scene: UIScene) {
        Task { _ = try? await StringsStore.shared.update(from: crowdin) }
    }
}
```

**Set text where UIKit can redo it.** Text assigned in `viewWillLayoutSubviews`, `layoutSubviews` or `updateProperties()` (iOS 26) updates by itself when the language or the strings change, through observation tracking:

```swift
override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()
    titleLabel.text = Str.tabBarHome
    countLabel.text = Str.itemsCount(count)
}
```

Text assigned once, in `viewDidLoad` or a cell's `configure`, stays as it was — and on iOS 17, which has no observation tracking in UIKit, so does all text. Observe `StringsStore.didChangeNotification` and configure again, or reload the table:

```swift
NotificationCenter.default.addObserver(forName: StringsStore.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
    self?.tableView.reloadData()
}
```

**Right-to-left languages.** UIKit takes the layout direction from `semanticContentAttribute`, which it does not change on its own. When the app switches between a left-to-right and a right-to-left language, set it and rebuild the screens:

```swift
func applyLanguage(_ code: String, in window: UIWindow) {
    StringsStore.shared.setLanguage(code)
    let isRightToLeft = StringsStore.shared.locale.language.characterDirection == .rightToLeft
    UIView.appearance().semanticContentAttribute = isRightToLeft ? .forceRightToLeft : .forceLeftToRight
    window.rootViewController = makeRootViewController()   // existing views keep their old direction
}
```

Without right-to-left languages, `setLanguage(_:)` alone is enough.

**SwiftUI screens inside UIKit.** Apply `.stringsGenEnvironment()` to the root view of every `UIHostingController`.

### Switching the language

```swift
let store = StringsStore.shared

Picker("Language", selection: Binding(get: { store.language }, set: { store.setLanguage($0) })) {
    ForEach(store.availableLanguages, id: \.self) { code in
        Text(Locale(identifier: code).localizedString(forIdentifier: code) ?? code)
    }
}
```

- `language` is the user's first preferred language that has translations; `availableLanguages` lists those.
- `setLanguage(_:)` also writes `AppleLanguages`, so system formatters and system UI follow from the next launch.
- `locale` is the app language with the device region. `Locale.current` does not change until a relaunch, so pass `StringsStore.shared.locale` to formatters.

### View models

Generated symbols resolve in the app language wherever they are used:

```swift
let title = String(localized: .tabBarHome)
```

A `String` computed once does not update by itself; read it again on `StringsStore.didChangeNotification`, or keep the `LocalizedStringResource` and resolve it in the view.

## Configuration

Call `StringsStore.configure(_:)` before the first string is read, typically in `App.init`. All values have defaults.

| Setting | Default | |
|---|---|---|
| `table` | `"Localizable"` | Table the symbols use. |
| `applyPolicy` | `.immediately` | `.atNextLaunch` installs downloads but shows them from the next launch. |
| `updateInterval` | 15 minutes | Minimum time between provider checks. |
| `persistsLanguageChoice` | `true` | Whether `setLanguage(_:)` writes `AppleLanguages`. |
| `developmentLanguage` | the app's development region | |
| `directory` | `Application Support/StringsGen` | Where downloads and the installed bundle live. Excluded from backups. |

The plugin reads an optional `stringsgen.json` in the target:

```json
{ "namespace": "Str", "public": false, "sourceLanguage": "en" }
```

`namespace` renames `Str`; `public` makes the generated symbols public; `sourceLanguage` picks the `.lproj` folder symbols come from in a project on `.strings` files.

## Translation sources

### Crowdin

`CrowdinProvider(distributionHash:)` reads `manifest.json` and downloads only when a new release exists. It works with String Catalog distributions and with `.strings`/`.stringsdict` distributions.

**String Catalog**

1. **Translations → Target File Bundles → New bundle**: source file `Localizable.xcstrings`, format **Original format**, export pattern `Localizable.xcstrings`.
   Do not use the *Apple Strings Catalog Exporter* app: it drops plural substitutions such as `%#@files@ in %#@folders@`.
2. **Over-The-Air Content Delivery → distribution → Export mode: Bundle**, select the bundle and the languages, then **Release**.

**`.strings` files**

A distribution of the project's `.strings` (and `.stringsdict`) files works as it is. Files are downloaded for every language at once, and Crowdin's language codes are turned into Apple ones (`zh-CN` → `zh-Hans`, `es-ES` → `es`) with the distribution's language list and the project's language mapping. The download is installed under the store's table name, whatever the files are called in Crowdin.

If the distribution holds several tables, name the one to use: `CrowdinProvider(distributionHash: "…", fileName: "Localizable.strings")`.

### Your own backend

`URLStringsProvider(url:)` downloads a String Catalog from any URL, using `ETag` and `If-None-Match`; without an `ETag` it compares a hash of the content. Any type conforming to `StringsProvider` works too:

```swift
public protocol StringsProvider: Sendable {
    func fetch(since version: String?) async throws -> StringsDownload?
}
```

## What gets installed

For every key of the app's English table, and every language that has at least one translation:

1. the downloaded translation, if it is marked translated and safe to format;
2. otherwise the translation compiled into the app;
3. otherwise English.

A downloaded translation is rejected when it uses an argument the English string does not have, reads an argument as another type (`%@` for `%lld`), or references a plural variable it does not define. Leaving an argument out is fine — Russian `one` forms often do. An integer of another size (`%lld` where English has `%d`, or the other way round) is given the English size, so translations keep working after the source changes it. Literal `\n` from an export becomes a line break. A downloaded English string replaces the app's English when its arguments match, so typos can be fixed without a release.

After an app update the bundle is rebuilt from the new app strings and the cached download, without network.

## Generated code

```swift
nonisolated extension LocalizedStringResource {
    /// Localized string for key “items.count” in table “Localizable”.
    static func itemsCount(_ arg1: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "items.count",
            defaultValue: "\(arg1, specifier: "%lld") items",
            table: "Localizable",
            locale: .stringsGen,
            bundle: .stringsGen
        )
    }
}

nonisolated enum Str {
    static func itemsCount(_ arg1: Int) -> String {
        String(localized: LocalizedStringResource.itemsCount(arg1))
    }
}
```

Names, argument labels and types match Xcode's generator, checked against `xcstringstool generate-symbols` in the tests. Like Xcode, StringsGen generates symbols only for strings added to the catalog by hand, and stops the build for keys Xcode rejects.

### Projects on `.strings` files

`en.lproj/Localizable.strings` and `.stringsdict` work as a source too, so a project can adopt StringsGen before — or instead of — moving to a String Catalog:

- symbols come from the source language's `.lproj` (`sourceLanguage` in `stringsgen.json`, `en` by default), or `Base.lproj` when it is missing;
- every key gets a symbol, named by the same rules as for a catalog;
- `.stringsdict` variables do not become argument labels — `Str.itemsCount(3)`, as with R.swift and SwiftGen;
- `%d` and `%i` take `Int` rather than Xcode's `Int32`, so the same files can use the `%d` Android understands (values beyond `Int32` overflow);
- `InfoPlist.strings`, and tables named like a storyboard or XIB (`Main.strings` next to `Main.storyboard`), are skipped.

Each table name may come from a catalog or from `.strings` files, not both.

### Migrating from R.swift

StringsGen names symbols by Xcode's rules, which give the same names as R.swift for most keys. [`Scripts/rswift-to-stringsgen.py`](Scripts/rswift-to-stringsgen.py) rewrites the calls:

```swift
R.string.localizable.title()                     // → Str.title
R.string.localizable.greeting(name, count)       // → Str.greeting(name, count)
```

1. Install StringsGen and build once, so the plugin generates `StringsGen.swift`.
2. From the project folder, preview, then rewrite, checking every key against the generated file. The script comes with the package checkout Xcode keeps in DerivedData:

   ```bash
   SCRIPT=$(find ~/Library/Developer/Xcode/DerivedData -path '*/checkouts/StringsGen/Scripts/rswift-to-stringsgen.py' | head -1)
   GENERATED=$(find ~/Library/Developer/Xcode/DerivedData -name StringsGen.swift -path '*/Build/*StringsGenPlugin*' | head -1)
   python3 "$SCRIPT" --dry-run "MyApp"
   python3 "$SCRIPT" --check "$GENERATED" "MyApp"
   ```

   With several projects in DerivedData, take the paths from your app's folder there.

3. Fix what the script reports by hand:
   - resources passed around uncalled, such as a property of type `StringResource1<String>` — make it `(String) -> String` and assign `Str.key`;
   - calls with `preferredLanguages:` — StringsGen uses the app language;
   - other R.swift resources (`R.image`, `R.file`, other string tables), which it lists at the end.

`--namespace` follows a custom `namespace` from `stringsgen.json`; `--table` rewrites `R.string.<table>` instead of `R.string.localizable`.

## Limitations

- One table set per app target. Strings in other Swift packages live in `Bundle.module`, which the store does not install.
- Device variations are installed as compiled, but not tested against Crowdin.

## Example

[`Example/`](Example) is an iOS app using the package with a Crowdin distribution.

## License

MIT
