import Foundation
import Observation
@testable import StringsGen
import os
import Testing

struct StringsStoreTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "StringsStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    @Test func firstLaunchInstallsTheAppStringsSoMissingLanguagesFallBackToEnglish() throws {
        let store = try makeStore(preferredLanguages: ["ru-UA"])

        #expect(store.availableLanguages == ["en"])
        #expect(store.language == "en")
        // The main bundle would answer `defaultValue` here once CFBundleLocalizations lists ru; the installed bundle answers English.
        #expect(try lookup("tab.bar.home", in: store, language: "ru") == "Home")
    }

    @Test func installsTheCachedDownloadAndPicksThePreferredLanguage() throws {
        try cacheDownload()
        let store = try makeStore(preferredLanguages: ["ru-UA", "en"])

        #expect(store.availableLanguages == ["en", "ru"])
        #expect(store.language == "ru")
        #expect(store.locale.language.languageCode == "ru")
        #expect(try lookup("items.count", in: store, language: store.language, count: 3) == "3 элемента")
    }

    @Test func reusesTheBundleOnTheNextLaunch() throws {
        let first = try makeStore()
        let second = try makeStore()

        #expect(second.bundleURL == first.bundleURL)
    }

    @Test func rebuildsAfterAnAppUpdateAndRemovesTheOldBundle() throws {
        let old = try #require(try makeStore(appVersion: "1.0 (1)").bundleURL)
        try cacheDownload()
        let updated = try makeStore(appVersion: "1.1 (2)")

        #expect(updated.bundleURL != old)
        #expect(!FileManager.default.fileExists(atPath: old.path(percentEncoded: false)))
        #expect(updated.availableLanguages == ["en", "ru"])
    }

    @Test func rebuildsWhenTheAppTablesChangeAtTheSameVersion() throws {
        let resources = try copyResources()
        let old = try #require(try makeStore(resources: resources).bundleURL)
        let russian = resources.appending(path: "ru.lproj", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: russian, withIntermediateDirectories: true)
        try Data(#""tab.bar.home" = "Главная";"#.utf8).write(to: russian.appending(path: "Localizable.strings"))

        let rebuilt = try makeStore(resources: resources, preferredLanguages: ["ru", "en"])

        #expect(rebuilt.bundleURL != old)
        #expect(!FileManager.default.fileExists(atPath: old.path(percentEncoded: false)))
        #expect(rebuilt.availableLanguages == ["en", "ru"])
        #expect(try lookup("tab.bar.home", in: rebuilt, language: "ru") == "Главная")
    }

    @Test func reusesTheBundleWhileTheAppTablesStayTheSame() throws {
        let resources = try copyResources()
        let first = try makeStore(resources: resources)
        // Touching the files without changing them must not cost a rebuild.
        let english = resources.appending(path: "en.lproj/Localizable.strings")
        try Data(contentsOf: english).write(to: english)

        let second = try makeStore(resources: resources)

        #expect(second.bundleURL == first.bundleURL)
    }

    @Test func changingTheLanguageNotifiesObservers() throws {
        try cacheDownload()
        let store = try makeStore(preferredLanguages: ["en"])
        let changed = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = store.locale
        } onChange: {
            changed.withLock { $0 = true }
        }

        store.setLanguage("ru")

        #expect(changed.withLock { $0 })
        #expect(store.language == "ru")
    }

    @Test func aLanguageWithoutTranslationsResolvesToTheDevelopmentLanguage() throws {
        let store = try makeStore(preferredLanguages: ["en"])

        store.setLanguage("fr")

        #expect(store.language == "en")
    }

    @Test func fallsBackToTheAppBundleWhenNothingCanBeInstalled() throws {
        // A file where the directory should be makes every write fail.
        let blocked = FileManager.default.temporaryDirectory.appending(path: "StringsStoreTests-file-\(UUID().uuidString)")
        try Data().write(to: blocked)

        let store = StringsStore(configuration: .init(
            resources: try Fixture.resources("Localizable"),
            developmentLanguage: "en",
            appVersion: "1.0 (1)",
            directory: blocked.appending(path: "nested", directoryHint: .isDirectory),
            preferredLanguages: ["en"],
            persistsLanguageChoice: false
        ))

        #expect(store.bundleURL == nil)
        #expect(store.language == "en")
    }

    // MARK: - Helpers

    private func makeStore(
        resources: URL? = nil,
        appVersion: String = "1.0 (1)",
        preferredLanguages: [String] = ["en"]
    ) throws -> StringsStore {
        StringsStore(configuration: .init(
            resources: try resources ?? Fixture.resources("Localizable"),
            developmentLanguage: "en",
            appVersion: appVersion,
            directory: directory,
            preferredLanguages: preferredLanguages,
            persistsLanguageChoice: false
        ))
    }

    /// App resources the test can change.
    private func copyResources() throws -> URL {
        let copy = directory.deletingLastPathComponent().appending(path: "\(directory.lastPathComponent)-app", directoryHint: .isDirectory)
        try FileManager.default.copyItem(at: Fixture.resources("Localizable"), to: copy)
        return copy
    }

    private func cacheDownload() throws {
        let download = directory.appending(path: "download", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: download, withIntermediateDirectories: true)
        try Fixture.data("Crowdin.xcstrings").write(to: download.appending(path: "Localizable.xcstrings"))
    }

    private func lookup(_ key: StaticString, in store: StringsStore, language: String, count: Int? = nil) throws -> String {
        let url = try #require(store.bundleURL)
        let defaultValue: String.LocalizationValue = count.map { "\($0) [d]" } ?? "[d]"
        return String(localized: LocalizedStringResource(
            key,
            defaultValue: defaultValue,
            table: "Localizable",
            locale: Locale(identifier: language),
            bundle: .atURL(url)
        ))
    }
}
