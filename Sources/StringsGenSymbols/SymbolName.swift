/// Turns string keys into Swift identifiers exactly the way Xcode's String Catalog symbols do,
/// so call sites keep compiling when Xcode's own generation is switched off.
enum SymbolName {
    /// Raw identifier for `key`, without backticks.
    static func make(for key: String) throws(SymbolFailure) -> String {
        _ = try checked(key)
        if keywords.contains(key) {
            return try checked(key)
        }

        var text = key.filter { $0 != "'" && $0 != "’" }
        let underscores = text.prefix { $0 == "_" }
        text.removeFirst(underscores.count)

        let words = text
            .split(whereSeparator: isSeparator)
            .flatMap(splitAfterDigits)
        guard !words.isEmpty else {
            throw SymbolFailure("Unable to create a symbol from this key")
        }

        var name = String(underscores)
        for (index, word) in words.enumerated() {
            name += index == 0 && underscores.isEmpty ? firstWord(word) : laterWord(word)
        }
        if name.first?.isNumber == true {
            name = "_" + name
        }
        return try checked(name)
    }

    /// The identifier as it can appear in source: keywords get backticks.
    static func escaped(_ name: String) -> String {
        keywords.contains(name) ? "`\(name)`" : name
    }

    private static func checked(_ name: String) throws(SymbolFailure) -> String {
        guard !reservedPostfixes.contains(name) else {
            throw SymbolFailure("This key is too close to a reserved keyword in Swift")
        }
        return name
    }

    // Emoji and other symbols stay part of the identifier, as in Xcode.
    private static func isSeparator(_ character: Character) -> Bool {
        character.isWhitespace || character.isPunctuation || character.isMathSymbol || character.isCurrencySymbol
    }

    /// `item2go` → `item2`, `go`: a letter after digits starts a new word.
    private static func splitAfterDigits(_ chunk: Substring) -> [Substring] {
        var words: [Substring] = []
        var start = chunk.startIndex
        var previous: Character?
        for index in chunk.indices {
            let character = chunk[index]
            if previous?.isNumber == true, !character.isNumber {
                words.append(chunk[start..<index])
                start = index
            }
            previous = character
        }
        words.append(chunk[start...])
        return words
    }

    private static func firstWord(_ word: Substring) -> String {
        word.first?.isUppercase == true ? word.lowercased() : String(word)
    }

    private static func laterWord(_ word: Substring) -> String {
        guard let first = word.first else { return "" }
        let rest = word.dropFirst()
        return first.isUppercase ? String(first) + rest.lowercased() : first.uppercased() + rest
    }

    /// Names Swift parses as `.self`, `.Type` and `.Protocol` after a type.
    private static let reservedPostfixes: Set<String> = ["self", "Type", "Protocol"]

    static let keywords: Set<String> = [
        "associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func", "import", "init", "inout",
        "internal", "let", "open", "operator", "private", "precedencegroup", "protocol", "public", "rethrows",
        "static", "struct", "subscript", "typealias", "var", "break", "case", "catch", "continue", "default",
        "defer", "do", "else", "fallthrough", "for", "guard", "if", "in", "repeat", "return", "throw", "switch",
        "where", "while", "Any", "as", "await", "false", "is", "nil", "self", "Self", "super", "throws", "true",
        "try",
    ]
}

struct SymbolFailure: Error {
    var message: String

    init(_ message: String) {
        self.message = message
    }
}
