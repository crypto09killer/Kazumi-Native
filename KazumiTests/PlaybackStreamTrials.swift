#if DEBUG && (targetEnvironment(simulator) || os(macOS))
import AVFoundation
import Foundation
import QuartzCore
import KazumiCore
@testable import Kazumi

/// Exactly two outcomes are expected. A rejected backup can preserve the
/// original player, but is never counted as a recovery.
@MainActor private final class StreamTrial {
    let unavailable: Bool
    let number: Int
    var stage = "prepare"
    var frozen = -1.0
    var frame = -1.0
    var before = -1.0
    var position = -1.0
    var saved = -1.0
    var elapsed = -1
    var resolves = 0
    var alternate = 0
    var episode = 0
    var changes = 0
    var maxUnmuted = 0
    var armed = false
    var eligible = true

    init(unavailable: Bool, number: Int) {
        self.unavailable = unavailable
        self.number = number
    }

    var drift: Double { abs(position - frozen) }
    var result: String {
        let group = unavailable ? "backup" : "primary"
        let outcome = eligible ? (unavailable ? "rejected" : "recovered") : "failed"
        return "KAZUMI_TRIAL group=\(group) i=\(number) outcome=\(outcome) stage=\(stage) "
            + "elapsedMs=\(elapsed) before=\(before) frozen=\(frozen) frame=\(frame) pos=\(position) "
            + "drift=\(drift) saved=\(saved) episode=\(episode) resolves=\(resolves) "
            + "backupAttempts=\(alternate) changes=\(changes) unmuted=\(maxUnmuted)"
    }
}

extension PlaybackLab {
    static func streamTrials(sample: URL, port: UInt16, count: Int) async throws {
        guard (1...10).contains(count), port > 1023 else { throw PlaybackProbeFailure("回环参数无效") }
        var failed = 0
        var footprint = PlaybackFootprint()
        for unavailable in [false, true] {
            var elapsed: [Int] = []
            var drift: [Double] = []
            for number in 1...count {
                let trial = StreamTrial(unavailable: unavailable, number: number)
                let retirement = PlaybackRetirement()
                do {
                    try await runIsolated(
                        trial: trial, sample: sample, port: port,
                        retired: retirement, footprint: &footprint)
                    trial.stage = "release"
                    try await retirement.drain()
                    trial.stage = unavailable ? "manifest" : "frame"
                    elapsed.append(trial.elapsed)
                    drift.append(trial.drift)
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    trial.eligible = false
                    failed += 1
                    if let failure = error as? PlaybackProbeFailure {
                        print("KAZUMI_ASSERT", failure.label)
                    }
                }
                footprint.sample()
                print(trial.result)
            }
            elapsed.sort()
            let n = elapsed.count
            let median = n == 0 ? -1 : (elapsed[(n - 1) / 2] + elapsed[n / 2]) / 2
            let label = unavailable ? "backup" : "primary"
            print(
                "KAZUMI_GROUP group=\(label) recovered=\(unavailable ? 0 : n) rejected=\(unavailable ? n : 0) "
                    + "total=\(count) medianMs=\(median) maxMs=\(elapsed.last ?? -1) maxDrift=\(drift.max() ?? -1)")
        }
        footprint.sample()
        print("KAZUMI_MEMORY", footprint.summary)
        try check(failed == 0, "回环验证有 \(failed) 轮未达到预期")
    }

    private static func runIsolated(
        trial: StreamTrial, sample: URL, port: UInt16, retired: PlaybackRetirement,
        footprint: inout PlaybackFootprint
    ) async throws {
        let lab = try PlaybackLab(sample: sample)
        do {
            try await lab.stream(trial, port: port, retired: retired, footprint: &footprint)
        } catch {
            try? await lab.clean()
            throw error
        }
        try await lab.clean()
    }

    private func stream(
        _ trial: StreamTrial, port: UInt16, retired: PlaybackRetirement, footprint: inout PlaybackFootprint
    ) async throws {
        let segment = UUID().uuidString
        guard let base = URL(string: "http://127.0.0.1:\(port)/\(segment)/") else {
            throw PlaybackProbeFailure("回环地址无效")
        }
        let queue = try await automaticQueue()
        app.resolveTrack = { track in
            trial.resolves += 1
            guard track.number == 2 else {
                trial.eligible = false
                throw PlaybackProbeFailure("解析串集")
            }
            if track.url.path == "/a/2.mp4" {
                return base.appending(path: "primary/Dusk.m3u8")
            }
            guard track.url.path == "/b/2.m3u8", trial.armed else { throw MediaError.status(503) }
            trial.alternate += 1
            return base.appending(path: trial.unavailable ? "broken/Dusk.m3u8" : "good/Dusk.m3u8")
        }
        let session = start(queue)
        defer { session.stop() }
        let engine = session.engine
        #if os(macOS)
        let host = MacVideoLayerHost()
        let container = CALayer()
        container.bounds = CGRect(x: 0, y: 0, width: 960, height: 540)
        host.display(engine.surface, player: engine.player, in: container, fill: false)
        defer { host.detach() }
        #endif
        trial.stage = "start"
        do {
            try await Self.wait("主源未起播", timeout: .seconds(15)) { engine.playing || session.issue != nil }
            try Self.check(engine.playing, "主源无法起播")
        } catch {
            let code = (engine.player.currentItem?.error as NSError?)?.code ?? 0
            print(
                "KAZUMI_ASSERT ready=\(engine.ready) road=\(session.currentRoad ?? -1) "
                    + "status=\(engine.player.timeControlStatus.rawValue) code=\(code) duration=\(engine.duration)")
            throw error
        }
        let original = engine.player
        let originalLayer = engine.surface
        try Self.check(session.currentRoad == 0 && session.track.number == 2, "首选源或集号错误")
        try retired.captureItem(engine, generation: trial.number)
        retired.watch(original, "primaryPlayer", trial.number)
        retired.watch(originalLayer, "primaryLayer", trial.number)
        trial.stage = "initialFrame"
        trial.before = try await Self.decodedTime(engine, after: 0.5)
        if footprint.samples.isEmpty { footprint.sample() }
        trial.armed = true
        trial.stage = "segment"
        try await Self.wait("未出现受控分片中断", timeout: .seconds(17)) {
            original.currentTime().seconds > 6 && original.timeControlStatus == .waitingToPlayAtSpecifiedRate
        }
        let began = ContinuousClock.now
        trial.frozen = original.currentTime().seconds
        trial.stage = "recovery"
        try await Self.wait("未试播备用源", timeout: .seconds(12)) { trial.alternate > 0 }
        // Inspect both player objects, not only the session's current track.
        try await Self.wait("备用源试播超时", timeout: .seconds(15)) {
            let active = engine.player === original ? [original] : [original, engine.player]
            let unmuted = active.filter { !$0.isMuted && $0.volume > 0 && $0.rate > 0 }.count
            trial.maxUnmuted = max(trial.maxUnmuted, unmuted)
            return !session.recoveringSource
        }
        trial.changes = engine.player === original ? 0 : 1
        trial.episode = session.track.number
        try Self.check(trial.episode == 2 && trial.eligible && trial.maxUnmuted == 0, "串集或静音失效")
        if trial.unavailable {
            trial.stage = "manifest"
            trial.position = original.currentTime().seconds
            try Self.check(
                trial.changes == 0 && engine.surface === originalLayer && session.currentRoad == 0
                    && trial.alternate == 1 && trial.drift < 0.75,
                "失效备用源接管、重试过多或丢失进度")
            session.play(false)
        } else {
            trial.stage = "handoff"
            try Self.check(
                trial.changes == 1 && engine.surface !== originalLayer && session.currentRoad == 1
                    && original.currentItem == nil && original.rate == 0 && trial.alternate == 1,
                "未完成同集单次接管")
            try await Self.wait("换线后缺少播放进展") { engine.playing && engine.surface.isReadyForDisplay }
            trial.position = engine.player.currentTime().seconds
            trial.stage = "frame"
            trial.frame = try await Self.decodedTime(engine, after: trial.frozen)
            try Self.check(trial.drift <= 0.8 && abs(trial.frame - trial.frozen) <= 0.8, "接管画面或进度偏差过大")
            try retired.captureItem(engine, generation: trial.number)
        }
        trial.elapsed = Int((ContinuousClock.now - began) / .milliseconds(1))
        trial.saved = app.library.entries[show.id]?.progress[2]?.elapsed ?? -1
        try Self.check(abs(trial.saved - trial.frozen) < 0.8, "保存的断点与冻结位置不符")
        try Self.check(trial.elapsed <= 25_000, "超出单轮试播时间")
        if !trial.unavailable {
            try await Self.wait("接管后时钟没有推进") { engine.position > trial.frozen + 0.6 }
            session.play(false)
        }
        try Self.check(!engine.intendsPlayback && engine.player.rate == 0, "手动暂停未优先")
        retired.watch(session, "session", trial.number)
        retired.watch(engine.player, "player", trial.number)
        retired.watch(engine.surface, "layer", trial.number)
    }

    private static func decodedTime(_ engine: AppleEngine, after seconds: Double) async throws -> Double {
        guard let item = engine.player.currentItem else { throw PlaybackProbeFailure("缺少待解码项目") }
        let format = CVPixelFormatType(rawValue: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: .init(pixelFormatTypes: [format]))
        output.suppressesPlayerRendering = false
        item.add(output)
        defer { item.remove(output) }
        let limit = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(15))
            let point = item.currentTime()
            guard point.isNumeric, point.seconds > seconds, output.hasNewPixelBuffer(forItemTime: point) else {
                continue
            }
            let frame = output.pixelBufferAndDisplayTime(forItemTime: point)
            guard let pixel = frame.pixelBuffer, frame.itemTimeForDisplay.isNumeric,
                abs(frame.itemTimeForDisplay.seconds - point.seconds) < 0.5
            else { continue }
            let valid = pixel.withUnsafeBuffer { buffer in
                CVPixelBufferGetWidth(buffer) == 1280 && CVPixelBufferGetHeight(buffer) == 720
            }
            if valid { return frame.itemTimeForDisplay.seconds }
        }
        throw PlaybackProbeFailure("未解码出与当前进度对应的画面")
    }
}
#endif
