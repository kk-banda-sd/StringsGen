import StringsGen
import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationStack {
            Form {
                LanguageSection()
                StringsSection()
                UIKitSection()
                UpdateSection()
            }
            .navigationTitle(Text(.settingsTitle))
        }
    }
}

private struct LanguageSection: View {
    private let store = StringsStore.shared

    var body: some View {
        Section {
            Picker(selection: Binding(get: { store.language }, set: { store.setLanguage($0) })) {
                ForEach(store.availableLanguages, id: \.self) { code in
                    Text(verbatim: Locale(identifier: code).localizedString(forIdentifier: code) ?? code)
                }
            } label: {
                Text(verbatim: "Language")
            }
            LabeledContent {
                Text(verbatim: store.locale.identifier)
            } label: {
                Text(verbatim: "Locale")
            }
        }
    }
}

private struct StringsSection: View {
    @State private var count = 1

    var body: some View {
        Section {
            Text(.itemsCount(15))

            Text(.tabBarHome)
            Text(.signIn)
            Text(.greetingName("Alex"))
            Text(.priceValue(3.5))
            Text(.inviteMessage("Alex", "Sam"))
            Stepper(value: $count, in: 0...30) {
                Text(.itemsCount(count))
            }
            Text(.filesInFolders(files: count, folders: 1))
            Text(.termsMarkdown)
            Text(.multilineText)
            Text(.untranslatedKey)
            Text(.brokenSpecifier(count))
        } header: {
            Text(verbatim: "SwiftUI")
        }
    }
}

private struct UIKitSection: View {
    var body: some View {
        Section {
            StrLabel().frame(height: 32)
        } header: {
            Text(verbatim: "UIKit")
        }
    }
}

private struct UpdateSection: View {
    @State private var status = ""
    private let store = StringsStore.shared

    var body: some View {
        Section {
            Button {
                Task {
                    do {
                        let installed = try await store.update(from: ExampleApp.crowdin, force: true)
                        status = installed ? "Installed a new release" : "No new release"
                    } catch {
                        status = String(describing: error)
                    }
                }
            } label: {
                Text(verbatim: "Check Crowdin")
            }
            if !status.isEmpty {
                Text(verbatim: status).font(.footnote)
            }
            Text(verbatim: store.bundleURL?.lastPathComponent ?? "app bundle")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text(verbatim: "Updates")
        }
    }
}
