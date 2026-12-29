import Foundation
import KazumiCore
import MediaPlayer
import UIKit
import XCTest
@testable import Kazumi

private actor CoverFixture {
    private let data: Data
    private let holdFirst: Bool
    private var continuation: CheckedContinuation<Data, Never>?
    private(set) var calls = 0
    private(set) var cancellations = 0

    init(_ data: Data, holdFirst: Bool = false) {
        self.data = data
        self.holdFirst = holdFirst
    }

    func load(_ request: URLRequest) async -> Data {
        calls += 1
        if holdFirst && calls == 1 {
            return await withTaskCancellationHandler {
                await withCheckedContinuation { continuation = $0 }
            } onCancel: {
                Task { await self.recordCancellation() }
            }
        }
        return data
    }

    private func recordCancellation() { cancellations += 1 }

    func release() {
        continuation?.resume(returning: data)
        continuation = nil
    }
}

@MainActor final class RemotePlaybackTests: XCTestCase {
    private struct TimedOut: Error {}

    private func wait(_ condition: () async -> Bool) async throws {
        let limit = ContinuousClock.now.advanced(by: .seconds(15))
        while !(await condition()) {
            guard ContinuousClock.now < limit else { throw TimedOut() }
            try await Task.sleep(for: .milliseconds(40))
        }
    }

    private func poster() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 80, height: 134), format: format).pngData { drawing in
            UIColor.systemBlue.setFill()
            drawing.fill(CGRect(x: 0, y: 0, width: 80, height: 134))
        }
    }

    func testPosterReadNeverFetchesPersonalContentOrAfterCacheClear() async throws {
        let fixture = CoverFixture(poster())
        let cache = ArtworkCache { await fixture.load($0) }
        let url = try WebAddress.checked("https://catalog.example.org/poster.png")
        let show = Show(id: 80, title: "测试", thumbnail: url)
        let empty = await cache.displayedCover(for: show, mode: "direct")
        XCTAssertNil(empty)
        _ = try await cache.load(url, maxPixels: 240, mode: "direct")
        let image = await cache.displayedCover(for: show, mode: "direct")
        let cover = try XCTUnwrap(NowPlayingCover(XCTUnwrap(image)))
        XCTAssertEqual(cover.size, CGSize(width: 80, height: 80))
        let artwork = cover.artwork()
        let thumb = try XCTUnwrap(artwork.image(at: CGSize(width: 36, height: 36)))
        XCTAssertEqual(thumb.size, CGSize(width: 36, height: 36))
        let requested = await Task.detached { cover.image(at: CGSize(width: 48, height: 32)).size }.value
        XCTAssertEqual(requested, CGSize(width: 48, height: 32))
        let local = Show(id: -1, title: "本机文件", image: url)
        let privateImage = await cache.displayedCover(for: local, mode: "direct")
        let otherMode = await cache.displayedCover(for: show, mode: "automatic")
        XCTAssertNil(privateImage)
        XCTAssertNil(otherMode)
        await cache.clear()
        let cleared = await cache.displayedCover(for: show, mode: "direct")
        let calls = await fixture.calls
        XCTAssertNil(cleared)
        XCTAssertEqual(calls, 1)
    }

    func testSlowOriginCoverDoesNotHoldUpAnotherVisibleCover() async throws {
        let fixture = CoverFixture(poster(), holdFirst: true)
        let cache = ArtworkCache { await fixture.load($0) }
        let first = try WebAddress.checked("https://lain.bgm.tv/pic/cover/l/fixture-one.png")
        let second = try WebAddress.checked("https://lain.bgm.tv/pic/cover/l/fixture-two.png")
        let stalled = Task { try await cache.load(first, maxPixels: 540, mode: "automatic") }
        try await wait { await fixture.calls == 1 }
        let visible = Task { try await cache.load(second, maxPixels: 540, mode: "automatic") }
        try await wait { await fixture.calls >= 2 }
        _ = try await visible.value
        await fixture.release()
        _ = try await stalled.value
        let calls = await fixture.calls
        XCTAssertEqual(calls, 2)
    }

    func testPrefetchJoinsDisplayAndCannotPublishAnUnseenCover() async throws {
        let fixture = CoverFixture(poster(), holdFirst: true)
        let cache = ArtworkCache { await fixture.load($0) }
        let url = try WebAddress.checked("https://catalog.example.org/next.png")
        let show = Show(id: 101, title: "下一屏", image: url)
        let owner = UUID()
        await cache.prefetch([url, url], mode: "direct", owner: owner)
        try await wait { await fixture.calls == 1 }
        let before = await cache.displayedCover(for: show, mode: "direct")
        XCTAssertNil(before)
        let visible = Task.detached(priority: .high) {
            let loaded = try await cache.load(url, maxPixels: 540, mode: "direct")
            return await cache.displayedCover(for: show, mode: "direct") === loaded
        }
        #if DEBUG
        do {
            try await wait { await cache.visibleJoinCount == 1 }
        } catch {
            visible.cancel()
            await fixture.release()
            throw error
        }
        #endif
        await cache.stopPrefetch(owner: owner)
        await fixture.release()
        let displayedImmediately = try await visible.value
        XCTAssertTrue(displayedImmediately, "可见请求返回时应已缓存同一张封面")
        await cache.prefetch([url], mode: "direct", owner: owner)
        _ = try await cache.load(url, maxPixels: 540, mode: "direct")
        let requests = await fixture.calls
        XCTAssertEqual(requests, 1)
        await cache.clear()
        let cleared = await cache.displayedCover(for: show, mode: "direct")
        XCTAssertNil(cleared)
    }

    func testCancelledPosterCannotOverwriteNewRequestAfterClearing() async throws {
        let fixture = CoverFixture(poster(), holdFirst: true)
        let cache = ArtworkCache { await fixture.load($0) }
        let url = try WebAddress.checked("https://catalog.example.org/image.png")
        let show = Show(id: 100, title: "作品", image: url)
        let old = Task { try await cache.load(url, maxPixels: 300, mode: "direct") }
        try await wait { await fixture.calls > 0 }
        await cache.clear()
        let recent = try await cache.load(url, maxPixels: 300, mode: "direct")
        await fixture.release()
        do { _ = try await old.value; XCTFail("清除缓存后收到过期图片") } catch is CancellationError {}
        let kept = await cache.displayedCover(for: show, mode: "direct")
        XCTAssertTrue(kept === recent)
        let calls = await fixture.calls
        XCTAssertEqual(calls, 2)
    }

    func testAccelerationRequiresBothPermissionAndACanonicalImage() throws {
        let cover = try WebAddress.checked("https://lain.bgm.tv/r/400/pic/cover/l/aa/bb/100_demo.jpg")
        XCTAssertTrue(ArtworkCache.canWarm(cover))
        for mode in ["automatic", "relay"] {
            XCTAssertFalse(ArtworkOptions(mode: mode, permitted: false).allowsAcceleration(for: cover))
            let options = ArtworkOptions(mode: mode, permitted: true)
            XCTAssertTrue(options.allowsAcceleration(for: cover))
            for raw in [
                "https://image.tmdb.org/t/p/w300/still.jpg",
                "https://lain.bgm.tv/pic/cover/l/0.png",
                "https://lain.bgm.tv/pic/cover/l/aa/bb/100_demo.jpg?private=1",
                "https://catalog.example.org/pic/cover/l/aa/bb/100_demo.jpg",
            ] {
                XCTAssertFalse(options.allowsAcceleration(for: try WebAddress.checked(raw)))
            }
        }
        for mode in ["direct", "unexpected"] {
            XCTAssertFalse(ArtworkOptions(mode: mode, permitted: true).allowsAcceleration(for: cover))
        }
    }

    func testInjectedNetworkUsesItsOwnEpochAndRealImageCacheBeforeStrictProxy() async throws {
        let routing = CatalogRouting()
        routing.select(.invalid)
        routing.resetHealth()
        let version = routing.snapshot.epoch
        let storage = URLCache(memoryCapacity: 1 << 20, diskCapacity: 0)
        let cache = ArtworkCache(routing: routing, responseCache: storage)
        let url = try WebAddress.checked("https://lain.bgm.tv/r/400/pic/cover/l/aa/bb/102_demo.png")
        var request = URLRequest(url: url)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.timeZone = TimeZone(secondsFromGMT: 0)
        date.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss 'GMT'"
        let response = try XCTUnwrap(
            HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: nil,
                headerFields: [
                    "Date": date.string(from: Date().addingTimeInterval(-1)),
                    "Cache-Control": "max-age=180",
                ]))
        storage.storeCachedResponse(CachedURLResponse(response: response, data: poster()), for: request)

        let decoded = try await cache.load(url, maxPixels: 240, mode: "direct", epoch: version)
        XCTAssertEqual(decoded.width, 80)
        XCTAssertEqual(decoded.height, 134)
        storage.removeAllCachedResponses()
        let same = try await cache.load(url, maxPixels: 240, mode: "direct", epoch: version)
        XCTAssertTrue(decoded === same)
        await cache.clear()
        do {
            _ = try await cache.load(url, maxPixels: 240, mode: "direct", epoch: version)
            XCTFail("清空两级缓存后无效代理不得回落到系统连接")
        } catch let error as NetworkFailure {
            XCTAssertEqual(error.kind, .policy)
            XCTAssertTrue(error.proxy)
        }
    }

    func testOnlineHandoffReplacesPendingImageAndKeepsDisplayedPixels() async throws {
        let routing = CatalogRouting()
        routing.observe(.init(status: .satisfied, interfaces: [.wifi]))
        let first = routing.snapshot.epoch
        let fixture = CoverFixture(poster(), holdFirst: true)
        let cache = ArtworkCache(routing: routing) { await fixture.load($0) }
        let url = try WebAddress.checked("https://catalog.example.org/episode.png")
        let show = Show(id: 15, title: "剧照", image: url)
        let late = Task { try await cache.load(url, maxPixels: 240, mode: "automatic", epoch: first) }
        try await wait { await fixture.calls == 1 }
        routing.observe(.init(status: .satisfied, interfaces: [.ethernet]))
        try await wait { await fixture.cancellations == 1 }
        do {
            _ = try await cache.load(url, maxPixels: 240, mode: "automatic", epoch: first)
            XCTFail("旧代次不应再次发起请求")
        } catch is CancellationError {}
        let fresh = try await cache.load(url, maxPixels: 240, mode: "automatic", epoch: routing.snapshot.epoch)
        await fixture.release()
        do { _ = try await late.value; XCTFail("旧网络返回了图片") } catch is CancellationError {}
        routing.resetHealth()
        let kept = await cache.displayedCover(for: show, mode: "automatic")
        XCTAssertTrue(fresh === kept)
        let calls = await fixture.calls
        XCTAssertEqual(calls, 2)
    }

    func testOnlyLastVisibleCancellationStopsSharedFetch() async throws {
        let fixture = CoverFixture(poster(), holdFirst: true)
        let cache = ArtworkCache(routing: CatalogRouting()) { await fixture.load($0) }
        let url = try WebAddress.checked("https://catalog.example.org/fragment.png")
        let first = Task { try await cache.load(url, maxPixels: 240, mode: "direct") }
        try await wait { await fixture.calls == 1 }
        let second = Task { try await cache.load(url, maxPixels: 240, mode: "direct") }
        #if DEBUG
        try await wait { await cache.visibleJoinCount == 1 }
        #endif
        first.cancel()
        do { _ = try await first.value; XCTFail("已取消的读者仍收到图片") } catch is CancellationError {}
        let before = await fixture.cancellations
        XCTAssertEqual(before, 0)
        second.cancel()
        try await wait { await fixture.cancellations == 1 }
        await fixture.release()
        do { _ = try await second.value; XCTFail("最后一位读者仍收到图片") } catch is CancellationError {}
        let show = Show(id: 18, title: "封面", image: url)
        let image = await cache.displayedCover(for: show, mode: "direct")
        XCTAssertNil(image)
        _ = try await cache.load(url, maxPixels: 240, mode: "direct")
        let calls = await fixture.calls
        XCTAssertEqual(calls, 2)
    }

    func testRevokedPermissionCancelsAccelerationAndIsolatesOriginal() async throws {
        let url = try WebAddress.checked("https://lain.bgm.tv/pic/cover/l/aa/bb/100_demo.jpg")
        let fixture = CoverFixture(poster(), holdFirst: true)
        let cache = ArtworkCache(routing: CatalogRouting()) { await fixture.load($0) }
        let stale = Task { try await cache.load(url, maxPixels: 240, mode: "automatic", permitted: true) }
        try await wait { await fixture.calls == 1 }
        await cache.selectionChanged(to: .init(mode: "automatic", permitted: false))
        try await wait { await fixture.cancellations == 1 }
        let original = try await cache.load(url, maxPixels: 240, mode: "automatic")
        await fixture.release()
        do { _ = try await stale.value; XCTFail("撤销后收到旧图片") } catch is CancellationError {}
        let show = Show(id: 100, title: "封面", image: url)
        let current = await cache.displayedCover(for: show, mode: "automatic")
        let old = await cache.displayedCover(for: show, mode: "automatic", permitted: true)
        XCTAssertTrue(original === current)
        XCTAssertNil(old)
        let calls = await fixture.calls
        XCTAssertEqual(calls, 2)
    }

    func testConstrainedNetworkStopsWarmingAndLeavesVisibleReaderAlone() async throws {
        let routing = CatalogRouting()
        let fixture = CoverFixture(poster(), holdFirst: true)
        let cache = ArtworkCache(routing: routing) { await fixture.load($0) }
        let url = try WebAddress.checked("https://lain.bgm.tv/r/400/pic/cover/l/aa/bb/100_demo.jpg")
        let owner = UUID()
        routing.observe(.init(status: .satisfied, interfaces: [.wifi]))
        await cache.prefetch([url], mode: "automatic", owner: owner)
        try await wait { await fixture.calls == 1 }
        routing.observe(.init(status: .satisfied, interfaces: [.wifi], constrained: true))
        try await wait { await fixture.cancellations == 1 }
        await fixture.release()
        for path: NetworkPathFingerprint in [
            .init(status: .satisfied, interfaces: [.wifi], constrained: true),
            .init(status: .satisfied, interfaces: [.wifi], expensive: true),
            .init(status: .satisfied, interfaces: [.cellular]),
        ] {
            routing.observe(path)
            await cache.prefetch([url], mode: "automatic", owner: owner)
            #if DEBUG
            let warming = await cache.warmingCount
            XCTAssertEqual(warming, 0)
            #endif
        }
        _ = try await cache.load(url, maxPixels: 540, mode: "automatic")
        let calls = await fixture.calls
        XCTAssertEqual(calls, 2)
    }

    func testSessionPublishesCurrentEpisodeRateAndPrivacySelection() async throws {
        let suite = "Kazumi-Remote-" + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appending(path: suite, directoryHint: .isDirectory)
        defer {
            preferences.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        preferences.set("direct", forKey: "imageMode")
        let url = try WebAddress.checked("https://catalog.example.org/cover.png")
        let show = Show(id: 12345, title: "暮色湖畔", image: url, episodeCount: 2)
        let clip = try XCTUnwrap(Bundle.main.url(forResource: "Dusk", withExtension: "mp4"))
        let tracks = (1...2).map { PlayTrack(number: $0, name: "第 \($0) 集", url: clip, rule: nil, provider: "样片") }
        let queue = Playlist(request: PlayRequest(show), tracks: tracks, initial: 0)
        let fixture = CoverFixture(poster())
        let cache = ArtworkCache { await fixture.load($0) }
        _ = try await cache.load(url, maxPixels: 240, mode: "direct")
        var info: [String: Any]?
        let remote = RemotePlayback(images: cache, defaults: preferences) { info = $0 }
        let app = AppModel(store: folder.appendingPathComponent("library.json"))
        app.resolveTrack = { track in
            if track.number == 2 { throw MediaError.status(503) }
            return clip
        }
        let session = PlaybackSession(queue: queue, remote: remote)
        defer { session.stop() }
        session.start(app)
        try await wait { session.engine.playing && info?[MPMediaItemPropertyArtwork] != nil }
        XCTAssertEqual(info?[MPMediaItemPropertyTitle] as? String, show.title)
        XCTAssertEqual(info?[MPMediaItemPropertyArtist] as? String, "第 1 集")
        XCTAssertEqual(info?[MPNowPlayingInfoPropertyPlaybackRate] as? Float, session.engine.speed)
        session.modal(true)
        XCTAssertEqual(info?[MPNowPlayingInfoPropertyPlaybackRate] as? Float, 0)
        session.modal(false)
        try await wait { session.engine.playing }
        session.play(false)
        session.seek(to: 12)
        XCTAssertEqual(info?[MPNowPlayingInfoPropertyPlaybackRate] as? Float, 0)
        XCTAssertEqual(info?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double, 12)
        session.select(1)
        XCTAssertEqual(info?[MPMediaItemPropertyArtist] as? String, "第 2 集")
        XCTAssertNil(info?[MPNowPlayingInfoPropertyElapsedPlaybackTime])
        XCTAssertNil(info?[MPMediaItemPropertyPlaybackDuration])
        try await wait { session.issue != nil }
        XCTAssertEqual(info?[MPNowPlayingInfoPropertyPlaybackRate] as? Float, 0)
        preferences.set(false, forKey: "showPlaybackInfo")
        app.resolveTrack = { _ in clip }
        session.play(true)
        try await wait { session.engine.playing }
        XCTAssertEqual(info?[MPMediaItemPropertyTitle] as? String, "Kazumi")
        XCTAssertNil(info?[MPMediaItemPropertyArtist])
        XCTAssertNil(info?[MPMediaItemPropertyArtwork])
        XCTAssertEqual(info?[MPMediaItemPropertyPlaybackDuration] as? Double, 40)
        XCTAssertEqual(info?[MPNowPlayingInfoPropertyPlaybackRate] as? Float, session.engine.speed)
        session.stop()
        XCTAssertNil(info)
        let calls = await fixture.calls
        XCTAssertEqual(calls, 1)
    }
}
