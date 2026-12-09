extension LocalizedValue {
    /// What each argument number is read as, across the format, plural forms and device variants.
    /// `nil` when the value references a `.stringsdict` variable it does not define, or uses one argument as two kinds.
    public func argumentKinds() -> [Int: ArgumentKind]? {
        var kinds: [Int: ArgumentKind] = [:]
        return collect(into: &kinds) ? kinds : nil
    }

    private func collect(into kinds: inout [Int: ArgumentKind]) -> Bool {
        switch self {
        case .text(let text):
            return Self.scan(text, startingAt: 1, into: &kinds, variables: [:])
        case .formatted(let format, let variables):
            return Self.scan(format, startingAt: 1, into: &kinds, variables: variables)
        case .device(let variants):
            return variants.values.allSatisfy { $0.collect(into: &kinds) }
        }
    }

    private static func scan(
        _ format: String,
        startingAt first: Int,
        into kinds: inout [Int: ArgumentKind],
        variables: [String: PluralVariable]
    ) -> Bool {
        for (specifier, argument) in FormatSpecifier.arguments(in: format, startingAt: first) {
            guard let name = specifier.variable else {
                guard record(ArgumentKind(specifier), at: argument, in: &kinds) else { return false }
                continue
            }
            guard let variable = variables[name] else { return false }
            for form in variable.forms.values {
                guard scan(form, startingAt: argument, into: &kinds, variables: [:]) else { return false }
            }
        }
        return true
    }

    private static func record(_ kind: ArgumentKind, at argument: Int, in kinds: inout [Int: ArgumentKind]) -> Bool {
        if let existing = kinds[argument], existing != kind {
            return false
        }
        kinds[argument] = kind
        return true
    }
}

/// How `String(format:)` reads an argument; two specifiers are interchangeable when their kinds match.
public enum ArgumentKind: Hashable, Sendable {
    case object
    case int32
    case int64
    case double
    case other(String)

    public init(_ specifier: FormatSpecifier) {
        let wide = ["l", "ll", "q", "z", "t", "j"].contains(specifier.length)
        switch specifier.conversion {
        case "@": self = .object
        case "d", "i", "u", "x", "X", "o": self = wide ? .int64 : .int32
        case "f", "F", "e", "E", "g", "G", "a", "A": self = .double
        default: self = .other(specifier.valueType)
        }
    }
}
