import Foundation

// MARK: - A JSON value that keeps everything the page sent (library items are the page's own records: the app hands them back untouched)

enum TJSON: Codable, Equatable, Hashable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([TJSON])
    case object([String: TJSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([TJSON].self) { self = .array(a) }
        else if let o = try? c.decode([String: TJSON].self) { self = .object(o) }
        else { self = .null }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    static func parse(_ data: Data) -> TJSON? { try? JSONDecoder().decode(TJSON.self, from: data) }

    subscript(key: String) -> TJSON {
        if case .object(let o) = self { return o[key] ?? .null }
        return .null
    }

    var isNull: Bool { if case .null = self { return true }; return false }
    var object: [String: TJSON]? { if case .object(let o) = self { return o }; return nil }
    var list: [TJSON] { if case .array(let a) = self { return a }; return [] }

    /// A string (a number is written out as a person would read it; anything else is empty).
    var text: String {
        switch self {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        default: return ""
        }
    }

    var number: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s)
        default: return nil
        }
    }

    var boolValue: Bool { if case .bool(let b) = self { return b }; return false }

    /// Strings of an array (numbers written out, empty ones dropped).
    var strings: [String] { list.map(\.text).filter { !$0.isEmpty } }

    /// A plain `Any` for `JSONSerialization` (request bodies).
    var any: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let n): return n
        case .string(let s): return s
        case .array(let a): return a.map(\.any)
        case .object(let o): return o.mapValues(\.any)
        }
    }

    /// One compact line of the whole value (a library item the page stored in a shape the app does not know).
    var compact: String {
        guard let data = try? JSONEncoder().encode(self), let s = String(data: data, encoding: .utf8) else { return "" }
        return s
    }
}
