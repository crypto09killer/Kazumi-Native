import Foundation

struct HLSLocalRequest: Sendable {
    enum Invalid: Error { case request, range, missing, busy }
    let path: String
    let head: Bool
    let range: String?
    static let headerLimit = 8192

    init(_ bytes: Data, port: UInt16) throws {
        guard bytes.count <= Self.headerLimit, let raw = String(data: bytes, encoding: .ascii),
            raw.hasSuffix("\r\n\r\n")
        else { throw Invalid.request }
        let lines = raw.components(separatedBy: "\r\n").dropLast(2)
        let components = lines.first?.split(separator: " ", omittingEmptySubsequences: false) ?? []
        guard components.count == 3, ["GET", "HEAD"].contains(components[0]),
            components[2] == "HTTP/1.1", components[1].hasPrefix("/"),
            components[1].utf8.count < 128,
            components[1].utf8.allSatisfy({
                (48...57).contains($0) || (97...122).contains($0) || [45, 46, 47].contains($0)
            })
        else { throw Invalid.request }
        var fields = [String: String]()
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex,
                !line.contains("\r"), !line.contains("\n")
            else { throw Invalid.request }
            let key = line[..<colon].lowercased()
            guard !key.contains(where: \.isWhitespace), fields[key] == nil else { throw Invalid.request }
            fields[key] = String(line[line.index(after: colon)...]).trimmed
        }
        let local = "127.0.0.1:" + String(port)
        guard fields["host"] == local, fields["origin"].map({ $0 == "http://" + local }) ?? true,
            fields["transfer-encoding"] == nil, fields["content-length", default: "0"] == "0"
        else { throw Invalid.request }
        head = components[0] == "HEAD"
        path = String(components[1])
        if let range = fields["range"] {
            guard range.hasPrefix("bytes="), range.dropFirst(6).allSatisfy({ $0.isNumber || $0 == "-" }),
                range.filter({ $0 == "-" }).count == 1, range.count > 7, range.count <= 48
            else { throw Invalid.range }
        }
        range = fields["range"]
    }

    private func slice(of count: Int) throws -> Range<Int> {
        guard let range else { return 0..<count }
        let parts = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
        if parts[0].isEmpty {
            guard let length = Int(parts[1]), length > 0 else { throw Invalid.range }
            return max(count - length, 0)..<count
        }
        guard let start = Int(parts[0]), start >= 0, start < count else { throw Invalid.range }
        if parts[1].isEmpty { return start..<count }
        guard let end = Int(parts[1]), start <= end else { throw Invalid.range }
        return start..<(min(count - 1, end) + 1)
    }

    func response(_ value: Data, type: String) throws -> Data {
        let region = try slice(of: value.count)
        var headers = [
            range == nil ? "HTTP/1.1 200 OK" : "HTTP/1.1 206 Partial Content",
            "Content-Type: \(type)", "Content-Length: \(region.count)", "Accept-Ranges: bytes",
            "Cache-Control: no-store", "Connection: close",
        ]
        if range != nil {
            headers.append("Content-Range: bytes \(region.lowerBound)-\(region.upperBound - 1)/\(value.count)")
        }
        var reply = Data((headers.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if !head {
            reply.append(value[(value.startIndex + region.lowerBound)..<(value.startIndex + region.upperBound)])
        }
        return reply
    }

    static func reject(_ error: Error) -> Data {
        let status =
            switch error as? Invalid {
            case .request: "400 Bad Request"
            case .range: "416 Range Not Satisfiable"
            case .missing: "404 Not Found"
            case .busy: "503 Service Unavailable"
            case nil: "502 Bad Gateway"
            }
        return Data(
            "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n".utf8)
    }
}
