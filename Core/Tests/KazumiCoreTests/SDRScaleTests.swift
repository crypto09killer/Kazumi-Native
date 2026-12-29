import Foundation
import Testing
@testable import KazumiCore

@Test func sdrSourceAndCadence() throws {
    #expect(SDRScalePlan.supports(CGSize(width: 1280, height: 720)))
    #expect(SDRScalePlan.supports(CGSize(width: 480, height: 854)))
    for size in [
        CGSize.zero, CGSize(width: 853, height: 480), CGSize(width: 1280, height: 722),
        CGSize(width: 1920, height: 720), CGSize(width: 1080, height: 1920),
    ] {
        #expect(!SDRScalePlan.supports(size))
    }
    #expect(SDRScalePlan.interval(fps: 24, rate: 1) == 1.0 / 24)
    #expect(SDRScalePlan.interval(fps: 60, rate: 2) == 1.0 / 30)
    #expect(SDRScalePlan.interval(fps: 24, rate: 0) == nil)
    #expect(SDRScalePlan.interval(fps: 120, rate: 1) == nil)
}

@Test func sdrViewportFitAndCenterCrop() throws {
    let input = CGSize(width: 640, height: 360)
    let window = CGSize(width: 960, height: 720)
    let fit = try #require(SDRScalePlan(source: input, viewport: window, fill: false))
    let fill = try #require(SDRScalePlan(source: input, viewport: window, fill: true))
    #expect(fit.picture == CGRect(x: 0, y: 90, width: 960, height: 540))
    #expect(fill.picture == CGRect(x: -160, y: 0, width: 1280, height: 720))
    #expect(SDRScalePlan(source: input, viewport: input, fill: false) == nil)
    #expect(SDRScalePlan(source: input, viewport: .zero, fill: true) == nil)
    let large = try #require(SDRScalePlan(source: input, viewport: CGSize(width: 5120, height: 2880), fill: true))
    #expect(large.drawable == CGSize(width: 1280, height: 720))
}

@Test func sdrRecoveryWaitsForStablePower() {
    let start = ContinuousClock.now
    let size = CGSize(width: 960, height: 540)
    var budget = SDRAvailability()
    func state(_ second: Int, _ limited: Bool) -> SDRAvailability.Decision {
        budget.update(constrained: limited, presentation: size, now: start.advanced(by: .seconds(second)))
    }
    #expect(state(0, false) == .enhance)
    #expect(state(1, true) == .original)
    #expect(state(2, false) == .wait(until: start.advanced(by: .seconds(7))))
    #expect(state(5, true) == .original)
    #expect(state(6, false) == .wait(until: start.advanced(by: .seconds(11))))
    #expect(state(7, false) == .wait(until: start.advanced(by: .seconds(11))))
    #expect(state(11, false) == .enhance)
}

@Test func sdrRecoveryIgnoresTransientRenditions() {
    let start = ContinuousClock.now
    let small = CGSize(width: 1280, height: 720)
    let large = CGSize(width: 1920, height: 1080)
    var budget = SDRAvailability()
    func state(_ second: Int, _ size: CGSize, limited: Bool = false) -> SDRAvailability.Decision {
        budget.update(constrained: limited, presentation: size, now: start.advanced(by: .seconds(second)))
    }
    #expect(state(0, .zero) == .enhance)
    #expect(state(1, large) == .original)
    #expect(state(2, .zero) == .original)
    #expect(state(3, small) == .wait(until: start.advanced(by: .seconds(4))))
    #expect(state(4, small) == .enhance)
    #expect(state(5, large, limited: true) == .original)
    #expect(state(6, large) == .original)
    #expect(state(7, small) == .wait(until: start.advanced(by: .seconds(11))))
    #expect(state(11, small) == .enhance)
}
