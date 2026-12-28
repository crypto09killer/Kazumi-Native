import Foundation
import KazumiCore
import XCTest

/// Compiled into both test hosts so the platform branches are exercised on their actual SDK.
@MainActor final class SharedCoreTests: XCTestCase {
    func testCommonRecoveryWindowsAndCutBoundaries() {
        let start = ContinuousClock.now
        var window = BufferingWindow()
        XCTAssertFalse(window.update(waiting: true, now: start))
        XCTAssertFalse(window.update(waiting: true, now: start + .milliseconds(3999)))
        XCTAssertTrue(window.update(waiting: true, now: start + .seconds(4)))
        XCTAssertFalse(window.update(waiting: false, now: start + .seconds(5)))
        XCTAssertFalse(SourcePerformance.canResume(at: 89.5, duration: 90, previous: 90))
        XCTAssertTrue(SourcePerformance.canResume(at: 25, duration: 90, previous: 93))
        XCTAssertFalse(SourcePerformance.canResume(at: 25, duration: 90, previous: 94))
    }

    #if DEBUG && (targetEnvironment(simulator) || os(macOS))
    func testPlatformIdentityAndOfflineComments() async throws {
        #if os(macOS)
        let agent = "KazumiNative/Kazumi-Mac/0.1 (macOS)"
        #else
        let agent = "KazumiNative/Kazumi-iOS/0.1 (iOS)"
        #endif
        let service = try DandanPlay.fixture { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), agent)
            XCTAssertTrue(request.url?.path.hasSuffix("/search/episodes") == true)
            return Data(#"{"success":true,"animes":[{"animeId":41,"animeTitle":"湖畔"}]}"#.utf8)
        }
        let response = try await service.search("湖畔")
        XCTAssertEqual(response.series.map(\.id), [41])
    }
    #endif
}
