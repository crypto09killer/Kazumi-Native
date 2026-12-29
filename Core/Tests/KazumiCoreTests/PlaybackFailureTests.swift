import Foundation
import Synchronization
import Testing
@testable import KazumiCore

@Suite struct PlaybackFailureTests {
    @Test func errorsStayScopedAndNeverEchoUnderlyingContent() {
        let timed = PlaybackFailure(.page, error: URLError(.timedOut))
        #expect(timed.reason.kind == .pageTimeout)
        let wrapped = NSError(
            domain: "fixture", code: 1,
            userInfo: [
                NSUnderlyingErrorKey: URLError(.serverCertificateUntrusted),
                NSLocalizedDescriptionKey: "PRIVATE_FIXTURE_TEXT",
            ])
        let trust = PlaybackFailure(.manifest, error: wrapped)
        #expect(trust.reason.kind == .tls && trust.blocksAutomaticRetry)
        #expect(!trust.localizedDescription.contains("PRIVATE_FIXTURE_TEXT"))
        #expect(PlaybackFailure(.decode, error: trust) == trust)
        #expect(PlaybackFailure(.segment, error: MediaError.status(410)).reason.kind == .segment)
        #expect(PlaybackFailure(.manifest, error: MediaError.unexpectedData).reason.kind == .manifest)
        #expect(PlaybackFailure(.firstFrame, error: MediaError.unexpectedData).reason.kind == .decode)
    }

    @Test func sensitiveFailuresAreTerminal() {
        for code in [401, 403, 407, 429] {
            let failure = PlaybackFailure(.page, error: MediaError.status(code))
            #expect(failure.reason.status == code && failure.blocksAutomaticRetry)
        }
        #expect(PlaybackFailure(.page, .init(.verify)).blocksAutomaticRetry)
        #expect(PlaybackFailure(.segment, error: CancellationError()).blocksAutomaticRetry)
        #expect(!PlaybackFailure(.page, error: URLError(.timedOut)).blocksAutomaticRetry)
    }

    @Test func lookupAndFirstFrameSpendOneBudget() {
        let time = Mutex(ContinuousClock.now)
        let timer = PlaybackClock(now: { time.withLock { $0 } })
        let lookup = RequestBudget(.seconds(25), timer: timer)
        time.withLock { $0 += .seconds(19) }
        let next = lookup.limited(to: .seconds(18))
        #expect(next.remaining == .seconds(6))
        time.withLock { $0 += .seconds(6) }
        #expect(throws: URLError.self) { try next.check() }
        #expect(lookup.remaining == .zero)
    }
}
