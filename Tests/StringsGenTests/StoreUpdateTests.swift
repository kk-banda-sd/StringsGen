import Foundation
import Observation
@testable import StringsGen
import os
import Testing

struct StoreUpdateTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "StoreUpdateTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    @Test func appliesADownloadRightAway() async throws {
        let store = try makeStore(preferredLanguages: ["ru", "en"])
        let before = store.bundleURL
        #expect(store.language == "en")

        let observed = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking { _ = store.bundleURL } onChange: { observed.withLock { $0 = true } }
        let notifiedOnMainThread = OSAllocatedUnfairLock<Bool?>(initialState: nil)
        let token = NotificationCenter.default.addObserver(forName: StringsStore.didChangeNotification, object: store, queue: nil) { _ in
            notifiedOnMainThread.withLock { $0 = Thread.isMainThread }
        }
        defer { NotificationCenter.default.removeObserver(token) }

        let installed = try await store.update(from: FakeProvider([crowdin("v1")]))
        // The notification is posted asynchronously on the main queue; this runs after it.
        await MainActor.run {}

        #expect(installed)
        #expect(store.bundleURL != before)
        #expect(store.availableLanguages == ["en", "ru"])
        #expect(store.language == "ru")
        #expect(observed.withLock { $0 })
        #expect(notifiedOnMainThread.withLock { $0 } == true)
    }

    @Test func remembersTheDownloadVersionAcrossLaunchesAndAppUpdates() async throws {
        try await makeStore().update(from: FakeProvider([crowdin("v1")]))

        let updatedApp = try makeStore(appVersion: "2.0 (2)")
        let provider = FakeProvider([nil])
        let installed = try await updatedApp.update(from: provider, force: true)

        #expect(!installed)
        #expect(updatedApp.availableLanguages == ["en", "ru"])
        #expect(provider.requests == ["v1"])
    }

    @Test func checksAtMostOncePerInterval() async throws {
        let store = try makeStore()
        let provider = FakeProvider([nil, nil, nil])

        try await store.update(from: provider)
        try await store.update(from: provider)
        #expect(provider.requests.count == 1)

        try await store.update(from: provider, force: true)
        #expect(provider.requests.count == 2)
    }

    @Test func atNextLaunchKeepsTheCurrentStringsUntilRelaunch() async throws {
        let store = try makeStore(applyPolicy: .atNextLaunch)
        let before = store.bundleURL

        let installed = try await store.update(from: FakeProvider([crowdin("v1")]))

        #expect(installed)
        #expect(store.bundleURL == before)
        #expect(store.availableLanguages == ["en"])
        #expect(try makeStore().availableLanguages == ["en", "ru"])
    }

    @Test func rejectsADownloadThatIsNotACatalog() async throws {
        let store = try makeStore()
        let before = store.bundleURL
        let broken = StringsDownload(content: .xcstrings(Data("not a catalog".utf8)), version: "v2")

        await #expect(throws: (any Error).self) {
            try await store.update(from: FakeProvider([broken]))
        }
        #expect(store.bundleURL == before)
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "download").path(percentEncoded: false)))
    }

    @Test func installsAndCachesPerLanguageTables() async throws {
        let store = try makeStore(preferredLanguages: ["ru", "en"])
        let download = StringsDownload(content: .tables([
            "ru": .init(strings: Data(#""tab.bar.home" = "Главная";"#.utf8)),
            "zh-Hans": .init(strings: Data(#""tab.bar.home" = "首页";"#.utf8)),
        ]), version: "r1")

        try await store.update(from: FakeProvider([download]))

        #expect(store.availableLanguages == ["en", "ru", "zh-Hans"])
        #expect(try lookup("tab.bar.home", in: store, language: "zh-Hans") == "首页")
        // The cache keeps the configured table name, so a rebuild without network finds it.
        let relaunched = try makeStore(appVersion: "2.0 (2)", preferredLanguages: ["ru", "en"])
        #expect(try lookup("tab.bar.home", in: relaunched, language: "ru") == "Главная")
    }

    // MARK: - Helpers

    private func lookup(_ key: StaticString, in store: StringsStore, language: String) throws -> String {
        String(localized: LocalizedStringResource(
            key,
            defaultValue: "[d]",
            table: "Localizable",
            locale: Locale(identifier: language),
            bundle: .atURL(try #require(store.bundleURL))
        ))
    }

    private func makeStore(
        appVersion: String = "1.0 (1)",
        preferredLanguages: [String] = ["en"],
        applyPolicy: StringsStore.Configuration.ApplyPolicy = .immediately
    ) throws -> StringsStore {
        StringsStore(configuration: .init(
            resources: try Fixture.resources("Localizable"),
            developmentLanguage: "en",
            appVersion: appVersion,
            directory: directory,
            preferredLanguages: preferredLanguages,
            persistsLanguageChoice: false,
            applyPolicy: applyPolicy
        ))
    }

    private func crowdin(_ version: String) throws -> StringsDownload {
        StringsDownload(content: .xcstrings(try Fixture.data("Crowdin.xcstrings")), version: version)
    }
}

/// Answers with the given downloads in order and records the versions it was asked with.
private final class FakeProvider: StringsProvider {
    private let responses: OSAllocatedUnfairLock<[StringsDownload?]>
    private let received = OSAllocatedUnfairLock<[String?]>(initialState: [])

    init(_ responses: [StringsDownload?]) {
        self.responses = OSAllocatedUnfairLock(initialState: responses)
    }

    var requests: [String?] {
        received.withLock { $0 }
    }

    func fetch(since version: String?) async throws -> StringsDownload? {
        received.withLock { $0.append(version) }
        return responses.withLock { $0.isEmpty ? nil : $0.removeFirst() }
    }
}
