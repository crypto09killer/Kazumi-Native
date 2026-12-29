import AVFoundation
import KazumiCore
import Observation

enum StandbyNetwork { case unavailable, unmetered, metered }

enum StandbyPolicy: String {
    case unmetered, all, off

    func permits(_ network: StandbyNetwork, lowPower: Bool, thermal: ProcessInfo.ThermalState) -> Bool {
        guard self != .off, !lowPower, thermal != .serious, thermal != .critical else { return false }
        return network == .unmetered || (self == .all && network == .metered)
    }
}

/// Owns at most one paused decoder. All state is scoped to one playback
/// generation. Hand-off transfers ownership, so cancellation cannot stop a
/// player that has already been attached to AppleEngine.
@MainActor @Observable
final class PlaybackStandby {
    typealias Candidate = SourceSelection.Candidate
    typealias Work = Task<Candidate?, Never>

    private(set) var ready: Candidate?
    private(set) var pending: Work?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var expires: ContinuousClock.Instant
    @ObservationIgnored private var retryQueue: Playlist?
    @ObservationIgnored private var prepareAfter: ContinuousClock.Instant
    @ObservationIgnored private var alignAfter: ContinuousClock.Instant
    @ObservationIgnored private var seekAfter: ContinuousClock.Instant?
    @ObservationIgnored private var stableEnd: (point: Double, since: ContinuousClock.Instant)?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var usedWarning = false

    private let clock: PlaybackClock

    init(clock: PlaybackClock = .init()) {
        self.clock = clock
        expires = clock.now
        prepareAfter = clock.now
        alignAfter = clock.now
    }

    var active: Bool { ready != nil || pending != nil }
    var recent: Candidate? {
        guard let ready, clock.now < expires, ready.preview.layer.isReadyForDisplay,
            ready.preview.player.currentItem?.status == .readyToPlay
        else { return nil }
        return ready
    }

    var provider: String? { recent.map { $0.queue.tracks[$0.queue.initial].provider } }

    func start() {
        reset()
        let now = clock.now
        prepareAfter = now + .milliseconds(1250)
        alignAfter = now
        failures = 0
        usedWarning = false
    }

    /// A fast first frame may arrive before a slow MP4 has enough media
    /// buffered. Keep the decoder, let it finish, then validate it again.
    func accept(_ spare: Candidate?, finishing: Work?, target: MediaPreview.Target, lookup: PlaybackLookup) {
        if let spare, let rule = spare.queue.tracks[spare.queue.initial].rule, lookup.permits(rule),
            spare.preview.canTakeOver(target)
        {
            finishing?.cancel()
            store(spare)
            return
        }
        prepare(inherited: true) {
            let candidate: Candidate?
            if let finishing {
                candidate = await withTaskCancellationHandler {
                    await finishing.value
                } onCancel: {
                    finishing.cancel()
                }
            } else {
                candidate = spare
            }
            guard !Task.isCancelled, let candidate, let rule = candidate.queue.tracks[candidate.queue.initial].rule,
                lookup.permits(rule), let preview = try? await candidate.preview.aligned(to: target),
                lookup.permits(rule)
            else { return nil }
            return Candidate(queue: candidate.queue, preview: preview)
        }
    }

    func reset(keepReady: Bool = false) {
        stableEnd = nil
        seekAfter = nil
        if pending != nil {
            generation = UUID()
            pending?.cancel()
            pending = nil
        }
        if !keepReady { ready = nil }
        if ready == nil { retryQueue = nil }
    }

    func didSeek(now: ContinuousClock.Instant? = nil) {
        let now = now ?? clock.now
        stableEnd = nil
        seekAfter = now + .milliseconds(750)
        alignAfter = now
    }

    func keepForRetry(_ candidate: Candidate) {
        guard !active, candidate.preview.player.isMuted, candidate.preview.player.rate == 0 else { return }
        store(candidate)
    }

    func take() -> Work? {
        generation = UUID()
        let running = pending
        pending = nil
        if let ready {
            self.ready = nil
            return Task { ready }
        }
        return running
    }

    /// An old decoder may lose the ability to seek while the same episode
    /// is still available. Reopen its exact road once, without retaining
    /// that decoder, a resolved playback URL or a previous lookup.
    func takeRetry(now: ContinuousClock.Instant? = nil) -> Playlist? {
        let now = now ?? clock.now
        defer { retryQueue = nil }
        return now < expires ? retryQueue : nil
    }

    /// Preserve a single chapter whose duration was already checked when
    /// its first seek ran out of time. This is only a hint, never playable
    /// until a fresh preview has decoded and buffered the new position.
    func rememberInterruptedSeek(_ queue: Playlist) {
        guard retryQueue == nil, ready == nil else { return }
        retryQueue = queue
        retryQueue?.lookup = nil
        expires = clock.now + .seconds(300)
    }

    func canPrepare(now: ContinuousClock.Instant) -> Bool {
        !active && failures < 2 && now >= prepareAfter
    }

    func validate(now: ContinuousClock.Instant, permitted: (SourceRule) -> Bool) {
        guard let ready else { return }
        let track = ready.queue.tracks[ready.queue.initial]
        guard now < expires, let rule = track.rule, permitted(rule)
        else { reset(); return }
        // The decoder can also fail while paused, before a predictive
        // seek starts. Drop it but keep the one-shot chapter retry.
        if ready.preview.player.currentItem?.status != .readyToPlay {
            self.ready = nil
        }
    }

    private func store(_ candidate: Candidate) {
        ready = candidate
        retryQueue = candidate.queue
        retryQueue?.lookup = nil
        failures = 0
        expires = clock.now + .seconds(300)
    }

    func prepare(inherited: Bool = false, _ work: @escaping @MainActor () async -> Candidate?) {
        guard pending == nil else { return }
        let token = UUID()
        generation = token
        ready = nil
        pending = Task { [weak self] in
            let value = await work()
            guard !Task.isCancelled else { return nil }
            if let self, self.generation == token {
                self.pending = nil
                if let value {
                    self.store(value)
                } else if !inherited {
                    self.failures += 1
                    // One bounded retry covers a transient catalogue failure
                    // while the primary is still playing. Never poll a site.
                    self.prepareAfter = self.clock.now + .milliseconds(2500)
                }
            }
            return value
        }
    }

    /// A shrinking buffer with a stationary end can warn us *before* a
    /// freeze. Do not mirror an entire episode or seek every time it advances.
    func alignmentPoint(
        position: Double, ahead: Double, speed: Double, duration: Double, now: ContinuousClock.Instant
    ) -> Double? {
        let end = position + ahead
        guard ahead.isFinite, ahead > 0, speed > 0, end < duration - 3 else {
            stableEnd = nil
            return nil
        }
        // Wait for the scrubber and primary buffer to settle. A spare from
        // many minutes ago may no longer be able to fetch this segment.
        // Test the new region once while there is still time to replace it.
        if let seekAfter, now >= seekAfter, let ready, ahead / speed >= 2.5 {
            self.seekAfter = nil
            let point = position + min(6 * speed, ahead - 0.4)
            if abs(position - ready.preview.point) >= 30, let item = ready.preview.player.currentItem,
                MediaPreview.bufferedSeconds(item, at: point) < 1.5 * speed
            {
                return point
            }
        }
        guard let stableEnd, abs(stableEnd.point - end) < 0.3 else {
            self.stableEnd = (end, now)
            return nil
        }
        let unchanged = now - stableEnd.since
        // A seek may take four seconds. When the end hasn't moved for
        // that long, leave time for both the seek and a fresh provider.
        let horizon: Double = unchanged >= .seconds(4) ? 11 : 6
        guard pending == nil, now >= alignAfter, unchanged >= .milliseconds(1800),
            ahead / speed < horizon, ahead / speed > 0.65
        else { return nil }
        if let ready {
            guard let item = ready.preview.player.currentItem,
                MediaPreview.bufferedSeconds(item, at: end) < 1.5 * speed
            else { return nil }
        } else {
            // When normal preparation exhausted both attempts, a draining
            // buffer can justify just one more attempt for this episode.
            guard failures >= 2, !usedWarning, ahead / speed >= 2.5 else { return nil }
            usedWarning = true
        }
        alignAfter = now + .seconds(45)
        return max(position, end - 0.35)
    }

    isolated deinit { pending?.cancel() }
}
