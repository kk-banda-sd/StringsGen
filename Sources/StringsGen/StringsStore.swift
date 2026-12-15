import Foundation
import Observation
import os
import OSLog
import StringsGenCatalog

/// The installed strings bundle and the app language that generated symbols resolve against.
///
/// Reads are lock-protected and observable from any thread: a view that shows `Text(.someKey)` reads the
/// store through the symbol, so SwiftUI — and UIKit with observation tracking — redraws it when the language
/// or the bundle changes.
public final class StringsStore: Observable, Sendable {
    /// The store generated symbols use. Call ``configure(_:)`` before the first string is read to change its settings.
    public static var shared: StringsStore {
        sharedStore
    }

    /// Settings for ``shared``; has no effect once a string has been read.
    public static func configure(_ configuration: Configuration) {
        let applied = pendingConfiguration.withLock { pending in
            guard !pending.isUsed else { return false }
            pending.configuration = configuration
            return true
        }
        if !applied {
            logger.fault("StringsStore.configure(_:) was called after the first string was read; ignoring it")
        }
    }

    public let configuration: Configuration
    let installer: BundleInstaller
    private let state: OSAllocatedUnfairLock<State>
    private let registrar = ObservationRegistrar()

    public init(configuration: Configuration = Configuration()) {
        let installer = BundleInstaller(configuration: configuration)
        self.configuration = configuration
        self.installer = installer

        var installation: BundleInstaller.Installation?
        do {
            let restored = try installer.restoreOrBuild()
            installer.removeBundles(except: restored)
            installation = restored
        } catch {
            Self.logger.error("Falling back to the app bundle: \(error.localizedDescription, privacy: .public)")
        }

        var state = State(
            installation: installation,
            bundleURL: installation.map(installer.bundleURL),
            availableLanguages: installation?.languages ?? [configuration.developmentLanguage],
            preferences: configuration.preferredLanguages,
            language: configuration.developmentLanguage,
            locale: Locale(identifier: configuration.developmentLanguage)
        )
        state.resolveLanguage(developmentLanguage: configuration.developmentLanguage)
        self.state = OSAllocatedUnfairLock(initialState: state)
    }

    // MARK: - Observable state

    /// The installed bundle; `nil` when installing failed and the app bundle is used directly.
    public var bundleURL: URL? {
        registrar.access(self, keyPath: \.bundleURL)
        return state.withLock { $0.bundleURL }
    }

    /// Language codes with translations in the installed bundle, development language included.
    public var availableLanguages: [String] {
        registrar.access(self, keyPath: \.availableLanguages)
        return state.withLock { $0.availableLanguages }
    }

    /// The app language: the user's first preference that has translations.
    public var language: String {
        registrar.access(self, keyPath: \.language)
        return state.withLock { $0.language }
    }

    /// ``language`` with the device region, for strings and for formatting numbers and dates.
    public var locale: Locale {
        registrar.access(self, keyPath: \.locale)
        return state.withLock { $0.locale }
    }

    // MARK: - Changing the language

    /// Makes `language` the app language. It is also stored in `AppleLanguages` (unless the configuration says
    /// otherwise) so system formatters and the system UI follow it from the next launch.
    public func setLanguage(_ language: String) {
        let developmentLanguage = configuration.developmentLanguage
        registrar.withMutation(of: self, keyPath: \.language) {
            registrar.withMutation(of: self, keyPath: \.locale) {
                state.withLock { state in
                    state.preferences = [language] + state.preferences.filter { $0 != language }
                    state.resolveLanguage(developmentLanguage: developmentLanguage)
                }
            }
        }
        if configuration.persistsLanguageChoice {
            UserDefaults.standard.set([language], forKey: "AppleLanguages")
        }
        postChange()
    }

    // MARK: - Updating

    /// Posted on the main thread after the language changes or new translations are applied,
    /// for code that does not use observation — such as UIKit on iOS 17.
    public static let didChangeNotification = Notification.Name("StringsStoreDidChange")

    // Updates finish off the main thread, but observers are usually UIKit code.
    private func postChange() {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
            }
        }
    }

    /// Asks `provider` for new translations and installs them.
    ///
    /// Checks happen at most once per ``Configuration/updateInterval`` unless `force` is set; a call while another
    /// update runs does nothing. Returns whether new translations were installed.
    @concurrent
    @discardableResult
    public func update(from provider: some StringsProvider, force: Bool = false) async throws -> Bool {
        let interval = configuration.updateInterval
        let current: BundleInstaller.Installation?? = state.withLock { state in
            if state.isUpdating { return .none }
            if !force, let last = state.installation?.lastCheck, Duration.seconds(Date.now.timeIntervalSince(last)) < interval {
                return .none
            }
            state.isUpdating = true
            return .some(state.installation)
        }
        guard case .some(let current) = current else { return false }
        defer { state.withLock { $0.isUpdating = false } }

        guard let download = try await provider.fetch(since: current?.downloadVersion) else {
            if var checked = current {
                checked.lastCheck = .now
                try? installer.save(checked)
                let recorded = checked
                state.withLock { $0.installation = recorded }
            }
            return false
        }

        // Reading first keeps a broken download from replacing a good cache.
        _ = try installer.catalog(from: download.content)
        try installer.cache(download.content)

        var installation = try installer.build(downloadVersion: download.version)
        installation.lastCheck = .now
        try installer.save(installation)

        switch configuration.applyPolicy {
        case .immediately:
            apply(installation)
        case .atNextLaunch:
            let pending = installation
            state.withLock { $0.installation = pending }
        }
        return true
    }

    private func apply(_ installation: BundleInstaller.Installation) {
        let developmentLanguage = configuration.developmentLanguage
        let url = installer.bundleURL(installation)
        registrar.withMutation(of: self, keyPath: \.bundleURL) {
            registrar.withMutation(of: self, keyPath: \.availableLanguages) {
                registrar.withMutation(of: self, keyPath: \.language) {
                    registrar.withMutation(of: self, keyPath: \.locale) {
                        state.withLock { state in
                            state.installation = installation
                            state.bundleURL = url
                            state.availableLanguages = installation.languages
                            state.resolveLanguage(developmentLanguage: developmentLanguage)
                        }
                    }
                }
            }
        }
        postChange()
    }

    // MARK: - Shared instance

    private struct PendingConfiguration: Sendable {
        var configuration = Configuration()
        var isUsed = false
    }

    private static let pendingConfiguration = OSAllocatedUnfairLock(initialState: PendingConfiguration())

    private static let sharedStore = StringsStore(configuration: pendingConfiguration.withLock { pending in
        pending.isUsed = true
        return pending.configuration
    })

    static let logger = Logger(subsystem: "StringsGen", category: "StringsStore")
}

extension StringsStore {
    private struct State: Sendable {
        /// What is on disk; ahead of ``bundleURL`` when an update waits for the next launch.
        var installation: BundleInstaller.Installation?
        var isUpdating = false
        var bundleURL: URL?
        var availableLanguages: [String]
        var preferences: [String]
        var language: String
        var locale: Locale

        mutating func resolveLanguage(developmentLanguage: String) {
            // The development language goes first: it is what Foundation picks when no preference matches.
            let candidates = [developmentLanguage] + availableLanguages.filter { $0 != developmentLanguage }
            language = Bundle.preferredLocalizations(from: candidates, forPreferences: preferences).first ?? developmentLanguage
            var components = Locale.Components(identifier: language)
            // A language region (pt-BR) wins; otherwise the device region keeps dates and numbers familiar.
            components.languageComponents.region = components.languageComponents.region ?? Locale.current.region
            locale = Locale(components: components)
        }
    }
}

extension StringsStore {
    public struct Configuration: Sendable {
        /// Table the generated symbols use.
        public var table: String
        /// Folder with the app's compiled `.lproj` tables.
        public var resources: URL?
        public var developmentLanguage: String
        /// Changes when the app is updated; the installed bundle is rebuilt then, as are changed app tables at any version.
        public var appVersion: String
        /// Where downloaded and installed tables live.
        public var directory: URL
        /// The user's languages in order of preference.
        public var preferredLanguages: [String]
        /// Whether ``StringsStore/setLanguage(_:)`` writes `AppleLanguages`.
        public var persistsLanguageChoice: Bool
        /// When downloaded translations replace the ones on screen.
        public var applyPolicy: ApplyPolicy
        /// Minimum time between two checks with a provider.
        public var updateInterval: Duration

        public enum ApplyPolicy: Sendable {
            /// Visible text changes as soon as the download is installed.
            case immediately
            /// The download is installed now and used from the next launch.
            case atNextLaunch
        }

        public init(
            table: String = "Localizable",
            resources: URL? = Bundle.main.resourceURL,
            developmentLanguage: String = Bundle.main.developmentLocalization ?? "en",
            appVersion: String = Configuration.mainBundleVersion,
            directory: URL = URL.applicationSupportDirectory.appending(path: "StringsGen", directoryHint: .isDirectory),
            preferredLanguages: [String] = Locale.preferredLanguages,
            persistsLanguageChoice: Bool = true,
            applyPolicy: ApplyPolicy = .immediately,
            updateInterval: Duration = .seconds(15 * 60)
        ) {
            self.table = table
            self.resources = resources
            self.developmentLanguage = developmentLanguage
            self.appVersion = appVersion
            self.directory = directory
            self.preferredLanguages = preferredLanguages
            self.persistsLanguageChoice = persistsLanguageChoice
            self.applyPolicy = applyPolicy
            self.updateInterval = updateInterval
        }

        public static var mainBundleVersion: String {
            let info = Bundle.main.infoDictionary ?? [:]
            let version = info["CFBundleShortVersionString"] as? String ?? "0"
            let build = info["CFBundleVersion"] as? String ?? "0"
            return "\(version) (\(build))"
        }
    }
}
