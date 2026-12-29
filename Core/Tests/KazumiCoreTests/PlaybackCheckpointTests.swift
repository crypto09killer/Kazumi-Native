import Foundation
import Synchronization
import Testing
@testable import KazumiCore

@Suite struct PlaybackCheckpointTests {
    let firstEpisode = PlaybackToken(showID: 42, episode: 1)
    let thirdEpisode = PlaybackToken(showID: 42, episode: 3)

    private func started() -> PlaybackCheckpoint {
        var progress = PlaybackCheckpoint()
        progress.begin(firstEpisode)
        return progress
    }

    private func capture(
        _ progress: inout PlaybackCheckpoint, seconds: Double = 17,
        done: Bool = false, sample: Bool = false, ready: Bool = true, closed: Bool = false, finished: Bool = false,
        previous: PlaybackMark? = nil, token: PlaybackToken? = nil
    ) -> PlaybackMark? {
        let request = token ?? firstEpisode
        return progress.checkpoint(
            for: request, elapsed: seconds, duration: 40, completed: done, diagnostic: sample, ready: ready,
            closed: closed, finished: finished, previous: previous)
    }

    @Test func explicitSaveBeatsTimerAndClosesOnlyOnce() throws {
        let instant = Mutex(ContinuousClock.now)
        var progress = PlaybackCheckpoint(clock: PlaybackClock(now: { instant.withLock { $0 } }))
        #expect(!progress.isDue)
        progress.begin(firstEpisode)
        #expect(progress.isDue)
        let playing = try #require(capture(&progress))
        instant.withLock { $0 += .milliseconds(4999) }
        #expect(!progress.isDue)
        instant.withLock { $0 += .milliseconds(1) }
        #expect(progress.isDue)
        let paused = try #require(capture(&progress, seconds: 19, previous: playing))
        #expect(!progress.isDue)
        #expect(capture(&progress, seconds: 19, previous: paused) == nil)
        #expect(capture(&progress, seconds: 24, closed: true, previous: paused) == nil)
        #expect(capture(&progress, seconds: 4, previous: paused)?.resume == 4)
        progress.end()
        #expect(!progress.isDue)
        #expect(capture(&progress) == nil)
    }

    @Test func staleOwnerCannotWriteOrDelayFreshCheckpoint() {
        var progress = started()
        let generation = firstEpisode.generation
        let old = [
            PlaybackToken(showID: 77, episode: 1, generation: generation),
            PlaybackToken(showID: 42, episode: 2, generation: generation),
            PlaybackToken(showID: 42, episode: 1),
        ]
        for token in old {
            #expect(capture(&progress, done: true, token: token) == nil)
            #expect(progress.isDue)
        }
        #expect(capture(&progress) != nil)
        progress.begin(thirdEpisode)
        #expect(capture(&progress, done: true) == nil)
        #expect(progress.isDue)
    }

    @Test func invalidFramesAndDiagnosticsLeaveExistingHistoryAlone() {
        var progress = started()
        let old = PlaybackMark(episode: 1, elapsed: 31, duration: 40)
        for seconds: Double in [-1, 0, 0.25, .infinity, .nan] {
            #expect(capture(&progress, seconds: seconds, previous: old) == nil)
        }
        #expect(capture(&progress, sample: true, previous: old) == nil)
        #expect(capture(&progress, ready: false, previous: old) == nil)
        for episode in [0, 100_001] {
            let invalid = PlaybackToken(showID: 42, episode: episode)
            progress.begin(invalid)
            #expect(capture(&progress, token: invalid) == nil)
        }
    }

    @Test func finishCannotBeUndoneByStopAndARealReplayIsAllowed() throws {
        var progress = started()
        let mark = try #require(capture(&progress, seconds: 36, done: true, finished: true))
        #expect(mark.completed && mark.resume == 0)
        #expect(capture(&progress, seconds: 36, finished: true, previous: mark) == nil)
        #expect(capture(&progress, seconds: 36, done: true, finished: true, previous: mark) == nil)
        #expect(capture(&progress, seconds: 6, previous: mark)?.resume == 6)
        progress.begin(thirdEpisode)
        #expect(capture(&progress, seconds: 6, previous: mark, token: thirdEpisode)?.episode == 3)
    }

    @Test func switchingAndClosingPersistTheCorrectEpisodeDespiteLateWrites() async throws {
        let root = URL.temporaryDirectory.appending(
            path: "PlaybackCheckpoint-" + UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "history.json")
        let disk = LibraryDisk(file: file)
        let show = Show.personal(title: "临时媒体", count: 4)
        var library = MediaLibrary()
        var progress = started()
        let first = try #require(capture(&progress))
        library.edit(show) { $0.record(first) }
        try await disk.save(library, revision: 1)
        let old = library
        let moved = try #require(capture(&progress, seconds: 21, previous: first))
        library.edit(show) { $0.record(moved) }
        progress.begin(thirdEpisode)
        let third = try #require(capture(&progress, seconds: 7, token: thirdEpisode))
        library.edit(show) { $0.record(third) }
        try await disk.save(library, revision: 3)
        try await disk.save(old, revision: 2)
        let fresh = try #require(LibraryDisk.load(file).entries[show.id])
        #expect(fresh.progress[1]?.resume == 21)
        #expect(fresh.progress[2] == nil)
        #expect(fresh.progress[3]?.resume == 7)
    }
}
