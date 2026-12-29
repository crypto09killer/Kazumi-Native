import Foundation

/// Grant access only to an explicitly selected HTTPS playlist. A rule
/// doesn't confer access to third-party CDNs, key services or other sites.
public struct HLSGrant: Sendable {
    let root: URL
    let rule: SourceRule?
    let referer: URL?
    let snapshot: NetworkSnapshot
    let token: PlaybackToken

    public static func selected(
        page: URL, media: URL, rule: SourceRule?, snapshot: NetworkSnapshot, token: PlaybackToken
    ) throws -> Self? {
        let denied = PlaybackFailure(.preparing, .init(.policy, proxy: true))
        if media.isFileURL { return nil }
        guard snapshot.route != .invalid else { throw denied }
        let playlist = ["m3u8", "m3u"].contains(media.pathExtension.lowercased())
        let fromSite = rule.map { WebAddress.sameOrigin($0.base, page) } ?? (page == media)
        let approved = fromSite && WebAddress.sameOrigin(page, media) && media.fragment == nil
        if snapshot.route == .system {
            // Under system networking, use the local path only if AVURLAsset
            // cannot apply a required, same-origin Referer to every segment.
            guard playlist, approved, let raw = rule?.referrer, let value = URL(string: raw),
                WebAddress.sameOrigin(value, media)
            else { return nil }
        }
        guard approved, playlist || (rule?.useWebView == true && media.pathExtension.isEmpty) else { throw denied }
        var referer: URL?
        if let raw = rule?.referrer {
            guard let value = URL(string: raw), WebAddress.sameOrigin(media, value),
                value.fragment == nil
            else { throw denied }
            referer = value
        }
        return Self(root: media, rule: rule, referer: referer, snapshot: snapshot, token: token)
    }
}

struct HLSResponse: Sendable {
    let data: Data
    let status: Int
    var location: String?
    var contentRange: String?
    var retryAfter: String?
    var proxyObserved: Bool = false
}

protocol HLSFetching: Sendable {
    func send(_ request: URLRequest, limit: Int) async throws -> HLSResponse
    func stop()
}

/// Rebuild all headers and cookie scope at each hop. No header supplied by
/// the local socket is copied into this request.
struct HLSOrigin: Sendable {
    let grant: HLSGrant
    let routing: CatalogRouting
    let client: any HLSFetching

    func check() throws {
        try Task.checkCancellation()
        guard routing.snapshot.transportEpoch == grant.snapshot.transportEpoch else { throw CancellationError() }
    }

    // Queue time, redirects, and the one transient retry share a wall-clock
    // deadline. URLRequest.timeoutInterval alone restarts on incoming data.
    func fetch(_ item: HLSResource, gate: RequestGate? = nil) async throws -> (Data, URL) {
        let budget = RequestBudget(.seconds(item.kind == .playlist ? 9 : 12))
        return try await withThrowingTaskGroup(of: (Data, URL).self) { tasks in
            tasks.addTask {
                if let gate {
                    return try await gate.perform { try await transfer(item, budget: budget) }
                }
                return try await transfer(item, budget: budget)
            }
            tasks.addTask {
                try await budget.waitUntilExpired()
                throw PlaybackFailure(item.stage, .init(.connect, proxy: grant.snapshot.route != .system))
            }
            defer { tasks.cancelAll() }
            guard let result = try await tasks.next() else { throw CancellationError() }
            return result
        }
    }

    private func transfer(_ item: HLSResource, budget: RequestBudget) async throws -> (Data, URL) {
        var url = item.url
        let limit = item.bytes?.count ?? item.limit
        var retried = false
        var visited: Set<URL> = []
        do {
            for _ in 0...2 {
                try check()
                guard WebAddress.sameOrigin(grant.root, url), url.fragment == nil, visited.insert(url).inserted
                else { throw NetworkFailure(.policy) }
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
                request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
                request.setValue(grant.rule?.userAgent ?? HTTPClient.userAgent, forHTTPHeaderField: "User-Agent")
                if let referer = grant.referer {
                    request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
                    let origin = try WebAddress.checked("/", relativeTo: referer).absoluteString.dropLast()
                    request.setValue(String(origin), forHTTPHeaderField: "Origin")
                }
                if let bytes = item.bytes {
                    request.setValue(
                        "bytes=\(bytes.lowerBound)-\(bytes.upperBound - 1)", forHTTPHeaderField: "Range")
                }
                if let rule = grant.rule {
                    let cookies = try await RuleConnections.shared.cookies(
                        for: rule, at: url, epoch: grant.snapshot.transportEpoch)
                    if !cookies.isEmpty {
                        for (name, value) in HTTPCookie.requestHeaderFields(with: cookies) {
                            request.setValue(value, forHTTPHeaderField: name)
                        }
                    }
                }
                let result: HLSResponse
                while true {
                    try check()
                    try budget.check()
                    request.timeoutInterval = budget.remaining / .seconds(1)
                    do {
                        let response = try await client.send(request, limit: limit)
                        try check()
                        try budget.check()
                        if grant.snapshot.route != .system && !response.proxyObserved {
                            throw NetworkFailure(.policy, proxy: true)
                        }
                        if retried || ![502, 503, 504].contains(response.status)
                            || response.retryAfter != nil || budget.remaining < .seconds(1)
                        {
                            result = response
                            break
                        }
                    } catch let error as URLError {
                        guard !retried, error.code == .networkConnectionLost, budget.remaining >= .seconds(1)
                        else { throw error }
                    }
                    retried = true
                    try await Task.sleep(for: .milliseconds(250))
                }
                if [301, 302, 303, 307, 308].contains(result.status) {
                    guard let value = result.location, value.utf8.count <= 16384, !value.contains("\\"),
                        let target = URL(string: value, relativeTo: url)?.absoluteURL
                    else { throw NetworkFailure(.policy) }
                    url = target
                    continue
                }
                guard [200, 206].contains(result.status) else {
                    throw NetworkFailure.http(result.status, retryAfter: result.retryAfter)
                }
                guard !result.data.isEmpty, result.data.count <= limit else { throw NetworkFailure(.invalidData) }
                if let requested = item.bytes {
                    let prefix = "bytes \(requested.lowerBound)-\(requested.upperBound - 1)/"
                    guard result.status == 206, result.data.count == limit,
                        let header = result.contentRange, header.hasPrefix(prefix),
                        let total = Int(header.dropFirst(prefix.count)), total >= requested.upperBound
                    else { throw NetworkFailure(.invalidData) }
                } else if result.status != 200 || result.contentRange != nil {
                    throw NetworkFailure(.invalidData)
                }
                return (result.data, url)
            }
            throw NetworkFailure(.policy)
        } catch {
            try check()
            if let uri = error as? URLError {
                throw PlaybackFailure(
                    item.stage, NetworkFailure.classify(uri, proxy: grant.snapshot.route != .system))
            }
            throw PlaybackFailure(item.stage, error: error)
        }
    }
}
