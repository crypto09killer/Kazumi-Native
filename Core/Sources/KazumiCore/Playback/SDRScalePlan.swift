import CoreGraphics
import Foundation

/// Geometry for the optional SDR surface. All coordinates are physical pixels.
public struct SDRScalePlan: Equatable, Sendable {
    public let drawable: CGSize
    public let picture: CGRect

    public static func supports(_ input: CGSize) -> Bool {
        // Include portrait encodes, but do not treat ultrawide HD as low resolution.
        let short = min(input.width, input.height)
        let long = max(input.width, input.height)
        return (16...720).contains(short) && long <= 1280
            && input.width.truncatingRemainder(dividingBy: 2) == 0
            && input.height.truncatingRemainder(dividingBy: 2) == 0
    }

    public init?(source: CGSize, viewport: CGSize, fill: Bool) {
        guard Self.supports(source), (1...16384).contains(viewport.width), (1...16384).contains(viewport.height)
        else { return nil }
        let x = viewport.width / source.width
        let y = viewport.height / source.height
        let scale = fill ? max(x, y) : min(x, y)
        guard scale > 1 else { return nil }

        // Bound GPU work to 2x in each dimension and to a 1440p drawable,
        // even on a Retina display. Keep the same aspect and center as the player layer.
        let budget = sqrt((2560 * 1440) / (viewport.width * viewport.height))
        let fraction = min(1, 2 / scale, budget)
        let width = floor(viewport.width * fraction)
        let height = floor(viewport.height * fraction)
        guard width > 0, height > 0 else { return nil }
        let sx = width / source.width
        let sy = height / source.height
        let ratio = fill ? max(sx, sy) : min(sx, sy)
        guard ratio > 1 else { return nil }
        drawable = CGSize(width: width, height: height)
        let w = source.width * ratio
        let h = source.height * ratio
        picture = CGRect(x: (width - w) / 2, y: (height - h) / 2, width: w, height: h)
    }

    /// A periodic AVPlayer observer runs in media time. A 2x rate would
    /// otherwise double the number of callbacks, even on a 120 Hz display.
    public static func interval(fps: Double, rate: Double) -> Double? {
        guard rate.isFinite, rate > 0, fps.isFinite, fps >= 1, fps <= 60.01 else { return nil }
        return max(1 / fps, rate / 60)
    }
}

/// Event-driven hysteresis for power changes and adaptive HLS renditions.
/// The host needs at most one wake-up, and none while a constraint is active.
public struct SDRAvailability: Sendable {
    public enum Decision: Equatable, Sendable {
        case original
        case wait(until: ContinuousClock.Instant)
        case enhance
    }

    private var constrained = false
    private var oversized = false
    private var deadline: ContinuousClock.Instant?

    public init() {}

    public mutating func update(
        constrained: Bool, presentation: CGSize, now: ContinuousClock.Instant
    ) -> Decision {
        // A newly ready HLS item may not have reported a size yet. The
        // decoded frame is always validated independently before mapping.
        let unavailable = presentation == .zero ? oversized : !SDRScalePlan.supports(presentation)
        if self.constrained && !constrained {
            deadline = now.advanced(by: .seconds(5))
        }
        if oversized && !unavailable {
            deadline = max(deadline ?? now, now.advanced(by: .seconds(1)))
        }
        self.constrained = constrained
        oversized = unavailable
        guard !constrained && !unavailable else { return .original }
        if let deadline, now < deadline { return .wait(until: deadline) }
        deadline = nil
        return .enhance
    }
}
