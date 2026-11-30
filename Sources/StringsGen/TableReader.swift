import Foundation
import StringsGenCatalog

/// Reads one table from every `.lproj` folder of a bundle, such as the compiled strings shipped in the app.
enum TableReader {
    static func read(
        resourcesAt directory: URL,
        table: String,
        sourceLanguage: String
    ) throws -> (catalog: StringCatalog, issues: [CatalogIssue]) {
        let folders = try FileManager.default
            .contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "lproj" }

        var tables: [String: [String: StringCatalog.Localization]] = [:]
        var issues: [CatalogIssue] = []
        for folder in folders {
            let strings = try? Data(contentsOf: folder.appending(path: "\(table).strings"))
            let stringsdict = try? Data(contentsOf: folder.appending(path: "\(table).stringsdict"))
            guard strings != nil || stringsdict != nil else { continue }

            let language = folder.deletingPathExtension().lastPathComponent
            let result = try StringsTableReader.read(strings: strings, stringsdict: stringsdict)
            issues += result.issues.map { CatalogIssue(key: $0.key, language: language, message: $0.message) }
            tables[language] = result.table
        }

        // Projects on `.strings` often keep the source table in Base.lproj.
        let base = tables.removeValue(forKey: "Base")
        if tables[sourceLanguage] == nil, let base {
            tables[sourceLanguage] = base
        }
        return (StringCatalog(sourceLanguage: sourceLanguage, tables: tables), issues)
    }
}
