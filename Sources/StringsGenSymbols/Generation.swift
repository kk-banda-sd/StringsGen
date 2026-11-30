import Foundation
import StringsGenCatalog

/// One generator run over string tables, shared by the `StringsGenTool` command and the build plugin.
///
/// Inputs are `.xcstrings` files and `<language>.lproj/<Table>.strings`/`.stringsdict` files; of the latter
/// only the source language is read, since symbols are generated from the source strings.
public struct Generation: Sendable {
    public var inputs: [URL]
    public var configuration: URL?
    public var output: URL

    public init(inputs: [URL], configuration: URL? = nil, output: URL) {
        self.inputs = inputs
        self.configuration = configuration
        self.output = output
    }

    /// Parses `--output <file> [--config <file>] <input>...`.
    public init(arguments: some Sequence<String>) throws(UsageError) {
        var output: URL?
        var configuration: URL?
        var inputs: [URL] = []
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--output", "--config":
                guard let value = iterator.next() else {
                    throw UsageError("\(argument) needs a path")
                }
                let url = URL(filePath: value)
                if argument == "--output" { output = url } else { configuration = url }
            case let option where option.hasPrefix("--"):
                throw UsageError("Unknown option \(option)")
            default:
                inputs.append(URL(filePath: argument))
            }
        }
        guard let output else {
            throw UsageError("Missing --output")
        }
        guard !inputs.isEmpty else {
            throw UsageError("No input files given")
        }
        self.init(inputs: inputs, configuration: configuration, output: output)
    }

    /// Writes the output file and returns the messages to show in the build log.
    public func run() throws -> [Message] {
        let settings = try configuration.map {
            try JSONDecoder().decode(SymbolGenerator.Configuration.self, from: Data(contentsOf: $0))
        } ?? SymbolGenerator.Configuration()

        var messages: [Message] = []
        var tables: [SymbolGenerator.Table] = []
        var files: [String: URL] = [:]
        let sorted = inputs.sorted { $0.path < $1.path }

        var found: [(table: SymbolGenerator.Table, file: URL)] = []
        for url in sorted where url.pathExtension == "xcstrings" {
            let (catalog, issues) = try XCStringsReader.read(Data(contentsOf: url))
            messages += issues.map { Message(file: url, severity: .warning, text: $0.description) }
            found.append((SymbolGenerator.Table(name: url.deletingPathExtension().lastPathComponent, catalog: catalog), url))
        }
        found += try stringsTables(in: sorted, sourceLanguage: settings.sourceLanguage, messages: &messages)

        for (table, url) in found {
            if let existing = files[table.name] {
                messages.append(Message(file: url, severity: .error, text: "Table \(table.name) is also defined in \(existing.path)"))
                continue
            }
            tables.append(table)
            files[table.name] = url
        }

        let (source, diagnostics) = SymbolGenerator.source(for: tables, configuration: settings)
        messages += diagnostics.map { diagnostic in
            Message(file: files[diagnostic.table] ?? output, severity: .error, text: "\(diagnostic.key): \(diagnostic.message)")
        }
        try writeIfChanged(source)
        return messages
    }

    /// One table per `.strings`/`.stringsdict` name, read from the source language's `.lproj` or `Base.lproj`.
    private func stringsTables(
        in urls: [URL],
        sourceLanguage: String,
        messages: inout [Message]
    ) throws -> [(table: SymbolGenerator.Table, file: URL)] {
        var files: [String: [String: (strings: URL?, stringsdict: URL?)]] = [:]
        for url in urls where url.pathExtension == "strings" || url.pathExtension == "stringsdict" {
            let folder = url.deletingLastPathComponent()
            guard folder.pathExtension == "lproj" else {
                messages.append(Message(file: url, severity: .warning, text: "Not inside an .lproj folder; skipped"))
                continue
            }
            let name = url.deletingPathExtension().lastPathComponent
            let language = folder.deletingPathExtension().lastPathComponent
            if url.pathExtension == "strings" {
                files[name, default: [:]][language, default: (nil, nil)].strings = url
            } else {
                files[name, default: [:]][language, default: (nil, nil)].stringsdict = url
            }
        }

        var tables: [(table: SymbolGenerator.Table, file: URL)] = []
        // InfoPlist.strings localizes Info.plist keys, which code never reads through symbols.
        for name in files.keys.sorted() where name != "InfoPlist" {
            let languages = files[name] ?? [:]
            guard let source = languages[sourceLanguage] ?? languages["Base"],
                  let file = source.strings ?? source.stringsdict
            else {
                let any = languages.values.compactMap { $0.strings ?? $0.stringsdict }.sorted { $0.path < $1.path }
                if let file = any.first {
                    messages.append(Message(file: file, severity: .warning, text: "No \(sourceLanguage).lproj or Base.lproj for table \(name); skipped"))
                }
                continue
            }
            let read = try StringsTableReader.read(
                strings: try source.strings.map { try Data(contentsOf: $0) },
                stringsdict: try source.stringsdict.map { try Data(contentsOf: $0) }
            )
            messages += read.issues.map { Message(file: file, severity: .warning, text: $0.description) }
            let catalog = StringCatalog(sourceLanguage: sourceLanguage, tables: [sourceLanguage: read.table])
            tables.append((SymbolGenerator.Table(name: name, catalog: catalog, source: .stringsFiles), file))
        }
        return tables
    }

    // Leaving an unchanged file alone keeps its timestamp, so the compiler skips it.
    private func writeIfChanged(_ source: String) throws {
        let data = Data(source.utf8)
        guard (try? Data(contentsOf: output)) != data else { return }
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: output, options: .atomic)
    }
}

extension Generation {
    public struct Message: Hashable, Sendable, CustomStringConvertible {
        public enum Severity: String, Sendable {
            case error, warning
        }

        public var file: URL
        public var severity: Severity
        public var text: String

        /// The `path: error: text` form Xcode turns into an issue.
        public var description: String {
            "\(file.path(percentEncoded: false)): \(severity.rawValue): \(text)"
        }
    }

    public struct UsageError: Error, CustomStringConvertible {
        public var description: String

        init(_ description: String) {
            self.description = description
        }
    }
}

extension SymbolGenerator.Configuration: Decodable {
    private enum CodingKeys: String, CodingKey {
        case namespace
        case isPublic = "public"
        case sourceLanguage
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            namespace: try container.decodeIfPresent(String.self, forKey: .namespace) ?? "Str",
            isPublic: try container.decodeIfPresent(Bool.self, forKey: .isPublic) ?? false,
            sourceLanguage: try container.decodeIfPresent(String.self, forKey: .sourceLanguage) ?? "en"
        )
    }
}
