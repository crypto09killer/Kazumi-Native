import Foundation

public enum RequestCategory: Sendable, Hashable {
    case publicCatalog, publicEpisodes, search, artwork, ruleIndex, ruleFile, customRepository, ruleSite
    case account, signedRequest, personalMedia, webDAV, playback, download, unknown

    /// This is a ceiling. Each adapter also has to validate the source resource
    /// and build a new request for an explicitly approved destination.
    func allowsAlternates(for request: URLRequest) -> Bool {
        guard request.httpMethod == "GET", request.httpBody == nil, request.httpBodyStream == nil,
            let url = request.url, WebAddress.allowed(url), url.port == nil, url.fragment == nil,
            request.allHTTPHeaderFields?.keys.allSatisfy({
                ["accept", "accept-language", "user-agent", "cache-control"].contains($0.lowercased())
            }) != false
        else { return false }
        switch self {
        case .publicCatalog, .publicEpisodes:
            return allowsPublicMetadata(url)
        case .artwork:
            return PublicImageID(url) != nil
        case .ruleIndex, .ruleFile:
            guard url.query == nil, url.deletingLastPathComponent().absoluteString == RuleRepository.official,
                url.pathExtension == "json", let name = url.lastPathComponent.nonEmpty,
                !name.contains(where: { "/\\%?#".contains($0) || $0.isNewline }), !name.contains(".."),
                (try? RuleEndpoint.raw.request(name).url) == url
            else { return false }
            return (url.lastPathComponent == "index.json") == (self == .ruleIndex)
        default: return false
        }
    }

    private func allowsPublicMetadata(_ url: URL) -> Bool {
        let path = url.path(percentEncoded: true)
        guard !path.contains("%"), !path.contains("//"),
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return false }
        let items = components.queryItems ?? []
        let names = Set(items.map(\.name))
        guard names.count == items.count,
            items.allSatisfy({ item in
                guard let raw = item.value else { return false }
                if item.name == "sort" { return ["date", "rank"].contains(raw) }
                return raw.count <= 9 && raw.isASCIIDigits
            })
        else { return false }
        if self == .publicEpisodes {
            return url.host == "api.bgm.tv" && path == "/v0/episodes" && names.contains("subject_id")
                && names.isSubset(of: ["subject_id", "type", "limit", "offset"])
        }
        if url.host == "next.bgm.tv" {
            return path == "/p1/trending/subjects" && names.isSubset(of: ["type", "limit", "offset"])
        }
        guard url.host == "api.bgm.tv" else { return false }
        if path == "/v0/subjects" {
            return names.isSubset(of: ["type", "sort", "year", "month", "limit", "offset"])
        }
        guard items.isEmpty else { return false }
        if path == "/calendar" { return true }
        let parts = path.split(separator: "/")
        return (parts.count == 3 || parts.count == 4) && parts[0] == "v0" && parts[1] == "subjects"
            && parts[2].isASCIIDigits
            && (parts.count == 3 || ["subjects", "persons", "characters"].contains(parts[3]))
    }
}

/// The API route and the public CDN filename must identify the same resource.
/// Characters and people can share the crt directory, but not the type marker.
public enum PublicImageID: Equatable, Sendable {
    case subject(Int), character(Int), person(Int)

    public init?(_ url: URL) {
        let path = url.path(percentEncoded: true)
        guard WebAddress.allowed(url), url.port == nil, url.fragment == nil,
            !path.contains("%"), !path.contains("//"), !path.contains(".."), !path.hasSuffix("/")
        else {
            return nil
        }
        var parts = path.split(separator: "/")
        if url.host == "api.bgm.tv" {
            guard parts.count == 4, parts[0] == "v0", parts[3] == "image",
                let id = Self.number(parts[2]),
                ["type=small", "type=medium", "type=large", "type=common", "type=grid"].contains(url.query ?? "")
            else { return nil }
            switch parts[1] {
            case "subjects": self = .subject(id)
            case "characters": self = .character(id)
            case "persons": self = .person(id)
            default: return nil
            }
            return
        }
        guard url.host == "lain.bgm.tv", url.query == nil else { return nil }
        if parts.first == "r" {
            guard parts.count == 8 else { return nil }
            let dimensions = parts[1].split(separator: "x", omittingEmptySubsequences: false)
            guard (1...2).contains(dimensions.count),
                dimensions.allSatisfy({ $0.count <= 4 && Self.number($0) != nil })
            else { return nil }
            parts.removeFirst(2)
        }
        guard parts.count == 6, parts[0] == "pic", ["s", "m", "l", "c", "g"].contains(parts[2]),
            parts[3].count == 2, parts[4].count == 2, (parts[3] + parts[4]).allSatisfy(\.isHexDigit)
        else { return nil }
        let name = parts[5].split(separator: ".", omittingEmptySubsequences: false)
        guard name.count == 2, ["jpg", "jpeg", "png", "webp"].contains(name[1].lowercased()) else { return nil }
        let fields = name[0].split(separator: "_", omittingEmptySubsequences: false)
        guard (1...3).contains(fields.count), let id = Self.number(fields[0]) else { return nil }
        if fields.count > 1 {
            let suffix = fields[fields.count - 1]
            guard (1...12).contains(suffix.count),
                suffix.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
            else { return nil }
        }
        let marker = fields.count == 3 ? fields[1] : nil
        switch (parts[1], marker) {
        case ("cover", nil): self = .subject(id)
        case ("crt", nil), ("crt", "crt"): self = .character(id)
        case ("mono", nil), ("mono", "prsn"), ("crt", "prsn"): self = .person(id)
        default: return nil
        }
    }

    private static func number(_ value: Substring) -> Int? {
        guard value.count <= 10, value.first != "0", value.isASCIIDigits else { return nil }
        return Int(value)
    }
}

private extension StringProtocol {
    var isASCIIDigits: Bool { !isEmpty && utf8.allSatisfy { (48...57).contains($0) } }
}
