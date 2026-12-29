#if DEBUG
import AVFoundation
import Foundation
import KazumiCore
@testable import Kazumi

@MainActor enum MacScrubCheck {
    /// Cancelling a drag must not be equivalent to committing it. The mouse-up
    /// may still arrive after cancellation, long after the previous save.
    static func verify(_ session: PlaybackSession) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !session.engine.ready || session.engine.duration < 20 {
            guard ContinuousClock.now < deadline else { throw MediaError.message("本地样片未就绪") }
            try await Task.sleep(for: .milliseconds(20))
        }
        session.play(false)
        session.seek(to: 6)
        while session.engine.isSeeking {
            guard ContinuousClock.now < deadline else { throw MediaError.message("初始定位超时") }
            try await Task.sleep(for: .milliseconds(20))
        }
        let item = session.engine.player.currentItem
        session.scrubbing(true)
        session.seeking = 19
        session.cancelScrubbing()
        session.scrubbing(false)
        guard session.seeking == nil, !session.engine.isSeeking, !session.engine.intendsPlayback,
            session.engine.player.currentItem === item, abs(session.engine.position - 6) < 0.3,
            !session.recoveringSource
        else { throw MediaError.message("取消拖动后误定位或恢复") }
    }
}

#if !PLAYBACK_COMMAND_LINE
import XCTest

@MainActor final class PlaybackCancellationTests: XCTestCase {
    func testCancelledDragIgnoresLaterMouseUp() async throws {
        let queue = try XCTUnwrap(Playlist.diagnostic())
        let app = AppModel(store: LocalFiles.root.appending(path: UUID().uuidString))
        let session = PlaybackSession(queue: queue)
        session.engine.player.isMuted = true
        session.start(app)
        defer { session.stop() }
        try await MacScrubCheck.verify(session)
        XCTAssertTrue(app.library.entries.isEmpty)
    }
}
#endif
#endif
