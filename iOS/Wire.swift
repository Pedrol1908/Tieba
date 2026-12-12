import Foundation

struct Failure: LocalizedError {
    let message: String
    init(_ text: String) { message = text }
    var errorDescription: String? { message }
}

extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    func or(_ fallback: @autoclosure () -> String) -> String { isEmpty ? fallback() : self }
    var number: Int { Int(self) ?? 0 }
    var encoded: String {
        addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? ""
    }
    var secureURL: URL? {
        guard var parts = URLComponents(string: hasPrefix("//") ? "https:" + self : self),
              ["http","https"].contains(parts.scheme?.lowercased()), parts.host != nil,
              parts.user == nil, parts.password == nil else { return nil }
        parts.scheme = "https"
        return parts.url
    }
}

typealias Object = [String: Any]

/// Shared view over JSON and protobuf fields. Identifiers stay integral up to UInt64.max.
struct Node {
    let raw: Any
    init(_ value: Any? = nil) { raw = value ?? NSNull() }
    init(json: Data) throws { raw = try JSONSerialization.jsonObject(with: json) }
    var present: Bool { !(raw is NSNull) }
    var dict: Object { raw as? Object ?? [:] }
    subscript(_ name: String) -> Node { Node(dict[name]) }
    var list: [Node] { (raw as? [Any] ?? []).map { Node($0) } }
    var value: String { (raw as? String) ?? (raw as? NSNumber)?.stringValue ?? "" }
    var int: Int { value.number }
    var yes: Bool { value == "1" || value == "true" }
    func text(_ keys: String...) -> String {
        for k in keys { let v = self[k].value; if !v.isEmpty { return v } }
        return ""
    }
    func rows(_ keys: String...) -> [Node] {
        for k in keys { let v = self[k].list; if !v.isEmpty { return v } }
        return []
    }
}

struct Schema: Decodable {
    struct Field: Decodable {
        let id: Int
        let name, kind: String
        let many: Bool
    }
    struct RPC: Decodable { let path, request, response: String }
    let messages: [String: [Field]]
    let routes: [String: RPC]
    static func load(_ file: URL?) throws -> Schema {
        guard let file else { throw Failure("未找到协议文件") }
        return try JSONDecoder().decode(Schema.self, from: Data(contentsOf: file))
    }
}

struct Wire {
    let schema: Schema
    private let byID: [String: [Int: Schema.Field]]
    init(_ schema: Schema) {
        self.schema = schema
        byID = schema.messages.mapValues { Dictionary(uniqueKeysWithValues: $0.map { ($0.id, $0) }) }
    }
    static let bundled = Result { try Wire(Schema.load(Bundle.main.url(forResource: "Schema", withExtension: "json"))) }
    private static func varint(_ value: UInt64, into data: inout Data) {
        var n = value
        while n >= 128 {
            data.append(UInt8(truncatingIfNeeded: n) | 0x80)
            n >>= 7
        }
        data.append(UInt8(n))
    }

    func encode(_ name: String, _ object: Object) throws -> Data {
        guard let fields = schema.messages[name] else { throw Failure("未知消息 \(name)") }
        var data = Data()
        let unused = Set(object.keys).subtracting(fields.map(\.name))
        guard unused.isEmpty else { throw Failure("无效参数 \(name) · \(unused.sorted().joined(separator: ", "))") }
        for field in fields {
            guard let raw = object[field.name] else { continue }
            let items: [Any] = field.many ? (raw as? [Any] ?? []) : [raw]
            for item in items {
                let tag = UInt64(field.id) << 3
                let s = Node(item).value
                switch field.kind {
                case "double":
                    guard let x = Double(s) else { throw Failure("无效数值 \(field.name)") }
                    Self.varint(tag | 1, into: &data)
                    var bits = x.bitPattern.littleEndian
                    withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
                case "int32","int64","bool","uint32","uint64":
                    guard let n = UInt64(s) ?? Int64(s).map({ UInt64(bitPattern: $0) }) else {
                        throw Failure("无效整数 \(field.name)")
                    }
                    Self.varint(tag, into: &data)
                    Self.varint(n, into: &data)
                default:
                    let payload: Data
                    if field.kind == "string" { payload = Data(s.utf8) }
                    else if let obj = item as? Object { payload = try encode(field.kind, obj) }
                    else { throw Failure("字段类型错误 \(field.name)") }
                    Self.varint(tag | 2, into: &data)
                    Self.varint(UInt64(payload.count), into: &data)
                    data.append(payload)
                }
            }
        }
        return data
    }

    func decode(_ name: String, _ data: Data) throws -> Node {
        guard !data.isEmpty, data.count <= 24 * 1024 * 1024 else { throw Failure("返回的数据长度异常") }
        var input = Reader(bytes: Array(data))
        return Node(try input.read(name, fields: byID, end: data.count, depth: 0))
    }

    private struct Reader {
        let bytes: [UInt8]
        var pos = 0
        var remaining = 250_000
        let invalid = Failure("服务端数据格式无效或已截断")
        mutating func varint(_ end: Int) throws -> UInt64 {
            var n: UInt64 = 0
            for shift in stride(from: 0, through: 63, by: 7) {
                guard pos < end else { throw invalid }
                let byte = bytes[pos]
                pos += 1
                guard shift < 63 || byte < 2 else { throw invalid }
                n |= UInt64(byte & 127) << shift
                if byte < 128 { return n }
            }
            throw invalid
        }
        func scalar(_ value: UInt64, _ kind: String) -> Any {
            switch kind {
            case "int32": return Int32(truncatingIfNeeded: value)
            case "int64": return Int64(bitPattern: value)
            default: return value
            }
        }
        mutating func read(_ name: String, fields: [String: [Int: Schema.Field]], end: Int, depth: Int) throws -> Object {
            guard depth <= 40, let known = fields[name] else { throw invalid }
            var object: Object = [:]
            var arrays: [String: [Any]] = [:]
            while pos < end {
                remaining -= 1
                let key = try varint(end)
                guard remaining >= 0, key >= 8, key <= UInt32.max else { throw invalid }
                let f = known[Int(key >> 3)]
                let value: Any
                switch key & 7 {
                case 0:
                    let x = try varint(end)
                    guard let f else { continue }
                    value = scalar(x, f.kind)
                case 1, 5:
                    let count = key & 7 == 1 ? 8 : 4
                    guard count <= end - pos else { throw invalid }
                    let bits = bytes[pos..<(pos + count)].reversed().reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
                    pos += count
                    guard f?.kind == "double" else { continue }
                    value = Double(bitPattern: bits)
                case 2:
                    let size = try varint(end)
                    guard size <= UInt64(end - pos) else { throw invalid }
                    let limit = pos + Int(size)
                    guard let f else { pos = limit; continue }
                    if f.kind == "string" {
                        value = String(decoding: bytes[pos..<limit], as: UTF8.self)
                        pos = limit
                    } else if f.many && fields[f.kind] == nil {
                        while pos < limit {
                            remaining -= 1
                            guard remaining >= 0 else { throw invalid }
                            let x = try varint(limit)
                            arrays[f.name, default: []].append(scalar(x, f.kind))
                        }
                        continue
                    } else {
                        value = try read(f.kind, fields: fields, end: limit, depth: depth + 1)
                    }
                default: throw invalid
                }
                if let f {
                    if f.many { arrays[f.name, default: []].append(value) }
                    else { object[f.name] = value }
                }
            }
            for (key, array) in arrays { object[key] = array }
            return object
        }
    }
}
