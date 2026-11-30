import Foundation
import StringsGenSymbols

@main
struct StringsGenTool {
    static let usage = "Usage: StringsGenTool --output <file.swift> [--config <stringsgen.json>] <Table.xcstrings | lang.lproj/Table.strings(dict)>..."

    static func main() {
        let arguments = CommandLine.arguments.dropFirst()
        if arguments.contains("--help") || arguments.contains("-h") {
            print(usage)
            return
        }
        do {
            let messages = try Generation(arguments: arguments).run()
            for message in messages {
                printError(message.description)
            }
            exit(messages.contains { $0.severity == .error } ? 1 : 0)
        } catch let error as Generation.UsageError {
            printError("error: \(error)\n\(usage)")
            exit(64)
        } catch {
            printError("error: \(error.localizedDescription)")
            exit(1)
        }
    }

    private static func printError(_ text: String) {
        FileHandle.standardError.write(Data((text + "\n").utf8))
    }
}
