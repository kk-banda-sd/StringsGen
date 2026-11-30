/// A conversion specification inside a format string, such as `%1$lld`, `%.2f`, `%@` or `%#@files@`.
public struct FormatSpecifier: Hashable, Sendable {
    public var range: Range<String.Index>
    /// Explicit argument number from `%n$`.
    public var position: Int?
    public var flags: String
    public var width: String
    /// Digits or `*` after the dot; `nil` when there is no precision.
    public var precision: String?
    /// Length modifier such as `ll`, `l` or `h`.
    public var length: String
    public var conversion: Character
    /// Name of the `.stringsdict` variable for `%#@name@`.
    public var variable: String?

    /// The type as `NSStringFormatValueTypeKey` writes it: length and conversion, without flags or precision.
    public var valueType: String {
        length + String(conversion)
    }

    public var isNumeric: Bool {
        Self.numericConversions.contains(conversion)
    }

    /// The specifier without its `n$` position, e.g. `%.2f` for `%2$.2f`.
    public var withoutPosition: String {
        "%" + flags + width + (precision.map { "." + $0 } ?? "") + length + String(conversion)
    }

    /// All specifiers in `format`, in order; `%%` is skipped.
    public static func scan(_ format: String) -> [FormatSpecifier] {
        var specifiers: [FormatSpecifier] = []
        var index = format.startIndex
        while let percent = format[index...].firstIndex(of: "%") {
            let next = format.index(after: percent)
            if next < format.endIndex, format[next] == "%" {
                index = format.index(after: next)
            } else if let specifier = parse(format, at: percent) {
                specifiers.append(specifier)
                index = specifier.range.upperBound
            } else {
                index = next
            }
        }
        return specifiers
    }

    /// Pairs every specifier with the argument it consumes: its explicit position, or the next sequential one.
    /// Inside a `.stringsdict` variable's forms, sequential numbering starts at the variable's own argument.
    public static func arguments(in format: String, startingAt first: Int = 1) -> [(specifier: FormatSpecifier, argument: Int)] {
        var next = first
        return scan(format).map { specifier in
            if let position = specifier.position {
                return (specifier, position)
            }
            defer { next += 1 }
            return (specifier, next)
        }
    }

    /// Rewrites sequential specifiers as positional ones, as `xcstringstool` does for plurals whose number is not the first argument.
    public static func makingPositional(_ format: String) -> String {
        var result = ""
        var cursor = format.startIndex
        var next = 1
        for specifier in scan(format) {
            result += format[cursor..<specifier.range.lowerBound]
            let text = format[specifier.range]
            if specifier.position == nil {
                result += "%\(next)$" + text.dropFirst()
                next += 1
            } else {
                result += text
            }
            cursor = specifier.range.upperBound
        }
        result += format[cursor...]
        return result
    }

    // A space flag is left out on purpose: text like "100% sure" must not read as a specifier.
    private static let flagCharacters: Set<Character> = ["-", "+", "#", "0"]
    private static let lengthModifiers = ["hh", "ll", "h", "l", "q", "L", "z", "t", "j"]
    private static let conversions: Set<Character> = [
        "d", "i", "o", "u", "x", "X", "f", "F", "e", "E", "g", "G", "a", "A", "c", "C", "s", "S", "p", "@",
    ]
    private static let numericConversions: Set<Character> = [
        "d", "i", "o", "u", "x", "X", "f", "F", "e", "E", "g", "G", "a", "A",
    ]

    private static func parse(_ format: String, at percent: String.Index) -> FormatSpecifier? {
        var index = format.index(after: percent)

        func peek() -> Character? {
            index < format.endIndex ? format[index] : nil
        }

        func advance() {
            index = format.index(after: index)
        }

        func digits() -> String {
            var result = ""
            while let character = peek(), character.isASCII, character.isNumber {
                result.append(character)
                advance()
            }
            return result
        }

        var position: Int?
        let afterPercent = index
        let leadingDigits = digits()
        if !leadingDigits.isEmpty, peek() == "$" {
            position = Int(leadingDigits)
            advance()
        } else {
            index = afterPercent
        }

        var flags = ""
        while let character = peek(), flagCharacters.contains(character) {
            flags.append(character)
            advance()
        }

        var width = ""
        if peek() == "*" {
            width = "*"
            advance()
        } else {
            width = digits()
        }

        var precision: String?
        if peek() == "." {
            advance()
            if peek() == "*" {
                precision = "*"
                advance()
            } else {
                precision = digits()
            }
        }

        var length = ""
        for modifier in lengthModifiers where format[index...].hasPrefix(modifier) {
            length = modifier
            index = format.index(index, offsetBy: modifier.count)
            break
        }

        guard let conversion = peek(), conversions.contains(conversion) else { return nil }
        advance()

        var variable: String?
        if conversion == "@", flags.contains("#") {
            guard let close = format[index...].firstIndex(of: "@") else { return nil }
            variable = String(format[index..<close])
            index = format.index(after: close)
        }

        return FormatSpecifier(
            range: percent..<index,
            position: position,
            flags: flags,
            width: width,
            precision: precision,
            length: length,
            conversion: conversion,
            variable: variable
        )
    }
}
