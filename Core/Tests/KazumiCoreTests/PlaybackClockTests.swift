import Foundation
import Synchronization
import Testing
@testable import KazumiCore

@Suite struct PlaybackClockTests {
    @Test func intervalUsesInjectedMonotonicOrigin() async throws {
        let origin = ContinuousClock.now + .seconds(42)
        let times = Mutex<[PlaybackClock.Instant]>([])
        let clock = PlaybackClock(now: { origin }, sleep: { target in times.withLock { $0.append(target) } })
        try await clock.sleep(for: .milliseconds(700))
        try await clock.sleep(until: origin + .seconds(8))
        #expect(times.withLock { $0 } == [origin + .milliseconds(700), origin + .seconds(8)])
    }

    @Test func cancelledBeforeSchedulingDoesNotRegister() async {
        let task = Task {
            let clock = PlaybackClock(sleep: { _ in Issue.record("取消后不应注册定时器") })
            withUnsafeCurrentTask { $0?.cancel() }
            try await clock.sleep(for: .seconds(2))
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func alreadyEnqueuedWakeCannotResumeCancelledWork() async {
        let task = Task {
            let clock = PlaybackClock(sleep: { _ in
                // The platform can deliver a callback already queued at cancellation.
                withUnsafeCurrentTask { $0?.cancel() }
            })
            try await clock.sleep(for: .seconds(2))
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
