import CXPath
import CoreFoundation
import Foundation

/// A node may only be used while its owning HTML document is in scope.
final class HTMLDocument {
    private let doc: OpaquePointer
    let utf8: Data

    /// Prefer valid UTF-8, including pages with a stale legacy meta tag.
    /// Convert only declared Chinese encodings. Never guess a site from bytes.
    static func normalized(_ data: Data) throws -> Data {
        let header = String(decoding: data.prefix(4096), as: UTF8.self).lowercased()
        guard
            header.range(
                of: #"<meta\b[^>]*\bcharset\s*=\s*["']?\s*(?:gbk|gb2312|gb18030)\b"#, options: .regularExpression)
                != nil,
            String(data: data, encoding: .utf8) == nil
        else { return data }
        let chinese = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        guard let value = String(data: data, encoding: chinese), value.utf8.count <= 6 << 20 else {
            throw MediaError.unexpectedData
        }
        return Data(value.utf8)
    }

    init(_ data: Data) throws {
        guard data.count <= 6 << 20 else { throw MediaError.tooLarge }
        utf8 = try Self.normalized(data)
        guard let handle = utf8.withUnsafeBytes({ kz_open($0.baseAddress, $0.count) }) else {
            throw MediaError.message("无法读取网页，请检查响应格式。")
        }
        doc = handle
    }

    deinit { kz_close(doc) }

    static func validate(_ expression: String) throws {
        guard !expression.isEmpty, expression.utf8.count <= 2048, !expression.contains("\u{0}"),
            kz_valid(expression) != 0
        else { throw MediaError.message("XPath 表达式无效，请检查规则。") }
    }

    func query(_ expression: String, in node: OpaquePointer? = nil, limit: Int = 3000) throws -> [OpaquePointer] {
        // Kazumi's leading // is relative inside each search hit or road, including both sides of a union.
        let path =
            node == nil
            ? expression
            : expression.replacingOccurrences(of: #"(^|\|)\s*//"#, with: "$1.//", options: .regularExpression)
        guard let list = kz_query(doc, node, path) else { throw MediaError.message("XPath 未能返回节点列表。") }
        defer { kz_release(list) }
        let n = min(Int(kz_count(list)), limit)
        return (0..<n).compactMap { kz_at(list, Int32($0)) }
    }

    func value(_ expression: String, in node: OpaquePointer, attribute: String? = nil) throws -> String {
        let path = expression.replacingOccurrences(
            of: #"(^|[|(,])\s*//"#, with: "$1.//", options: .regularExpression)
        var raw: UnsafeMutablePointer<CChar>?
        guard kz_value(doc, node, path, attribute, &raw) != 0 else {
            throw MediaError.message("XPath 未能返回节点或字符串。")
        }
        guard let raw else { return "" }
        defer { kz_free(raw) }
        return String(cString: raw).trimmed
    }

    func episodeLabel(_ node: OpaquePointer) -> String {
        guard let link = kz_link_element(node) else { return "" }
        let visible = text(link)
        if !visible.isEmpty {
            // Preserve boundaries between adjacent numbers. "2 0" does not mean 20.
            return visible.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        // On an icon-only link use just an explicit episode label. Do not infer
        // an episode from the URL, a row position or conflicting descriptions.
        let labels = ["aria-label", "title"].map { text(link, attribute: $0) }.filter { !$0.isEmpty }
        guard let first = labels.first, let number = SourceEpisode.bareNumber(in: first),
            (1...100_000).contains(number),
            labels.dropFirst().allSatisfy({ SourceEpisode.bareNumber(in: $0) == number })
        else { return "" }
        return first
    }

    func text(_ node: OpaquePointer?, attribute: String? = nil) -> String {
        guard let node, let string = kz_read(node, attribute) else { return "" }
        defer { kz_free(string) }
        return String(cString: string).trimmed
    }
}

struct JSONPath: Sendable {
    private enum Step: Sendable { case key(String), index(Int), all }
    private let steps: [Step]

    init(_ expression: String) throws {
        let invalid = MediaError.message("JSONPath 无效，仅支持属性、数组索引、引号键和 [*]。")
        guard expression.first == "$", expression.utf8.count <= 512 else { throw invalid }
        var path = expression.dropFirst()
        var segments: [Step] = []
        while let ch = path.first {
            path.removeFirst()
            switch ch {
            case ".":
                let key = path.prefix { $0.isLetter || $0.isNumber || "_$-".contains($0) }
                guard !key.isEmpty else { throw invalid }
                segments.append(.key(String(key)))
                path.removeFirst(key.count)
            case "[":
                if let quote = path.first, quote == "\"" || quote == "'" {
                    path.removeFirst()
                    var key = ""
                    while let c = path.first, c != quote {
                        path.removeFirst()
                        if c == "\\" {
                            guard let escaped = path.popFirst() else { throw invalid }
                            key.append(escaped)
                        } else {
                            key.append(c)
                        }
                    }
                    guard path.popFirst() == quote, path.popFirst() == "]" else { throw invalid }
                    segments.append(.key(key))
                } else {
                    guard let end = path.firstIndex(of: "]") else { throw invalid }
                    let content = String(path[..<end]).trimmed
                    if content == "*" {
                        segments.append(.all)
                    } else if let index = Int(content), index >= 0 {
                        segments.append(.index(index))
                    } else {
                        throw invalid
                    }
                    path = path[path.index(after: end)...]
                }
            default: throw invalid
            }
        }
        steps = segments
    }

    func values(_ root: JSONValue) -> [JSONValue] {
        var nodes = [root]
        for step in steps {
            var result: [JSONValue] = []
            for node in nodes {
                switch step {
                case .key(let name):
                    if let value = node.object[name] { result.append(value) }
                case .index(let index):
                    if node.items.indices.contains(index) { result.append(node.items[index]) }
                case .all:
                    if case .object(let obj) = node {
                        result.append(contentsOf: obj.keys.sorted().compactMap { obj[$0] }.prefix(5000))
                    } else {
                        result.append(contentsOf: node.items.prefix(5000))
                    }
                }
                if result.count >= 5000 { break }
            }
            nodes = Array(result.prefix(5000))
        }
        return nodes
    }

    func first(_ root: JSONValue) -> JSONValue { values(root).first ?? .null }
}
