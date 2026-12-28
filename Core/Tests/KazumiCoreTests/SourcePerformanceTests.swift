import Foundation
import Testing
@testable import KazumiCore

@Test func firstFrameAndMeasuredThroughputBothAffectSelection() {
    func sample(_ delay: Double, _ mbps: Double?, _ rate: Double? = 2) -> SourcePerformance {
        .init(startup: delay, throughput: mbps.map { $0 * 1e6 }, mediaRate: rate.map { $0 * 1e6 })
    }
    #expect(sample(0.7, 18).preferred(over: sample(0.1, 2.2), speed: 1))
    #expect(sample(0.2, 16).preferred(over: sample(2, 40), speed: 1))
    #expect(sample(0.5, 10, nil).preferred(over: sample(0.5, 4, nil), speed: 1))
    #expect(sample(1, 6).preferred(over: sample(0.1, 3), speed: 2))
    #expect(sample(1, 6).preferred(over: sample(0.1, 8, 10), speed: 1))
    #expect(sample(0.1, 10).preferred(over: sample(0.1, nil, 0.01), speed: 1))
    #expect(sample(0.2, .nan).throughput == nil)
    #expect(sample(0.2, -1).throughput == nil)
    #expect(sample(.nan, 100).cost(speed: 1).isInfinite)
}

@Test func stallRequiresSustainedOrRepeatedBuffering() {
    let start = ContinuousClock.now
    var window = BufferingWindow()
    func record(waiting: Bool, now: ContinuousClock.Instant) -> Bool {
        window.update(waiting: waiting, now: now)
    }
    #expect(!record(waiting: true, now: start))
    #expect(!record(waiting: true, now: start + .seconds(3)))
    #expect(record(waiting: true, now: start + .seconds(4)))
    #expect(!record(waiting: false, now: start + .seconds(5)))
    #expect(!record(waiting: true, now: start + .seconds(40)))
    #expect(!record(waiting: false, now: start + .seconds(42)))
    #expect(!record(waiting: true, now: start + .seconds(45)))
    #expect(!record(waiting: false, now: start + .seconds(47)))
    #expect(!record(waiting: true, now: start + .seconds(49)))
    #expect(record(waiting: true, now: start + .seconds(51)))
}

@Test func recoveryRejectsMismatchedCutsAndUnseekableStreams() {
    #expect(SourcePerformance.canResume(at: 120, duration: 1441, previous: 1440))
    #expect(!SourcePerformance.canResume(at: 120, duration: 800, previous: 1440))
    #expect(!SourcePerformance.canResume(at: 1439, duration: 1438, previous: 1440))
    #expect(!SourcePerformance.canResume(at: 1, duration: .infinity, previous: 1440))
}

@Test func recoveryPreparationOverlapsConfirmationAndDebouncesJitter() {
    let start = ContinuousClock.now
    var window = BufferingWindow()
    func decision(
        _ milliseconds: Int, ready: Bool = true, waiting: Bool = true, failed: Bool = false
    )
        -> ContinuousClock.Instant?
    {
        window.recoveryDeadline(
            waiting: waiting, prepared: ready, failed: failed, now: start + .milliseconds(milliseconds))
    }

    #expect(decision(0) == start + .milliseconds(800))
    #expect(decision(220, waiting: false) == nil)
    #expect(decision(400, ready: false) == nil)
    #expect(decision(720, ready: false) == nil)
    #expect(decision(880, ready: false) == start + .milliseconds(1650))
    #expect(decision(960, waiting: false) == nil)
    #expect(decision(1200) == start + .milliseconds(2000))
    #expect(decision(1800, waiting: false) == nil)
    #expect(decision(2600) == start + .milliseconds(3150))
    #expect(decision(3000, waiting: false) == nil)
    #expect(decision(35_000) == start + .milliseconds(35_800))
    #expect(decision(35_010, failed: true) == start + .milliseconds(35_010))
}

@Test func shortPausesNeverAccumulateIntoASustainedStall() {
    let start = ContinuousClock.now
    var window = BufferingWindow()
    func record(waiting: Bool, now: ContinuousClock.Instant) -> Bool {
        window.update(waiting: waiting, now: now)
    }
    for second in 0..<8 {
        let now = start + .seconds(second)
        #expect(!record(waiting: true, now: now))
        #expect(!record(waiting: false, now: now + .milliseconds(999)))
    }
    #expect(!record(waiting: true, now: start + .seconds(8)))
    #expect(!record(waiting: true, now: start + .milliseconds(11_999)))
    #expect(record(waiting: true, now: start + .seconds(12)))
}

@Test func expiredStandbyReusesStallStartAndClearsAfterRecovery() {
    let start = ContinuousClock.now
    var window = BufferingWindow()
    func deadline(_ ms: Int, prepared: Bool, waiting: Bool = true) -> ContinuousClock.Instant? {
        window.recoveryDeadline(waiting: waiting, prepared: prepared, failed: false, now: start + .milliseconds(ms))
    }
    #expect(deadline(0, prepared: true) == start + .milliseconds(800))
    #expect(deadline(300, prepared: false) == nil)
    #expect(deadline(450, prepared: false) == start + .milliseconds(1250))
    #expect(deadline(640, prepared: false, waiting: false) == nil)
    #expect(deadline(820, prepared: true) == start + .milliseconds(1620))
}

@Test func canResumeRequiresFinitePositionAndOverHalfSecondRemaining() {
    #expect(!SourcePerformance.canResume(at: 10, duration: 10.5, previous: 0))
    #expect(SourcePerformance.canResume(at: 10, duration: 10.75, previous: 0))
    #expect(!SourcePerformance.canResume(at: -1, duration: 60, previous: 60))
    #expect(!SourcePerformance.canResume(at: Double.nan, duration: 60, previous: 60))
    #expect(!SourcePerformance.canResume(at: Double.infinity, duration: 60, previous: 60))
    #expect(!SourcePerformance.canResume(at: -Double.infinity, duration: 60, previous: 60))
}

@Test func canResumeAppliesUnknownPreviousAndDurationTolerances() {
    #expect(SourcePerformance.canResume(at: 10, duration: 60, previous: 0))
    #expect(SourcePerformance.canResume(at: 10, duration: 60, previous: -1))
    #expect(SourcePerformance.canResume(at: 10, duration: 53, previous: 50))
    #expect(!SourcePerformance.canResume(at: 10, duration: 53.5, previous: 50))
    #expect(SourcePerformance.canResume(at: 10, duration: 206, previous: 200))
    #expect(!SourcePerformance.canResume(at: 10, duration: 206.5, previous: 200))
    #expect(SourcePerformance.canResume(at: 10, duration: 194, previous: 200))
    #expect(!SourcePerformance.canResume(at: 10, duration: 193.5, previous: 200))
}
