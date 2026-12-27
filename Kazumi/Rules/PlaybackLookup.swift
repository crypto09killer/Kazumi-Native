import Foundation
import KazumiCore
import Observation

/// Only the interactive search fans out. Automatic playback sends a public
/// title to one enabled rule at a time, stopping at the first usable episode.
@MainActor @Observable
final class PlaybackLookup {
    struct Suggestion: Identifiable {
        let id = UUID()
        let rule: SourceRule
        let hit: RuleHit
    }

    private let request: PlayRequest
    private let saved: RuleBinding?
    private let store: RuleStore
    private let transport: any RuleTransport
    private var remaining: ArraySlice<SourceRule>
    private let count: Int
    private var suggestions: [Suggestion] = []
    private var failure: String?
    private(set) var currentRule: SourceRule?
    var status: String {
        guard let currentRule else { return "" }
        return currentRule.name + (count > 1 ? " · \(count - remaining.count)/\(count)" : "")
    }
    var hasNext: Bool { !remaining.isEmpty }
    var manualRequest: PlayRequest {
        var result = request
        result.suggestions = suggestions.filter { store.enabled.contains($0.rule) }
        result.explanation = failure
        return result
    }

    init(
        request: PlayRequest, binding: RuleBinding?, store: RuleStore, transport: any RuleTransport,
        lastSuccessful: @autoclosure () -> String?, timeout: Duration = .seconds(6)
    ) {
        self.request = request
        self.store = store
        let enabled = store.enabled
        let bound = enabled.first { $0.id == binding?.ruleID }
        saved = bound == nil ? nil : binding
        var ordered = [bound].compactMap { $0 }
        if enabled.count > ordered.count, request.action == .play, request.show.id > 0, store.automaticMatching,
            request.show.title.nonEmpty != nil, (1...100_000).contains(request.number)
        {
            ordered += AutomaticSourceMatch.ordered(enabled, lastSuccessful: lastSuccessful())
                .filter { $0.id != bound?.id }
        }
        remaining = ordered[...]
        count = ordered.count
        // Keep the existing timeout policy for an explicitly bound source
        // when there is no alternative, including manual downloads.
        self.transport =
            bound != nil && count == 1
            ? transport : TimedRuleTransport(base: transport, timeout: timeout)
    }

    func next() async throws -> Playlist? {
        while let rule = remaining.popFirst() {
            try Task.checkCancellation()
            let binding = saved?.ruleID == rule.id ? saved : nil
            func allowed() -> Bool {
                (binding != nil || store.automaticMatching) && store.enabled.contains(rule)
            }
            guard allowed() else { continue }
            currentRule = rule
            do {
                let match: RuleBinding
                let roads: [SourceRoad]
                if let binding {
                    roads = try await rule.roads(source: binding.source, using: transport)
                    match = binding
                } else {
                    let hits = try await rule.search(request.show.title, using: transport)
                    try Task.checkCancellation()
                    guard allowed() else { continue }
                    let hit = AutomaticSourceMatch.uniqueHit(for: request.show, in: hits)
                    if suggestions.count < 8 {
                        let candidates = hit.map { [$0] } ?? Array(hits.prefix(3))
                        suggestions += candidates.prefix(8 - suggestions.count).map {
                            Suggestion(rule: rule, hit: $0)
                        }
                    }
                    guard let hit else {
                        failure = hits.isEmpty ? "没有找到同名作品，可以换个片名再试。" : "片名无法唯一确认，请核对作品和季度。"
                        continue
                    }
                    guard let host = try rule.chapterRequest(for: hit.source).url?.host(),
                        rule.targets.contains(host)
                    else {
                        failure = "匹配条目的站点与规则不一致，请手动核对。"
                        continue
                    }
                    roads = try await rule.roads(source: hit.source, using: transport)
                    guard
                        let confirmed = AutomaticSourceMatch.binding(
                            ruleID: rule.id, hit: hit, roads: roads, episode: request.number)
                    else {
                        failure = "无法确认第 \(request.number) 集，请核对分集和线路。"
                        continue
                    }
                    match = confirmed
                }
                try Task.checkCancellation()
                guard allowed() else { continue }
                var queue = try Playlist.provider(request, rule: rule, match: match, roads: roads)
                failure = nil
                // Retain matches until the player is ready, including the last
                // candidate. A failed media URL can then be changed without re-searching.
                if hasNext || !suggestions.isEmpty { queue.lookup = self }
                return queue
            } catch {
                try Task.checkCancellation()
                failure = readableError(error)
            }
        }
        return nil
    }
}

/// A slow site must not hold the entire sequential search behind HTTP retries.
private struct TimedRuleTransport: RuleTransport {
    let base: any RuleTransport
    let timeout: Duration

    func load(_ request: URLRequest, for rule: SourceRule) async throws -> Data {
        try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask { try await base.load(request, for: rule) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let data = try await group.next() else { throw CancellationError() }
            return data
        }
    }
}
