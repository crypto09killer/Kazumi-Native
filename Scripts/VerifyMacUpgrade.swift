// Compile once against each Debug dylib. Never start an application or open a user's container.
import Foundation
import KazumiCore
@testable import Kazumi

@main @MainActor
struct VerifyMacUpgrade {
    static func require(_ condition: Bool, _ message: String) throws {
        guard condition else { throw MediaError.message(message) }
    }

    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 5, args[1] == "--verify-mac-playback", LocalFiles.verifyingPlayback,
            LocalFiles.root.lastPathComponent.hasPrefix("KazumiUnit-"),
            ["seed", "upgrade", "rollback"].contains(args[2])
        else { throw MediaError.message("升级检查须在本次测试的临时目录中运行") }
        let phase = args[2]
        let work = URL(filePath: args[3], directoryHint: .isDirectory)
        let movie = URL(filePath: args[4])
        let input = work.appending(path: phase == "rollback" ? "updated" : "previous")
        let output = work.appending(path: phase == "seed" ? "previous" : "updated")
        let backup = work.appending(path: "portable.json")
        let suite = "KazumiUpgrade-" + UUID().uuidString
        let manager = FileManager.default
        let root = LocalFiles.root
        guard let defaults = UserDefaults(suiteName: suite), !manager.fileExists(atPath: root.path)
        else { throw MediaError.message("无法隔离升级检查") }
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? manager.removeItem(at: root)
        }

        func open() -> AppModel {
            let rules = RuleStore(file: root.appending(path: "rules.json"), defaults: defaults)
            let offline = Discovery(cache: nil, observePath: false) { _ in throw URLError(.notConnectedToInternet) }
            return AppModel(
                store: root.appending(path: "test-library.json"), rules: rules,
                transport: PlaybackFixture(), discovery: offline)
        }
        let clean = open()
        try require(
            clean.library.entries.isEmpty && clean.library.history.isEmpty && clean.library.collected.isEmpty,
            "干净资料库包含已有数据")
        try require(
            clean.ruleStore.macRecoveryAllowed && !clean.ruleStore.macPreviewsAllowed,
            "新装默认值不一致")
        let sample = try Data(contentsOf: movie)
        if phase == "seed" {
            let show = Show.personal(title: "暮色湖畔", count: 2)
            try await clean.importFiles([movie, movie], to: show, from: 1)
            clean.edit(show) { item in
                item.shelf = .watching
                item.favorite = true
                item.groups = ["周末"]
                item.record(.init(episode: 2, elapsed: 17, duration: 40))
            }
            clean.ruleStore.macCompareSources = true
            clean.ruleStore.macAutoRecovery = false
            try await clean.flushLibrary()
            try clean.library.export().write(to: backup)
        } else {
            // Restore a copy of the previous isolated container and preferences.
            try manager.copyItem(at: input, to: root)
            let saved = try Data(contentsOf: root.appending(path: "preferences.plist"))
            let values = try PropertyListSerialization.propertyList(from: saved, format: nil)
            guard let dictionary = values as? [String: Any] else { throw MediaError.unexpectedData }
            defaults.setPersistentDomain(dictionary, forName: suite)
        }

        let app = open()
        guard let item = app.library.history.first else { throw MediaError.message("未能重读历史") }
        let expected: Double = phase == "rollback" ? 23 : 17
        try require(
            item.files.count == 2 && item.shelf == .watching && item.favorite && item.groups == ["周末"],
            "媒体库、追番、喜爱或分组改变")
        try require(item.progress[2]?.elapsed == expected && item.nextEpisode == 2, "续播位置改变")
        try require(!app.ruleStore.macRecoveryAllowed && app.ruleStore.macPreviewsAllowed, "播放偏好改变")
        for file in item.files.values {
            guard let url = LocalFiles.location(file) else { throw MediaError.message("无法重读本机视频") }
            try require(try Data(contentsOf: url) == sample, "视频副本内容改变")
        }
        let empty = MediaLibrary()
        let portable = try MediaLibrary.importBackup(Data(contentsOf: backup))
        let plan = try LibraryComparison(local: empty, incoming: portable)
        let restored = try plan.resolving(current: empty, preferRemote: [])
        let record = restored.entries[item.id]
        try require(
            record?.shelf == .watching && record?.favorite == true && record?.groups == ["周末"]
                && record?.progress[2]?.elapsed == 17 && record?.files.isEmpty == true, "便携备份恢复不完整")
        if phase == "upgrade" {
            app.edit(item.show) { $0.record(.init(episode: 2, elapsed: 23, duration: 40)) }
            try await app.flushLibrary()
        }
        if phase != "rollback" {
            let data = try PropertyListSerialization.data(
                fromPropertyList: defaults.persistentDomain(forName: suite) ?? [:], format: .binary, options: 0)
            try data.write(to: root.appending(path: "preferences.plist"))
            try manager.copyItem(at: root, to: output)
        }
        print("\(phase) 通过。新装默认值、两集本机文件、追番、分组、偏好和便携备份，历史重读 \(expected) 秒。")
    }
}
