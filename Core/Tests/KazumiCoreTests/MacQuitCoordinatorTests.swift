#if os(macOS)
import Foundation
import Testing
@testable import KazumiCore

@Suite struct MacQuitCoordinatorTests {
    @Test @MainActor func duplicateQuitFailureCancelAndRetryUseOneReplyPerAttempt() async throws {
        let quit = MacQuitCoordinator()
        let root = URL.temporaryDirectory.appending(
            path: "MacQuit-" + UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let blocker = root.appending(path: "folder")
        let data = Data("保留此文件".utf8)
        try data.write(to: blocker)
        let file = blocker.appending(path: "library.json")
        let disk = LibraryDisk(file: file)
        let show = Show.personal(title: "退出重试")
        var attempts = 0
        var failures = 0
        var response: [Bool] = []
        func request(_ seconds: Double) async {
            await withCheckedContinuation { (finished: CheckedContinuation<Void, Never>) in
                quit.request {
                    attempts += 1
                    var state = MediaLibrary()
                    state.edit(show) { $0.record(PlaybackMark(episode: 1, elapsed: seconds, duration: 40)) }
                    try await disk.save(state, revision: attempts)
                } quitOnFailure: { _ in
                    failures += 1
                    return false
                } reply: { success in
                    response.append(success)
                    finished.resume()
                }
                #expect(quit.pending)
                quit.request {
                    Issue.record("Second quit ran while a write was pending")
                } quitOnFailure: { _ in
                    true
                } reply: { _ in
                    Issue.record("Duplicate reply")
                }
            }
        }
        await request(8)
        #expect(response == [false])
        #expect(!quit.pending && failures == 1)
        #expect(try Data(contentsOf: blocker) == data)
        try FileManager.default.moveItem(at: blocker, to: root.appending(path: "retained"))
        await request(23)
        #expect(!quit.pending && response == [false, true])
        #expect(attempts == 2 && failures == 1)
        #expect(try LibraryDisk.load(file).entries[show.id]?.progress[1]?.resume == 23)
    }

    @Test @MainActor func explicitQuitAfterFailureIsHonored() async {
        let quit = MacQuitCoordinator()
        let accepted = await withCheckedContinuation { reply in
            quit.request {
                throw CocoaError(.fileWriteUnknown)
            } quitOnFailure: { _ in
                true
            } reply: {
                reply.resume(returning: $0)
            }
        }
        #expect(accepted && !quit.pending)
    }
}
#endif
