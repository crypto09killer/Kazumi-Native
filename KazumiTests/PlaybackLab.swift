#if DEBUG && (targetEnvironment(simulator) || os(macOS))
import AVFoundation
import Foundation
import KazumiCore
import Synchronization
@testable import Kazumi

struct PlaybackProbeFailure: LocalizedError {
    let label: String
    var errorDescription: String? { label }
    init(_ label: String) { self.label = label }
}

/// The manual clock can model a system callback that was already enqueued
/// when its owner was cancelled. All other sleepers are removed on cancellation.
final class PlaybackTestClock: Sendable {
    private struct Waiter {
        let time: PlaybackClock.Instant
        let continuation: CheckedContinuation<Void, Never>
    }
    private struct State {
        var time = ContinuousClock.now
        var waiters: [UUID: Waiter] = [:]
    }
    private let state = Mutex(State())
    private let deliverCancelled: Bool

    init(deliverCancelled: Bool = false) { self.deliverCancelled = deliverCancelled }
    var now: PlaybackClock.Instant { state.withLock { $0.time } }
    var clock: PlaybackClock { PlaybackClock(now: { self.now }, sleep: suspend) }
    var pending: Int { state.withLock { $0.waiters.count } }

    func waiting(until time: PlaybackClock.Instant) -> Bool {
        state.withLock { $0.waiters.values.contains { $0.time == time } }
    }

    func advance(_ interval: Duration) {
        let ready = state.withLock { state in
            state.time += interval
            let due = state.waiters.filter { $0.value.time <= state.time }
            for key in due.keys { state.waiters[key] = nil }
            return Array(due.values)
        }
        for waiter in ready { waiter.continuation.resume() }
    }

    private func suspend(until instant: PlaybackClock.Instant) async {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let waiting = state.withLock { state in
                    guard state.time < instant, !Task.isCancelled || deliverCancelled else { return false }
                    state.waiters[id] = Waiter(time: instant, continuation: continuation)
                    return true
                }
                if !waiting { continuation.resume() }
            }
        } onCancel: {
            guard !self.deliverCancelled else { return }
            let waiter = self.state.withLock { $0.waiters.removeValue(forKey: id) }
            waiter?.continuation.resume()
        }
    }
}

@MainActor final class PlaybackLab {
    let root: URL
    let app: AppModel
    let sample: URL
    let show = Show(id: 42, title: PlaybackFixture.title, episodeCount: 2)

    init(sample: URL) throws {
        guard sample.isFileURL, LocalFiles.hostsUnitTests else {
            throw PlaybackProbeFailure("测试需要隔离的资料库和本地样片")
        }
        self.sample = sample
        root = LocalFiles.root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        guard let defaults = UserDefaults(suiteName: root.lastPathComponent) else {
            throw PlaybackProbeFailure("无法创建隔离偏好")
        }
        let rules = RuleStore(file: root.appending(path: "rules.json"), defaults: defaults)
        try rules.install([PlaybackFixture.makeRule()])
        rules.automaticMatching = true
        #if os(macOS)
        rules.macCompareSources = false
        rules.macAutoRecovery = true
        #else
        rules.standbyPolicy = .off
        #endif
        let offline = Discovery(cache: nil, observePath: false) { _ in throw URLError(.notConnectedToInternet) }
        app = AppModel(
            store: root.appending(path: "library.json"), rules: rules,
            transport: PlaybackFixture(), discovery: offline)
    }

    func clean() async throws {
        app.playback = nil
        // Save the same value with a newer revision before removing this temporary library.
        try await app.replaceLibrary(app.library)
        UserDefaults.standard.removePersistentDomain(forName: root.lastPathComponent)
        try FileManager.default.removeItem(at: root)
    }

    func playlist(source: String = "本地样片", index: Int = 0) -> Playlist {
        let tracks = (1...2).map {
            PlayTrack(number: $0, name: "第 \($0) 集", url: sample, rule: nil, provider: source)
        }
        return Playlist(request: PlayRequest(show, number: index + 1), tracks: tracks, initial: index)
    }

    func lookup() -> PlaybackLookup {
        PlaybackLookup(
            request: PlayRequest(show, number: 2), binding: nil, store: app.ruleStore,
            transport: PlaybackFixture(), lastSuccessful: nil)
    }

    func automaticQueue() async throws -> Playlist {
        guard let result = try await lookup().next(), result.roads.count == 2,
            result.tracks[result.initial].number == 2
        else { throw PlaybackProbeFailure("构建同集候选失败") }
        return result
    }

    func start(_ queue: Playlist) -> PlaybackSession {
        app.start(queue)
        let session = PlaybackSession(queue: queue)
        session.engine.player.isMuted = true
        session.start(app)
        return session
    }

    static func check(_ outcome: Bool, _ label: String) throws {
        if !outcome { throw PlaybackProbeFailure(label) }
    }

    static func wait(
        _ label: String, timeout: Duration = .seconds(8), _ ready: () -> Bool
    ) async throws {
        let end = ContinuousClock.now + timeout
        while !ready() {
            if ContinuousClock.now >= end { throw PlaybackProbeFailure(label) }
            try await Task.sleep(for: .milliseconds(15))
        }
    }
}

@MainActor final class PlaybackRetirement {
    struct Trace {
        weak var object: AnyObject?
        let kind: String
        let generation: Int
    }
    private var references: [Trace] = []
    private var registered = 0

    func watch(_ value: AnyObject, _ kind: String, _ generation: Int) {
        references.append(Trace(object: value, kind: kind, generation: generation))
        registered += 1
    }

    func captureItem(_ engine: AppleEngine, generation: Int) throws {
        guard let item = engine.player.currentItem else { throw PlaybackProbeFailure("当前播放项缺失") }
        let tokens = engine.observationTokensForTesting
        for kind in ["kvo", "notification", "periodic"] {
            try PlaybackLab.check(tokens.contains { $0.0 == kind }, "未采集观察者 \(kind)")
        }
        for (kind, token) in tokens { watch(token, kind, generation) }
        watch(item, "item", generation)
    }

    func captureExit(_ session: PlaybackSession, generation: Int) throws {
        try captureItem(session.engine, generation: generation)
        watch(session, "session", generation)
        watch(session.engine, "engine", generation)
        watch(session.engine.player, "player", generation)
        watch(session.engine.surface, "layer", generation)
    }

    func drain() async throws {
        // Remove dead slots each turn. A retired AV object can drain one or
        // more run loop turns after observer removal.
        let end = ContinuousClock.now + .seconds(6)
        while true {
            references.removeAll { $0.object == nil }
            if references.isEmpty { break }
            if ContinuousClock.now >= end {
                let samples = references.prefix(12).map { "\($0.generation)-\($0.kind)" }
                throw PlaybackProbeFailure("未释放 \(references.count) 个对象 \(samples.joined(separator: ","))")
            }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    var total: Int { registered }
}
#endif
