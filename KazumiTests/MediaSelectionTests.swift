#if DEBUG && targetEnvironment(simulator)
import AVFoundation
import KazumiCore
import XCTest
@testable import Kazumi

@MainActor
final class MediaSelectionTests: XCTestCase {
    private func fixture(_ path: String) throws -> URL {
        try XCTUnwrap(URL(string: "http://127.0.0.1:18374/" + path))
    }

    private func requireFixture() async throws {
        let url = try fixture("ready")
        let data = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 2)).0
        try XCTSkipUnless(data == Data("kazumi-local-v1".utf8), "需要本机 OfflineFixture 服务")
    }

    func testFirstFrameAndMeasuredRateAtResumePoint() async throws {
        try await requireFixture()
        let target = MediaPreview.Target(position: 14, previousDuration: 40, intro: 0, heightLimit: 720, speed: 1)
        let view = VideoSurface.LayerView(frame: CGRect(x: 0, y: 0, width: 352, height: 198))
        for path in ["Dusk.mp4", "Master.m3u8"] {
            let url = try fixture(path)
            let preview = try await MediaPreview.prepare(url: url, userAgent: nil, target: target, began: .now)
            XCTAssertTrue(preview.player.isMuted)
            XCTAssertEqual(preview.player.rate, 0)
            XCTAssertEqual(preview.player.currentTime().seconds, 14, accuracy: 0.5)
            XCTAssertGreaterThan(preview.performance.startup, 0)
            XCTAssertGreaterThan(preview.performance.throughput ?? 0, 0)
            XCTAssertGreaterThan(preview.performance.mediaRate ?? 0, 0)
            XCTAssertTrue(preview.canTakeOver(target))
            // A decoded, buffered frame is still unsafe when the stream
            // cannot sustain playback or belongs to a different cut.
            let limited = MediaPreview(
                player: preview.player, layer: preview.layer, url: url, point: preview.point,
                performance: SourcePerformance(startup: 0.1, throughput: 1_800_000, mediaRate: 2_000_000))
            XCTAssertFalse(limited.canTakeOver(target))
            let otherCut = MediaPreview.Target(
                position: 14, previousDuration: 80, intro: 0, heightLimit: 720, speed: 1)
            XCTAssertFalse(preview.canTakeOver(otherCut))
            let engine = AppleEngine()
            defer { engine.stop() }
            XCTAssertTrue(preview.layer.isReadyForDisplay)
            XCTAssertTrue(engine.adopt(preview, referer: nil))
            XCTAssertTrue(engine.surface === preview.layer)
            XCTAssertTrue(engine.surface.player === preview.player)
            XCTAssertTrue(engine.player === preview.player)
            let old = view.video
            view.install(engine.surface)
            view.layoutIfNeeded()
            XCTAssertNil(old?.superlayer)
            XCTAssertTrue(view.video === preview.layer)
            XCTAssertEqual(view.video?.frame, view.bounds)
            XCTAssertTrue(view.video?.isReadyForDisplay == true)
            XCTAssertFalse(engine.player.isMuted)
            let deadline = ContinuousClock.now + .seconds(4)
            while engine.position < 14.2 && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertTrue(engine.playing)
            XCTAssertGreaterThan(engine.position, 14)
        }
    }

    private struct FixtureRules: RuleTransport {
        let twoRoads: Bool
        func load(_ request: URLRequest, for rule: SourceRule) async throws -> Data {
            let url = try XCTUnwrap(request.url)
            guard url.host() == PlaybackFixture.host else { throw MediaError.badAddress }
            switch url.path {
            case "/search":
                return Data(RuleExample.results.utf8)
            case "/show/42":
                let roads =
                    twoRoads
                    ? RuleExample.episodes
                    : "<html><ul><li><a href='/a/1.mp4'>EP01</a></li><li><a href='/a/2.mp4'>EP02</a></li></ul></html>"
                return Data(roads.utf8)
            default: throw MediaError.badAddress
            }
        }
    }

    private let show = Show(id: 15364, title: PlaybackFixture.title, episodeCount: 2)
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    private func makeApp(_ names: [String], roads: Bool = false) throws -> AppModel {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.lastPathComponent))
        let store = RuleStore(file: folder.appending(path: "rules.json"), defaults: defaults)
        try store.install(names.map(PlaybackFixture.makeRule))
        return AppModel(
            store: folder.appending(path: "library.json"), rules: store, transport: FixtureRules(twoRoads: roads))
    }

    private func clean() {
        UserDefaults.standard.removePersistentDomain(forName: folder.lastPathComponent)
        try? FileManager.default.removeItem(at: folder)
    }

    private func wait(_ label: String, seconds: Int = 10, until condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        while !condition() {
            guard ContinuousClock.now < end else { throw MediaError.message("超时：" + label) }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func begin(_ app: AppModel, episode: Int = 2) async throws -> PlaybackSession {
        app.play(show, episode: episode)
        try await wait("分集匹配") { !app.resolving }
        let queue = try XCTUnwrap(app.playback)
        XCTAssertEqual(queue.binding?.ruleID, app.ruleStore.enabled.first?.id)
        let session = PlaybackSession(queue: queue)
        session.start(app)
        return session
    }

    func testBandwidthCanOutweighSmallFirstFrameAdvantage() async throws {
        try await requireFixture()
        let paced = try fixture("Paced.mp4"), fast = try fixture("Dusk.mp4")
        let target = MediaPreview.Target(position: 0, previousDuration: 0, intro: 0, heightLimit: 0, speed: 1)
        let first = try await MediaPreview.prepare(url: paced, userAgent: nil, target: target, began: .now)
        first.player.replaceCurrentItem(with: nil)
        let measured = try XCTUnwrap(first.performance.throughput)
        print("限速试播", first.performance)
        XCTAssertGreaterThan(measured, 0.5e6)
        XCTAssertLessThan(measured, 4e6)

        let app = try makeApp(["先出画", "高带宽"])
        defer { clean() }
        app.resolveTrack = { track in
            if track.rule?.id == "先出画" { return paced }
            try await Task.sleep(for: .milliseconds(400))
            return fast
        }
        let session = try await begin(app)
        defer { session.stop() }
        try await wait("比较不同下载带宽") { session.engine.playing }
        let winner = try XCTUnwrap(session.sourcePerformance)
        print("带宽优先", winner)
        XCTAssertEqual(session.track.rule?.id, "高带宽")
        XCTAssertGreaterThan(winner.throughput ?? 0, measured)
        XCTAssertGreaterThan(winner.startup, 0.4)
    }

    func testSlowerMatchWithFasterVideoWinsAtSavedPosition() async throws {
        try await requireFixture()
        let app = try makeApp(["先匹配", "快视频"])
        defer { clean() }
        let slow = try fixture("Slow.mp4"), fast = try fixture("Dusk.mp4")
        app.resolveTrack = { $0.rule?.id == "先匹配" ? slow : fast }
        app.library.edit(show) { $0.record(.init(episode: 2, elapsed: 14, duration: 40)) }
        let session = try await begin(app)
        defer { session.stop() }
        try await wait("首帧") { session.engine.playing && session.engine.position > 14 }
        XCTAssertEqual(session.track.rule?.id, "快视频")
        XCTAssertEqual(session.resolvedURL, fast)
        XCTAssertEqual(session.track.number, 2)
        XCTAssertLessThan(session.engine.position, 16)
        XCTAssertGreaterThan(session.sourcePerformance?.throughput ?? 0, 0)
        XCTAssertEqual(app.ruleStore.lastSuccessfulID, "快视频")
        XCTAssertEqual(app.library.entries[show.id]?.binding?.ruleID, "快视频")
    }

    func testAutomaticRoadSelectionAndManualOverride() async throws {
        try await requireFixture()
        let app = try makeApp(["两路"], roads: true)
        defer { clean() }
        let slow = try fixture("Slow.mp4"), fast = try fixture("Dusk.mp4")
        app.resolveTrack = { $0.url.path.hasPrefix("/a") ? slow : fast }
        let session = try await begin(app)
        defer { session.stop() }
        try await wait("选择更快的线路") { session.engine.playing }
        XCTAssertEqual(session.currentRoad, 1)
        XCTAssertEqual(session.track.number, 2)
        session.play(false)
        session.seek(to: 12)
        app.resolveTrack = { _ in fast }
        session.switchRoad(0)
        try await wait("切回手选线路") { session.engine.ready }
        XCTAssertEqual(session.currentRoad, 0)
        XCTAssertEqual(session.engine.position, 12, accuracy: 0.3)
        XCTAssertNil(session.sourcePerformance)
        XCTAssertFalse(session.engine.intendsPlayback)
    }

    func testThreeStuckMediaResolversLeaveTimeForFourthSource() async throws {
        let app = try makeApp(["甲", "乙", "丙", "可用"])
        defer { clean() }
        let local = try XCTUnwrap(Bundle.main.url(forResource: "Dusk", withExtension: "mp4"))
        var active = 0
        var peak = 0
        var cancelled = 0
        app.resolveTrack = { track in
            active += 1
            peak = max(active, peak)
            defer { active -= 1 }
            if track.rule?.id != "可用" {
                do { try await Task.sleep(for: .seconds(20)) } catch {
                    cancelled += 1
                    throw error
                }
            }
            return local
        }
        let start = ContinuousClock.now
        let session = try await begin(app)
        defer { session.stop() }
        try await wait("第四路可用") { session.engine.playing }
        XCTAssertEqual(session.track.rule?.id, "可用")
        XCTAssertEqual(session.track.number, 2)
        XCTAssertEqual(peak, 3)
        XCTAssertEqual(cancelled, 3)
        XCTAssertEqual(active, 0)
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(8))
    }

    func testRotationKeepsAnAlmostReadyCandidateAndTriesTheFourth() async throws {
        let app = try makeApp(["即将就绪", "超时甲", "超时乙", "无效"])
        defer { clean() }
        let local = try XCTUnwrap(Bundle.main.url(forResource: "Dusk", withExtension: "mp4"))
        var started: [String] = []
        var active = 0
        var peak = 0
        app.resolveTrack = { track in
            let name = try XCTUnwrap(track.rule?.id)
            started.append(name)
            active += 1
            peak = max(peak, active)
            defer { active -= 1 }
            switch name {
            case "即将就绪":
                try await Task.sleep(for: .milliseconds(4290))
                return local
            case "无效": throw MediaError.status(503)
            default:
                try await Task.sleep(for: .seconds(20))
                throw URLError(.timedOut)
            }
        }
        let session = try await begin(app)
        defer { session.stop() }
        try await wait("保留四秒后才出画的候选") { session.engine.playing }
        XCTAssertEqual(peak, 3)
        XCTAssertEqual(active, 0)
        XCTAssertTrue(started.contains("无效"))
        XCTAssertEqual(started.filter { $0 == "即将就绪" }.count, 1)
        XCTAssertEqual(session.track.rule?.id, "即将就绪")
        XCTAssertGreaterThan(try XCTUnwrap(session.sourcePerformance).startup, 4)
    }

    func testColdBackupHasTimeForASeekWithoutExtendingNormalStartup() async throws {
        try await requireFixture()
        let app = try makeApp(["当前", "冷启动"])
        defer { clean() }
        app.play(show, episode: 2)
        try await wait("分集匹配") { !app.resolving }
        let seed = try XCTUnwrap(app.playback)
        let search = try XCTUnwrap(seed.lookup)
        let target = MediaPreview.Target(position: 12, previousDuration: 40, intro: 0, heightLimit: 720, speed: 1)
        let opening = MediaPreview.Target(position: 12, previousDuration: 0, intro: 0, heightLimit: 720, speed: 1)
        XCTAssertEqual(opening.budget, .seconds(8))
        let backup = try fixture("Dusk.mp4")
        let race = SourceSelection(
            search: search,
            resolve: { track in
                XCTAssertEqual(track.number, 2)
                try await Task.sleep(for: opening.budget + .milliseconds(120))
                return backup
            },
            target: target, excluding: [], blocked: [])
        let result = try await race.best(seed: seed)
        let winner = try XCTUnwrap(result)
        XCTAssertEqual(winner.queue.binding?.ruleID, "冷启动")
        XCTAssertTrue(winner.preview.canTakeOver(target))
        XCTAssertEqual(winner.preview.player.currentTime().seconds, 12, accuracy: 0.3)
        XCTAssertGreaterThan(winner.preview.performance.startup, 8)
    }

    func testClosingDuringPreviewDiscardsLateResults() async throws {
        let app = try makeApp(["首选", "候选"])
        defer { clean() }
        let local = try XCTUnwrap(Bundle.main.url(forResource: "Dusk", withExtension: "mp4"))
        var started = 0
        var cancelled = 0
        app.resolveTrack = { _ in
            started += 1
            do { try await Task.sleep(for: .seconds(10)) } catch { cancelled += 1 }
            return local
        }
        let session = try await begin(app)
        try await wait("两路试播") { started == 2 }
        session.stop()
        try await wait("取消所有试播") { cancelled == 2 }
        XCTAssertNil(app.ruleStore.lastSuccessfulID)
        XCTAssertNil(app.library.entries[show.id])
        XCTAssertNil(session.engine.player.currentItem)
    }

    func testDisabledMatchingNeverProbesStoredBinding() async throws {
        let app = try makeApp(["保留", "不查询"], roads: true)
        defer { clean() }
        var binding = RuleBinding(ruleID: "保留", source: "/show/42", title: show.title, road: 0)
        binding.requiresExplicitNumbers = true
        app.library.edit(show) { $0.binding = binding }
        app.ruleStore.automaticMatching = false
        let local = try XCTUnwrap(Bundle.main.url(forResource: "Dusk", withExtension: "mp4"))
        var calls: [String] = []
        app.resolveTrack = { track in
            calls.append(track.provider)
            return local
        }
        let session = try await begin(app)
        defer { session.stop() }
        try await wait("恢复已有绑定") { session.engine.ready }
        XCTAssertEqual(calls, ["保留 · 线路 1"])
        XCTAssertNil(session.sourcePerformance)
    }

    func testPauseAndSeekRejectLateRecovery() async throws {
        try await requireFixture()
        let app = try makeApp(["卡顿", "迟到"])
        defer { clean() }
        let interrupted = try fixture("Wait.m3u8"), fast = try fixture("Dusk.mp4")
        var attempts = 0
        var cancelled = false
        app.resolveTrack = { track in
            if track.rule?.id == "卡顿" { return interrupted }
            attempts += 1
            if attempts == 1 { throw MediaError.status(503) }
            do { try await Task.sleep(for: .seconds(10)) } catch { cancelled = true }
            return fast
        }
        let session = try await begin(app)
        defer { session.stop() }
        try await wait("原线路就绪") { session.engine.ready }
        let original = session.engine.player
        XCTAssertTrue(session.engine.surface.player === original)
        try await wait("卡顿后请求替代线路", seconds: 22) { attempts == 2 }
        XCTAssertTrue(session.recoveringSource)
        session.play(false)
        session.seek(to: 2)
        try await wait("取消迟到的替代线路") { cancelled && !session.engine.isSeeking }
        XCTAssertTrue(session.engine.player === original)
        XCTAssertFalse(session.recoveringSource)
        XCTAssertFalse(session.engine.intendsPlayback)
        XCTAssertEqual(session.engine.position, 2, accuracy: 0.3)
        XCTAssertEqual(session.track.rule?.id, "卡顿")
        XCTAssertEqual(app.ruleStore.lastSuccessfulID, "卡顿")
        XCTAssertEqual(app.library.entries[show.id]?.progress[2]?.elapsed ?? 0, 2, accuracy: 0.3)
    }

    func testOriginalSourceCatchingUpCancelsPendingRecovery() async throws {
        try await requireFixture()
        let app = try makeApp(["原线路", "慢备用"])
        defer { clean() }
        let interrupted = try fixture("Resume.m3u8"), fast = try fixture("Dusk.mp4")
        var attempts = 0
        var cancelled = false
        app.resolveTrack = { track in
            if track.rule?.id == "原线路" { return interrupted }
            attempts += 1
            if attempts == 1 { throw MediaError.status(503) }
            do { try await Task.sleep(for: .seconds(6)) } catch { cancelled = true }
            return fast
        }
        let session = try await begin(app)
        defer { session.stop() }
        try await wait("原线路就绪") { session.engine.ready }
        let original = session.engine.player
        XCTAssertTrue(session.engine.surface.player === original)
        // Simulate the system delegate's active state. Keep the external
        // picture-in-picture layer attached until the viewer returns.
        session.picture.active = true
        try await wait("画中画期间断流", seconds: 15) {
            session.engine.position > 6 && original.timeControlStatus == .waitingToPlayAtSpecifiedRate
        }
        try await Task.sleep(for: .seconds(5))
        XCTAssertEqual(attempts, 1)
        XCTAssertFalse(session.recoveringSource)
        session.picture.active = false
        try await wait("退出画中画后试播备用源") { session.recoveringSource && attempts == 2 }
        let before = original.currentTime().seconds
        let response = try await URLSession.shared.data(from: fixture("release"))
        XCTAssertEqual(response.0, Data("resume".utf8))
        try await wait("原视频恢复", seconds: 8) {
            session.engine.playing && session.engine.position > before + 0.5 && cancelled
        }
        XCTAssertTrue(session.engine.player === original)
        XCTAssertFalse(session.recoveringSource)
        XCTAssertEqual(session.track.rule?.id, "原线路")
        XCTAssertEqual(app.ruleStore.lastSuccessfulID, "原线路")
    }

    func testRealStallSwitchesOnlyAfterBackupDecodesSameEpisode() async throws {
        try await requireFixture()
        let app = try makeApp(["分片中断", "备用"])
        defer { clean() }
        let interrupted = try fixture("Wait.m3u8"), fast = try fixture("Dusk.mp4")
        @MainActor final class Backup {
            var available = false
            var requested: [Int] = []
        }
        let backup = Backup()
        app.resolveTrack = { track in
            if track.rule?.id == "分片中断" { return interrupted }
            guard backup.available else { throw MediaError.status(503) }
            backup.requested.append(track.number)
            try await Task.sleep(for: .milliseconds(240))
            return fast
        }
        let session = try await begin(app, episode: 1)
        defer { session.stop() }
        try await wait("首集就绪") { session.engine.ready }
        XCTAssertTrue(session.engine.surface.player === session.engine.player)
        XCTAssertTrue(session.engine.surface.isReadyForDisplay)
        try await wait("首集启动") { session.engine.playing }
        XCTAssertEqual(session.track.rule?.id, "分片中断")
        session.select(1)
        try await wait("第二集就绪") { session.engine.ready }
        XCTAssertTrue(session.engine.surface.player === session.engine.player)
        XCTAssertTrue(session.engine.surface.isReadyForDisplay)
        try await wait("切到第二集") { session.engine.playing && session.track.number == 2 }
        session.play(false)
        backup.available = true
        try await Task.sleep(for: .seconds(5))
        XCTAssertTrue(backup.requested.isEmpty)
        session.play(true)
        try await wait("中断前的连续画面", seconds: 14) { session.engine.position > 6 }
        try await wait("卡顿期间保留原画面", seconds: 12) { session.recoveringSource }
        let before = session.engine.position
        XCTAssertEqual(session.track.rule?.id, "分片中断")
        XCTAssertGreaterThan(before, 6)
        // The player clock can advance past the segment boundary while
        // deciding it has stalled. Compare to the actual frozen clock.
        let frozen = session.engine.player.currentTime().seconds
        XCTAssertEqual(before, frozen, accuracy: 0.3)
        XCTAssertEqual(session.engine.player.timeControlStatus, .waitingToPlayAtSpecifiedRate)
        try await wait("切至备用源并继续播放") {
            session.track.rule?.id == "备用" && session.engine.playing && session.engine.position > before + 0.25
        }
        XCTAssertTrue(session.engine.surface.player === session.engine.player)
        XCTAssertTrue(session.engine.surface.isReadyForDisplay)
        print("切源前后", frozen, session.engine.position)
        XCTAssertEqual(backup.requested, [2])
        XCTAssertEqual(session.track.number, 2)
        XCTAssertEqual(session.engine.position, frozen, accuracy: 0.9)
        XCTAssertEqual(app.ruleStore.lastSuccessfulID, "备用")
        XCTAssertEqual(app.library.entries[show.id]?.binding?.ruleID, "备用")
        XCTAssertEqual(app.library.entries[show.id]?.progress[2]?.elapsed ?? 0, before, accuracy: 1)
        XCTAssertFalse(session.engine.player.isMuted)
        XCTAssertNil(session.issue)
    }
}
#endif
