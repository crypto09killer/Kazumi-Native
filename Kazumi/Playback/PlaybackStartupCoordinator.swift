import Foundation
import KazumiCore

/// The catalogue lookup, candidate race and first frame share one deadline.
/// A new episode or explicit retry starts over. A different provider does not.
@MainActor final class PlaybackStartupCoordinator {
    typealias OpenRelay = @Sendable (HLSGrant) async throws -> PlaybackRelay
    private let openRelay: OpenRelay
    private let clock: PlaybackClock
    private let limit: Duration
    private var alarm: Task<Void, Never>?
    private var operation: Task<Void, Never>?
    private var race: SourceSelection?
    private var stage = PlaybackStage.page
    private(set) var budget: RequestBudget?
    private(set) var automatic = false

    init(clock: PlaybackClock, limit: Duration, openRelay: @escaping OpenRelay) {
        self.openRelay = openRelay
        self.clock = clock
        self.limit = limit
    }

    isolated deinit {
        alarm?.cancel()
        operation?.cancel()
    }

    func cancel() {
        alarm?.cancel()
        operation?.cancel()
        alarm = nil
        operation = nil
        race = nil
        budget = nil
    }

    func extend(_ session: PlaybackSession) {
        budget = RequestBudget(limit, timer: clock)
        arm(session)
    }

    private func arm(_ session: PlaybackSession) {
        alarm?.cancel()
        guard let budget else { return }
        let token = session.playbackToken
        alarm = Task { [weak self, weak session] in
            do { try await budget.waitUntilExpired() } catch { return }
            guard let self, let session, session.accepts(token) else { return }
            self.expire(session)
        }
    }

    private func expire(_ session: PlaybackSession) {
        let phase = race?.currentStage ?? stage
        session.failOpening(PlaybackFailure(phase, error: URLError(.timedOut)))
    }

    private func valid(_ session: PlaybackSession, _ token: PlaybackToken, epoch: NetworkEpoch) -> Bool {
        guard !Task.isCancelled, session.accepts(token), let budget,
            session.track.url.isFileURL || CatalogRouting.shared.snapshot.transportEpoch == epoch
        else { return false }
        if budget.remaining == .zero { expire(session); return false }
        return true
    }

    func start(
        _ session: PlaybackSession, continuing: RequestBudget?, automatic: Bool,
        plan: PlaybackRecoveryCoordinator.Plan?,
        resolve: (@MainActor (PlayTrack) async throws -> URL)?
    ) {
        cancel()
        self.automatic = automatic || continuing != nil && session.queue.lookup?.startupBudget != nil
        let duration = self.automatic ? min(.seconds(25), limit) : limit
        budget = continuing?.limited(to: duration) ?? RequestBudget(duration, timer: clock)
        let token = session.playbackToken
        let snapshot = CatalogRouting.shared.snapshot
        let epoch = snapshot.transportEpoch
        let openRelay = self.openRelay
        let track = session.track
        stage = .page
        race = plan?.race
        arm(session)
        #if os(iOS)
        let keepSpare = session.canKeepSpare
        #else
        let keepSpare = false
        #endif
        operation = Task { [weak self, weak session] in
            do {
                try Task.checkCancellation()
                if let plan {
                    let result = try await plan.race.best(seed: plan.seed, keepRunnerUp: keepSpare)
                    guard let self, let session, self.valid(session, token, epoch: epoch) else { return }
                    self.race = nil
                    guard !session.compared(plan, result: result) else { return }
                    if let failure = plan.race.failure, failure.blocksAutomaticRetry { throw failure }
                    if !plan.race.resolvedSeed && track.rule?.useWebView == true && !PageResolver.direct(track.url)
                    {
                        throw plan.race.failure ?? PlaybackFailure(.page, .init(.pageTimeout))
                    }
                    guard let rule = track.rule, session.permitsRule(rule) else {
                        throw NetworkFailure(.policy)
                    }
                }
                // The system player may support media for which a silent preview
                // cannot show a frame. It still spends the same startup budget.
                try Task.checkCancellation()
                let url: URL
                if let ready = plan?.race.relaySeedURL {
                    url = ready
                } else if let resolve {
                    url = try await resolve(track)
                } else {
                    url = try await track.resolve()
                }
                try Task.checkCancellation()
                guard session?.accepts(token) == true,
                    track.url.isFileURL || snapshot.transportEpoch == CatalogRouting.shared.snapshot.transportEpoch
                else { return }
                if track.rule?.useWebView == true && !PageResolver.direct(track.url) {
                    session?.observations?.reached(.page)
                }
                var relay: PlaybackRelay?
                if let grant = try HLSGrant.selected(
                    page: track.url, media: url, rule: track.rule,
                    snapshot: snapshot, token: token)
                {
                    self?.stage = .manifest
                    relay = try await openRelay(grant)
                }
                guard let self, let session, self.valid(session, token, epoch: epoch) else {
                    relay?.stop()
                    return
                }
                self.stage = .preparing
                session.resolved(url, relay: relay)
            } catch {
                guard let self, let session, self.valid(session, token, epoch: epoch) else { return }
                let failure = PlaybackFailure(self.stage, error: error)
                if !session.tryNextSource(after: failure) { session.failOpening(failure) }
            }
        }
    }

    func next(_ search: PlaybackLookup, in session: PlaybackSession, after failure: PlaybackFailure) {
        operation?.cancel()
        race = nil
        stage = .matching
        let token = session.playbackToken
        let epoch = CatalogRouting.shared.snapshot.transportEpoch
        arm(session)
        operation = Task { [weak self, weak session] in
            let next = try? await search.next()
            guard let self, let session, self.valid(session, token, epoch: epoch) else { return }
            if let next {
                session.replace(next, continuing: self.budget)
            } else {
                session.failOpening(search.lastFailure ?? failure)
            }
        }
    }

    func ready(waitForFrame: Bool) {
        if waitForFrame { stage = .firstFrame } else { cancel() }
    }
}
