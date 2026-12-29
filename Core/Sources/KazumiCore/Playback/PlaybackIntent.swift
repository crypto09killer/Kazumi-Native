import Foundation

/// Explicit play/pause survives overlapping temporary holds. A release never
/// manufactures a new play command, even if it arrives after a user pause.
public struct PlaybackIntent: Sendable, Equatable {
    public enum Hold: Sendable, Hashable { case sheet, scrub, audio, handoff }
    public private(set) var requested = true
    private var holds: Set<Hold> = []
    private var background: UUID?
    public var shouldPlay: Bool { requested && holds.isEmpty }

    public init() {}

    public mutating func open(playing: Bool, sheet: Bool) {
        requested = playing
        holds.remove(.scrub)
        holds.remove(.handoff)
        hold(.sheet, sheet)
        background = nil
    }

    public mutating func request(_ playing: Bool) { requested = playing }

    public mutating func hold(_ reason: Hold, _ active: Bool) {
        if active { holds.insert(reason) } else { holds.remove(reason) }
    }

    public mutating func interrupt(sharing: Bool) {
        holds.insert(.audio)
        if sharing { requested = false }
    }

    @discardableResult
    public mutating func resumeAudio(allowed: Bool) -> Bool {
        guard holds.remove(.audio) != nil else { return false }
        if !allowed { requested = false }
        return true
    }

    public mutating func enterBackground() -> UUID {
        let ticket = UUID()
        background = ticket
        return ticket
    }

    public mutating func enterForeground() { background = nil }

    public mutating func finishGrace(_ ticket: UUID, canContinue: Bool) -> Bool {
        guard background == ticket else { return false }
        background = nil
        guard !canContinue else { return false }
        requested = false
        return true
    }
}
