import XCTest

extension XCUIApplication {
    /// A fresh scenario shouldn't rotate the app left behind by the previous
    /// one. Waiting for that process's animation can cost a full XCTest timeout.
    @MainActor func launchInPortrait() {
        if XCUIDevice.shared.orientation != .portrait {
            if state != .notRunning { terminate() }
            XCUIDevice.shared.orientation = .portrait
        }
        launch()
    }

    @MainActor func elapsedPlaybackSeconds(file: StaticString = #filePath, line: UInt = #line) throws -> Int {
        let value = try XCTUnwrap(staticTexts["elapsedTime"].firstMatch.value as? String, file: file, line: line)
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        XCTAssertTrue((2...3).contains(parts.count), "无法读取播放位置 \(value)", file: file, line: line)
        return try parts.reduce(0) { result, part in
            let seconds = try XCTUnwrap(Int(part), file: file, line: line)
            return result * 60 + seconds
        }
    }

    /// These scenarios start an autoplaying video. A center double-tap pauses
    /// both with the bottom controls showing and after they have faded away.
    @MainActor func pauseAutoplayingVideo(timeout: Double = 24, file: StaticString = #filePath, line: UInt = #line)
    {
        let surface = descendants(matching: .any)["videoGestures"].firstMatch
        XCTAssertTrue(surface.waitForExistence(timeout: timeout), file: file, line: line)
        // The player can enter the accessibility tree while the full-screen
        // transition is still running. Wait for a nonzero playback position
        // if the time label is visible. A hidden bar doesn't block this gesture.
        if staticTexts["elapsedTime"].firstMatch.exists {
            let started = staticTexts.matching(
                NSPredicate(
                    format: "identifier == %@ AND value != %@",
                    "elapsedTime", "0:00")
            ).firstMatch
            _ = started.waitForExistence(timeout: 4)
        }
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        let paused = buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "playPause", "播放"))
            .firstMatch
        XCTAssertTrue(paused.waitForExistence(timeout: 10), "预期双击中央后暂停并显示播放按钮", file: file, line: line)
    }
}
