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

    init(_ data: Data, holdFirst: Bool = false) {
        self.data = data
        self.holdFirst = holdFirst
    }

    func load(_ request: URLRequest) async -> Data {
        calls += 1
        if holdFirst && calls == 1 {
            return await withCheckedContinuation { continuation = $0 }
        }
        return data
    }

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
