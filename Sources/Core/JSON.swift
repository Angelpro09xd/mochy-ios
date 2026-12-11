// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.
//
// Order-preserving JSON parser. YouTube Music responses are walked "first match wins",
// exactly like the Kotlin PageParser in InnerTubeX, so key order must survive parsing.
// Foundation's JSONSerialization returns unordered dictionaries, hence this small parser.

import Foundation

enum JSONValue {
    case object(JSONObject)
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
}

struct JSONObject {
    var keys: [String] = []
    var values: [JSONValue] = []

    subscript(key: String) -> JSONValue? {
        for (index, candidate) in keys.enumerated() where candidate == key {
            return values[index]
        }
        return nil
    }

    var entries: Zip2Sequence<[String], [JSONValue]> { zip(keys, values) }
}

enum JSONParseError: Error {
    case unexpectedEnd
    case invalid(Int)
}

enum JSONParser {
    static func parse(_ data: Data) throws -> JSONValue {
        try data.withUnsafeBytes { raw -> JSONValue in
            let buffer = raw.bindMemory(to: UInt8.self)
            var parser = Impl(bytes: buffer)
            let value = try parser.parseValue()
            return value
        }
    }

    static func parse(_ text: String) throws -> JSONValue {
        try parse(Data(text.utf8))
    }

    private struct Impl {
        let bytes: UnsafeBufferPointer<UInt8>
        var index = 0

        init(bytes: UnsafeBufferPointer<UInt8>) {
            self.bytes = bytes
        }

        mutating func skipWhitespace() {
            while index < bytes.count {
                let c = bytes[index]
                if c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 {
                    index += 1
                } else {
                    break
                }
            }
        }

        mutating func parseValue() throws -> JSONValue {
            skipWhitespace()
            guard index < bytes.count else { throw JSONParseError.unexpectedEnd }
            switch bytes[index] {
            case UInt8(ascii: "{"): return try parseObject()
            case UInt8(ascii: "["): return try parseArray()
            case UInt8(ascii: "\""): return .string(try parseString())
            case UInt8(ascii: "t"):
                try expectLiteral("true")
                return .bool(true)
            case UInt8(ascii: "f"):
                try expectLiteral("false")
                return .bool(false)
            case UInt8(ascii: "n"):
                try expectLiteral("null")
                return .null
            default:
                return try parseNumber()
            }
        }

        mutating func expectLiteral(_ literal: String) throws {
            for byte in literal.utf8 {
                guard index < bytes.count, bytes[index] == byte else { throw JSONParseError.invalid(index) }
                index += 1
            }
        }

        mutating func parseObject() throws -> JSONValue {
            index += 1 // {
            var object = JSONObject()
            skipWhitespace()
            if index < bytes.count, bytes[index] == UInt8(ascii: "}") {
                index += 1
                return .object(object)
            }
            while true {
                skipWhitespace()
                guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") else { throw JSONParseError.invalid(index) }
                let key = try parseString()
                skipWhitespace()
                guard index < bytes.count, bytes[index] == UInt8(ascii: ":") else { throw JSONParseError.invalid(index) }
                index += 1
                let value = try parseValue()
                object.keys.append(key)
                object.values.append(value)
                skipWhitespace()
                guard index < bytes.count else { throw JSONParseError.unexpectedEnd }
                if bytes[index] == UInt8(ascii: ",") {
                    index += 1
                    continue
                }
                if bytes[index] == UInt8(ascii: "}") {
                    index += 1
                    return .object(object)
                }
                throw JSONParseError.invalid(index)
            }
        }

        mutating func parseArray() throws -> JSONValue {
            index += 1 // [
            var array: [JSONValue] = []
            skipWhitespace()
            if index < bytes.count, bytes[index] == UInt8(ascii: "]") {
                index += 1
                return .array(array)
            }
            while true {
                array.append(try parseValue())
                skipWhitespace()
                guard index < bytes.count else { throw JSONParseError.unexpectedEnd }
                if bytes[index] == UInt8(ascii: ",") {
                    index += 1
                    continue
                }
                if bytes[index] == UInt8(ascii: "]") {
                    index += 1
                    return .array(array)
                }
                throw JSONParseError.invalid(index)
            }
        }

        mutating func parseNumber() throws -> JSONValue {
            let start = index
            while index < bytes.count {
                let c = bytes[index]
                let isNumberByte = (c >= 0x30 && c <= 0x39) || c == UInt8(ascii: "-") || c == UInt8(ascii: "+") ||
                    c == UInt8(ascii: ".") || c == UInt8(ascii: "e") || c == UInt8(ascii: "E")
                if !isNumberByte { break }
                index += 1
            }
            guard index > start else { throw JSONParseError.invalid(start) }
            let text = String(decoding: UnsafeBufferPointer(rebasing: bytes[start ..< index]), as: UTF8.self)
            guard let number = Double(text) else { throw JSONParseError.invalid(start) }
            return .number(number)
        }

        mutating func parseHex4() throws -> UInt32 {
            guard index + 4 <= bytes.count else { throw JSONParseError.unexpectedEnd }
            var value: UInt32 = 0
            for _ in 0 ..< 4 {
                let c = bytes[index]
                value <<= 4
                switch c {
                case 0x30 ... 0x39: value |= UInt32(c - 0x30)
                case 0x41 ... 0x46: value |= UInt32(c - 0x41 + 10)
                case 0x61 ... 0x66: value |= UInt32(c - 0x61 + 10)
                default: throw JSONParseError.invalid(index)
                }
                index += 1
            }
            return value
        }

        mutating func parseString() throws -> String {
            index += 1 // opening quote
            let start = index
            // Fast path: no escapes.
            while index < bytes.count {
                let c = bytes[index]
                if c == UInt8(ascii: "\"") {
                    let text = String(decoding: UnsafeBufferPointer(rebasing: bytes[start ..< index]), as: UTF8.self)
                    index += 1
                    return text
                }
                if c == UInt8(ascii: "\\") { break }
                index += 1
            }
            // Slow path with escapes.
            var output = [UInt8](UnsafeBufferPointer(rebasing: bytes[start ..< index]))
            while index < bytes.count {
                let c = bytes[index]
                if c == UInt8(ascii: "\"") {
                    index += 1
                    return String(decoding: output, as: UTF8.self)
                }
                if c != UInt8(ascii: "\\") {
                    output.append(c)
                    index += 1
                    continue
                }
                index += 1
                guard index < bytes.count else { throw JSONParseError.unexpectedEnd }
                let escape = bytes[index]
                index += 1
                switch escape {
                case UInt8(ascii: "\""): output.append(UInt8(ascii: "\""))
                case UInt8(ascii: "\\"): output.append(UInt8(ascii: "\\"))
                case UInt8(ascii: "/"): output.append(UInt8(ascii: "/"))
                case UInt8(ascii: "b"): output.append(0x08)
                case UInt8(ascii: "f"): output.append(0x0C)
                case UInt8(ascii: "n"): output.append(0x0A)
                case UInt8(ascii: "r"): output.append(0x0D)
                case UInt8(ascii: "t"): output.append(0x09)
                case UInt8(ascii: "u"):
                    var scalarValue = try parseHex4()
                    if scalarValue >= 0xD800, scalarValue < 0xDC00,
                       index + 1 < bytes.count, bytes[index] == UInt8(ascii: "\\"), bytes[index + 1] == UInt8(ascii: "u") {
                        index += 2
                        let low = try parseHex4()
                        if low >= 0xDC00, low < 0xE000 {
                            scalarValue = 0x10000 + ((scalarValue - 0xD800) << 10) + (low - 0xDC00)
                        }
                    }
                    let scalar = Unicode.Scalar(scalarValue) ?? "\u{FFFD}"
                    output.append(contentsOf: Array(String(Character(scalar)).utf8))
                default:
                    throw JSONParseError.invalid(index)
                }
            }
            throw JSONParseError.unexpectedEnd
        }
    }
}

/// Null-tolerant navigation wrapper, mirroring the Kotlin helpers (`o`, `s`, `arr`, `text`, `runs`, `find*`).
struct J {
    let value: JSONValue?

    init(_ value: JSONValue?) {
        self.value = value
    }

    static let none = J(nil)

    var exists: Bool {
        if case .some(.null) = value { return false }
        return value != nil
    }

    var object: JSONObject? {
        if case let .object(object)? = value { return object }
        return nil
    }

    var isObject: Bool { object != nil }

    var array: [J]? {
        if case let .array(items)? = value { return items.map { J($0) } }
        return nil
    }

    var arrayOrEmpty: [J] { array ?? [] }

    var string: String? {
        if case let .string(text)? = value { return text }
        return nil
    }

    var double: Double? {
        switch value {
        case let .number(number)?: return number
        case let .string(text)?: return Double(text)
        default: return nil
        }
    }

    var int: Int? { double.map { Int($0) } }

    var int64: Int64? {
        switch value {
        case let .number(number)?: return Int64(number)
        case let .string(text)?: return Int64(text)
        default: return nil
        }
    }

    var bool: Bool? {
        if case let .bool(flag)? = value { return flag }
        return nil
    }

    subscript(key: String) -> J {
        J(object?[key])
    }

    subscript(position: Int) -> J {
        guard case let .array(items)? = value, position >= 0, position < items.count else { return .none }
        return J(items[position])
    }

    /// Like Kotlin `o(key)`: the child only if it is an object.
    func o(_ key: String) -> J? {
        let child = self[key]
        return child.isObject ? child : nil
    }

    /// Like Kotlin `s(key)`: the child only if it is a string.
    func s(_ key: String) -> String? {
        self[key].string
    }

    var runs: [J] {
        self["runs"].arrayOrEmpty.filter(\.isObject)
    }

    /// simpleText or concatenated runs, nil when blank.
    var text: String? {
        guard isObject else { return nil }
        if let simple = s("simpleText") {
            return simple.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : simple
        }
        guard let runs = self["runs"].array else { return nil }
        let joined = runs.map { $0.s("text") ?? "" }.joined()
        return joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : joined
    }

    /// Depth-first search; returns the first non-nil match.
    func findElement(_ match: (J) -> J?) -> J? {
        switch value {
        case let .object(object)?:
            if let hit = match(self) { return hit }
            for child in object.values {
                if let hit = J(child).findElement(match) { return hit }
            }
            return nil
        case let .array(items)?:
            for child in items {
                if let hit = J(child).findElement(match) { return hit }
            }
            return nil
        default:
            return nil
        }
    }

    func findElement(_ key: String) -> J? {
        findElement { node in
            let child = node[key]
            return child.exists ? child : nil
        }
    }

    func findObject(_ key: String) -> J? {
        findElement { node in node.o(key) }
    }

    func findObject(keys: Set<String>) -> J? {
        findElement { node in
            guard let object = node.object else { return nil }
            for (key, value) in object.entries where keys.contains(key) {
                if case .object = value { return J(value) }
            }
            return nil
        }
    }

    func findObjects(_ key: String) -> [J] {
        findObjects(keys: [key]).map(\.1)
    }

    func findObjects(keys: Set<String>, skipped: Set<String> = []) -> [(String, J)] {
        var result: [(String, J)] = []
        func walk(_ node: JSONValue?) {
            switch node {
            case let .object(object)?:
                for (key, value) in object.entries {
                    if skipped.contains(key) { continue }
                    if keys.contains(key), case .object = value {
                        result.append((key, J(value)))
                    } else {
                        walk(value)
                    }
                }
            case let .array(items)?:
                for item in items { walk(item) }
            default:
                break
            }
        }
        walk(value)
        return result
    }

    func findString(_ key: String, accept: (String) -> Bool = { _ in true }) -> String? {
        let hit = findElement { node in
            guard let text = node[key].string, accept(text) else { return nil }
            return node[key]
        }
        return hit?.string
    }
}

extension Optional where Wrapped == J {
    /// Lets optional chains fall back to an empty node, like Kotlin's nullable receivers.
    var orNone: J { self ?? J.none }
}
