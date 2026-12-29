import Foundation

/// Identifies one playback request, including a retry of the very same episode.
public struct PlaybackToken: Hashable, Sendable {
    public let showID: Int
    public let episode: Int
    public let generation: UUID

    public init(showID: Int, episode: Int, generation: UUID = UUID()) {
        self.showID = showID
        self.episode = episode
        self.generation = generation
    }
}

public struct PlaybackCheckpoint: Sendable {
    private let clock: PlaybackClock
    private var active: PlaybackToken?
    private var lastWrite: PlaybackClock.Instant?

    public init(clock: PlaybackClock = .init()) { self.clock = clock }

    public mutating func begin(_ token: PlaybackToken) {
        active = token
        lastWrite = nil
    }

    public mutating func end() { active = nil }

    /// Explicit pause, seek, handoff and exit saves bypass the periodic interval.
    public var isDue: Bool {
        guard active != nil else { return false }
        guard let lastWrite else { return true }
        return clock.now - lastWrite >= .seconds(5)
    }

    public mutating func checkpoint(
        for token: PlaybackToken, elapsed: Double, duration: Double, completed: Bool,
        diagnostic: Bool, ready: Bool, closed: Bool, finished: Bool, previous: PlaybackMark?
    ) -> PlaybackMark? {
        let episode = token.episode
        guard active == token, ready, !closed, !finished || completed,
            (1...100_000).contains(episode), elapsed.isFinite, elapsed >= 0,
            elapsed > 0.25 || completed
        else { return nil }

        lastWrite = clock.now
        guard !diagnostic else { return nil }
        let mark = PlaybackMark(episode: episode, elapsed: elapsed, duration: duration, completed: completed)
        // A pause, window close and quit may all report the same point. Do
        // not move that episode up the history again or change its sync date.
        if let previous, previous.episode == mark.episode, previous.elapsed == mark.elapsed,
            previous.duration == mark.duration, previous.completed == mark.completed
        {
            return nil
        }
        return mark
    }
}
