#if DEBUG && (targetEnvironment(simulator) || os(macOS))
import AVFoundation
import Foundation
import KazumiCore
@testable import Kazumi

extension PlaybackLab {
    func controlledDeadlines() async throws {
        let seed = try await automaticQueue()
        let target = MediaPreview.Target(position: 6, previousDuration: 40, intro: 0, heightLimit: 0, speed: 1)
        guard var binding = seed.binding, let rule = seed.tracks[seed.initial].rule else {
            throw PlaybackProbeFailure("缺少备用线路")
        }
        binding.road = 1
        binding.roadName = nil
        let spare = try Playlist.provider(seed.request, rule: rule, match: binding, roads: seed.roads)
        let retired = PlaybackRetirement()
        try await compareWarm(seed, spare, target, early: true, retired: retired)
        try await retired.drain()
        try await compareWarm(seed, spare, target, early: false, retired: retired)
        try await retired.drain()
        try await checkCutoff(seed, target: target, warming: true)
        try await checkCutoff(seed, target: target, warming: false)
    }

    private func compareWarm(
        _ seed: Playlist, _ spare: Playlist, _ target: MediaPreview.Target, early: Bool,
        retired: PlaybackRetirement
    ) async throws {
        let timeline = PlaybackTestClock()
        let clock = timeline.clock
        let start = clock.now
        let warmAt = start + .milliseconds(early ? 699 : 701)
        let candidate = try await MediaPreview.prepare(url: sample, userAgent: nil, target: target, began: .now)
        retired.watch(candidate.player, "standbyPlayer", early ? 699 : 701)
        retired.watch(candidate.layer, "standbyLayer", early ? 699 : 701)
        let warm = PlaybackStandby.Work {
            do { try await clock.sleep(until: warmAt) } catch { return nil }
            return .init(queue: spare, preview: candidate)
        }
        var starts: [Duration] = []
        let race = SourceSelection(
            search: lookup(),
            resolve: { _ in
                starts.append(clock.now - start)
                throw URLError(.timedOut)
            }, target: target, excluding: [], blocked: [], clock: clock)
        let job = Task { await race.recover(seed: seed, warm: warm, busy: true, avoiding: [], retry: nil) }
        defer {
            warm.cancel()
            job.cancel()
            timeline.advance(.seconds(20))
        }
        try await Self.wait("预热或备用截止点未注册") {
            timeline.waiting(until: warmAt) && timeline.waiting(until: start + .milliseconds(700))
        }
        timeline.advance(.milliseconds(699))
        try Self.check(starts.isEmpty, "备用查找过早")
        if !early {
            timeline.advance(.milliseconds(1))
            try await Self.wait("备用查找未在 700 毫秒触发") { !starts.isEmpty }
            timeline.advance(.milliseconds(1))
        }
        let result = await job.value
        try Self.check(
            starts == (early ? [] : [.milliseconds(700)]) && result?.preview.player === candidate.player
                && candidate.player.rate == 0 && candidate.player.isMuted && timeline.pending == 0,
            "静音预热未按时交接或取消")
        print("KAZUMI_RACE warmMs=\(early ? 699 : 701) alternate=\(starts.count) aligned=1")
    }

    private func checkCutoff(_ seed: Playlist, target: MediaPreview.Target, warming: Bool) async throws {
        let timeline = PlaybackTestClock()
        let clock = timeline.clock
        let start = clock.now
        let limit = warming ? 8 : 12
        var started = 0
        var cancelled = 0
        let race = SourceSelection(
            search: lookup(),
            resolve: { [sample] _ in
                started += 1
                do { try await clock.sleep(until: start + .seconds(15)) } catch {
                    cancelled += 1
                    throw error
                }
                return sample
            }, target: target, excluding: [], blocked: [], clock: clock)
        let job = Task { try await race.best(seed: seed, prefetch: warming) }
        defer {
            job.cancel()
            timeline.advance(.seconds(20))
        }
        try await Self.wait("未注册解析截止点") {
            timeline.waiting(until: start + .seconds(15)) && timeline.waiting(until: start + .seconds(limit))
        }
        timeline.advance(.seconds(limit) - .milliseconds(1))
        try Self.check(started == 1 && cancelled == 0, "解析被提前取消或重复启动")
        timeline.advance(.milliseconds(1))
        let candidate = try await job.value
        try Self.check(
            candidate == nil && started == 1 && cancelled == 1 && timeline.pending == 0,
            "解析超过预热或恢复预算后仍有效")
        print("KAZUMI_RACE deadlineSeconds=\(limit) cancelled=\(cancelled)")
    }
}
#endif
