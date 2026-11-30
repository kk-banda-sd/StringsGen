import Foundation
import PackagePlugin

/// Generates String Catalog symbols for a target on every build where one of its catalogs changed.
@main
struct StringsGenPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: any Target) async throws -> [Command] {
        guard let target = target as? any SourceModuleTarget else { return [] }
        return try commands(
            tool: context.tool(named: "StringsGenTool"),
            files: target.sourceFiles.map(\.url),
            workDirectory: context.pluginWorkDirectoryURL,
            targetName: target.name
        )
    }
}

#if canImport(XcodeProjectPlugin)
import XcodeProjectPlugin

extension StringsGenPlugin: XcodeBuildToolPlugin {
    func createBuildCommands(context: XcodePluginContext, target: XcodeTarget) throws -> [Command] {
        try commands(
            tool: context.tool(named: "StringsGenTool"),
            files: target.inputFiles.map(\.url),
            workDirectory: context.pluginWorkDirectoryURL,
            targetName: target.displayName
        )
    }
}
#endif

extension StringsGenPlugin {
    static let configurationFileName = "stringsgen.json"

    func commands(tool: PluginContext.Tool, files: [URL], workDirectory: URL, targetName: String) throws -> [Command] {
        // `Main.strings` next to `Main.storyboard` localizes the storyboard, not code.
        let interfaceFiles = Set(files
            .filter { ["storyboard", "xib"].contains($0.pathExtension) }
            .map { $0.deletingPathExtension().lastPathComponent })
        let catalogs = files
            .filter { file in
                switch file.pathExtension {
                case "xcstrings":
                    true
                case "strings", "stringsdict":
                    file.deletingLastPathComponent().pathExtension == "lproj"
                        && !interfaceFiles.contains(file.deletingPathExtension().lastPathComponent)
                default:
                    false
                }
            }
            .sorted { $0.path < $1.path }
        guard !catalogs.isEmpty else {
            Diagnostics.warning("StringsGen found no .xcstrings or .lproj strings file in \(targetName); no symbols were generated")
            return []
        }

        let configuration = files.first { $0.lastPathComponent == Self.configurationFileName }
        let output = workDirectory.appending(path: "StringsGen.swift")

        var arguments = ["--output", output.path(percentEncoded: false)]
        if let configuration {
            arguments += ["--config", configuration.path(percentEncoded: false)]
        }
        arguments += catalogs.map { $0.path(percentEncoded: false) }

        return [
            .buildCommand(
                displayName: "Generating string symbols for \(targetName)",
                executable: tool.url,
                arguments: arguments,
                inputFiles: catalogs + [configuration].compactMap { $0 },
                outputFiles: [output]
            ),
        ]
    }
}
