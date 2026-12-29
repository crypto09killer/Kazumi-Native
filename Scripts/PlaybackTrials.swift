// Standalone entry point. Link only the Debug library, never the application or an XCTest host.
import Foundation
@testable import Kazumi

@main @MainActor enum PlaybackTrials {
    static func main() async {
        let arguments = CommandLine.arguments
        do {
            guard arguments.count == 6, LocalFiles.verifyingPlayback, LocalFiles.hostsUnitTests,
                LocalFiles.root.deletingLastPathComponent().standardizedFileURL
                    == URL.temporaryDirectory.standardizedFileURL,
                LocalFiles.root.lastPathComponent.hasPrefix("KazumiUnit-"),
                UserDefaults.kazumi !== UserDefaults.standard,
                let port = UInt16(arguments[3]), let count = Int(arguments[4]),
                ["quick", "stream", "all"].contains(arguments[5])
            else { throw PlaybackProbeFailure("需要隔离的播放检查环境") }
            let sample = URL(fileURLWithPath: arguments[2])
            defer {
                try? FileManager.default.removeItem(at: LocalFiles.root)
                let id = Bundle.main.bundleIdentifier ?? "app.kazuminative.viewer"
                UserDefaults.kazumi.removePersistentDomain(
                    forName: id + ".tests." + LocalFiles.root.lastPathComponent)
            }
            if arguments[5] != "stream" {
                let lab = try PlaybackLab(sample: sample)
                do {
                    let session = lab.start(lab.playlist())
                    defer { session.stop() }
                    try await MacScrubCheck.verify(session)
                    try PlaybackLab.check(
                        lab.app.library.entries[lab.show.id]?.progress[1]?.elapsed == 6,
                        "取消拖动覆盖了原进度")
                    print("KAZUMI_RACE cancelledDrag=passed")
                }
                try await lab.exerciseRaces()
                try await lab.controlledDeadlines()
                try await lab.switchThirty()
                try await lab.clean()
            }
            if arguments[5] != "quick" {
                try await PlaybackLab.streamTrials(sample: sample, port: port, count: count)
            }
            print("KAZUMI_PROBE passed")
        } catch {
            print("KAZUMI_PROBE failed", (error as? PlaybackProbeFailure)?.label ?? "测试环境或系统框架失败")
            exit(1)
        }
    }
}
