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
            return Self.publicImage(url)
        case .ruleIndex, .ruleFile:
            guard url.query == nil, url.deletingLastPathComponent().absoluteString == RuleRepository.official,
                !url.path(percentEncoded: true).contains("%"), url.pathExtension == "json"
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

    static func publicImage(_ url: URL) -> Bool {
        let path = url.path(percentEncoded: true)
        guard !path.contains("%"), !path.contains("//"), !path.contains("..") else { return false }
        let parts = path.split(separator: "/")
        if url.host == "api.bgm.tv" {
            guard parts.count == 4, parts[0] == "v0", ["subjects", "characters", "persons"].contains(parts[1]),
                parts[2].isASCIIDigits, parts[3] == "image"
            else { return false }
            return ["type=small", "type=medium", "type=large", "type=common", "type=grid"].contains(url.query ?? "")
        }
        guard url.host == "lain.bgm.tv", url.query == nil, parts.count == 6, parts[0] == "pic",
            ["cover", "crt", "mono"].contains(parts[1]), ["s", "m", "l", "c", "g"].contains(parts[2]),
            parts[3].count == 2, parts[4].count == 2, (parts[3] + parts[4]).allSatisfy(\.isHexDigit),
            ["jpg", "jpeg", "png", "webp"].contains(url.pathExtension.lowercased())
        else { return false }
        let stem = parts[5].split(separator: ".", omittingEmptySubsequences: false)
        guard stem.count == 2 else { return false }
        let fields = stem[0].split(separator: "_", omittingEmptySubsequences: false)
        return (fields.count == 1 || fields.count == 2) && fields[0].isASCIIDigits
            && (fields.count == 1
                || ((1...12).contains(fields[1].count)
                    && fields[1].allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }))
    }
}

private extension StringProtocol {
    var isASCIIDigits: Bool { !isEmpty && utf8.allSatisfy { (48...57).contains($0) } }
}
