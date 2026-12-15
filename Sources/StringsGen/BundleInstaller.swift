import CryptoKit
import Foundation
import OSLog
import StringsGenCatalog

/// Owns the on-disk layout:
///
///     <directory>/state.json        which bundle is current, built from which app tables
///     <directory>/download/         the last download, kept to rebuild without network:
///                                   <Table>.xcstrings, or <language>.lproj/<Table>.strings(dict)
///     <directory>/<UUID>.bundle     the installed tables
struct BundleInstaller: Sendable {
    struct Installation: Codable, Equatable, Sendable {
        var bundle: String
        var appVersion: String
        /// ``BundleInstaller/tablesFingerprint()`` when the bundle was built.
        var tablesFingerprint: String?
        var languages: [String]
        /// ``StringsDownload/version`` of the cached download, if any.
        var downloadVersion: String?
        var lastCheck: Date?
    }

    let configuration: StringsStore.Configuration

    var stateURL: URL {
        configuration.directory.appending(path: "state.json")
    }

    var downloadURL: URL {
        configuration.directory.appending(path: "download", directoryHint: .isDirectory)
    }

    func bundleURL(_ installation: Installation) -> URL {
        configuration.directory.appending(path: installation.bundle, directoryHint: .isDirectory)
    }

    /// The bundle of the last launch while it still matches this app version and its tables, otherwise a fresh build.
    func restoreOrBuild() throws -> Installation {
        let previous = (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode(Installation.self, from: $0) }
        if let previous,
           previous.appVersion == configuration.appVersion,
           previous.tablesFingerprint == tablesFingerprint(),
           FileManager.default.fileExists(atPath: bundleURL(previous).path(percentEncoded: false)) {
            return previous
        }
        // The cached download survives an app update, so its version does too.
        var installation = try build(downloadVersion: previous?.downloadVersion)
        installation.lastCheck = previous?.lastCheck
        try save(installation)
        return installation
    }

    func save(_ installation: Installation) throws {
        try JSONEncoder().encode(installation).write(to: stateURL, options: .atomic)
    }

    /// Merges the app's tables with the cached download into a new bundle and makes it current.
    func build(downloadVersion: String?) throws -> Installation {
        let base = try baseCatalog()
        // A damaged cache only costs the translations until the next download.
        let overlay = try? cachedDownload()
        let (tables, issues) = TableMerger.merge(base: base, overlay: overlay)
        for issue in issues {
            StringsStore.logger.warning("Skipped translation \(issue.description, privacy: .public)")
        }

        let installation = Installation(
            bundle: "\(UUID().uuidString).bundle",
            appVersion: configuration.appVersion,
            tablesFingerprint: tablesFingerprint(),
            languages: tables.keys.sorted(),
            downloadVersion: overlay == nil ? nil : downloadVersion
        )
        let url = bundleURL(installation)
        do {
            try TableWriter.write(tables, table: configuration.table, developmentLanguage: configuration.developmentLanguage, to: url)
            try save(installation)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        excludeFromBackup()
        return installation
    }

    /// Reads a download into a catalog; throws when it is not readable, so it never replaces a good cache.
    func catalog(from content: StringsDownload.Content) throws -> StringCatalog {
        switch content {
        case .xcstrings(let data):
            return try XCStringsReader.read(data).catalog
        case .tables(let tables):
            var localizations: [String: [String: StringCatalog.Localization]] = [:]
            for (language, table) in tables {
                localizations[language] = try StringsTableReader.read(strings: table.strings, stringsdict: table.stringsdict).table
            }
            return StringCatalog(sourceLanguage: configuration.developmentLanguage, tables: localizations)
        }
    }

    /// Replaces the cached download, written under the configured table name whatever the files were called.
    func cache(_ content: StringsDownload.Content) throws {
        let fileManager = FileManager.default
        let staging = configuration.directory.appending(path: "download-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            switch content {
            case .xcstrings(let data):
                try data.write(to: staging.appending(path: "\(configuration.table).xcstrings"))
            case .tables(let tables):
                for (language, table) in tables {
                    let folder = staging.appending(path: "\(language).lproj", directoryHint: .isDirectory)
                    try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
                    try table.strings?.write(to: folder.appending(path: "\(configuration.table).strings"))
                    try table.stringsdict?.write(to: folder.appending(path: "\(configuration.table).stringsdict"))
                }
            }
            if fileManager.fileExists(atPath: downloadURL.path(percentEncoded: false)) {
                _ = try fileManager.replaceItemAt(downloadURL, withItemAt: staging)
            } else {
                try fileManager.moveItem(at: staging, to: downloadURL)
            }
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    private func cachedDownload() throws -> StringCatalog? {
        let catalogURL = downloadURL.appending(path: "\(configuration.table).xcstrings")
        if let data = try? Data(contentsOf: catalogURL) {
            return try XCStringsReader.read(data).catalog
        }
        guard FileManager.default.fileExists(atPath: downloadURL.path(percentEncoded: false)) else { return nil }
        let catalog = try TableReader.read(resourcesAt: downloadURL, table: configuration.table, sourceLanguage: configuration.developmentLanguage).catalog
        return catalog.entries.isEmpty ? nil : catalog
    }

    /// Deletes bundles other than `current`. Only safe at launch: resources created earlier keep their bundle path.
    func removeBundles(except current: Installation) {
        let fileManager = FileManager.default
        let items = (try? fileManager.contentsOfDirectory(at: configuration.directory, includingPropertiesForKeys: nil)) ?? []
        for item in items where item.pathExtension == "bundle" && item.lastPathComponent != current.bundle {
            try? fileManager.removeItem(at: item)
        }
    }

    /// A hash of the app's compiled tables. Debug builds often keep the version and build number while strings change.
    func tablesFingerprint() -> String? {
        guard let resources = configuration.resources else { return nil }
        let folders = (try? FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)) ?? []
        var hash = SHA256()
        for folder in folders.filter({ $0.pathExtension == "lproj" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            for file in ["\(configuration.table).strings", "\(configuration.table).stringsdict"] {
                guard let data = try? Data(contentsOf: folder.appending(path: file)) else { continue }
                hash.update(data: Data("\(folder.lastPathComponent)/\(file) \(data.count)\n".utf8))
                hash.update(data: data)
            }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func baseCatalog() throws -> StringCatalog {
        guard let resources = configuration.resources else {
            return StringCatalog(sourceLanguage: configuration.developmentLanguage)
        }
        let result = try TableReader.read(resourcesAt: resources, table: configuration.table, sourceLanguage: configuration.developmentLanguage)
        for issue in result.issues {
            StringsStore.logger.warning("Unreadable app string \(issue.description, privacy: .public)")
        }
        return result.catalog
    }

    // Everything here can be rebuilt from the app and the next download, so it stays out of backups.
    private func excludeFromBackup() {
        var directory = configuration.directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
    }
}
