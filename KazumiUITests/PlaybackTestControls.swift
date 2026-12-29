import XCTest

/// Parse the complete m:ss or h:mm:ss clock. During buffering the app can display "--:--".
func playbackSeconds(_ display: String) -> Int? {
    let parts = display.split(separator: ":", omittingEmptySubsequences: false)
    guard (2...3).contains(parts.count) else { return nil }
    var total = 0
    for (index, field) in parts.enumerated() {
        guard (1...6).contains(field.count), field.allSatisfy({ $0.isASCII && $0.isNumber }),
            let number = Int(field), index == 0 || (field.count == 2 && number < 60),
            parts.count == 3 || number < 60
        else { return nil }
        total = total * 60 + number
    }
    return total
}

final class PlaybackTimeTests: XCTestCase {
    func testElapsedTimeIncludesMinutesAndHours() {
        XCTAssertEqual(playbackSeconds("0:12"), 12)
        XCTAssertEqual(playbackSeconds("1:05"), 65)
        XCTAssertEqual(playbackSeconds("59:59"), 3599)
        XCTAssertEqual(playbackSeconds("1:02:03"), 3723)
        for invalid in ["--:--", "05", "1:60", "1::00", "-1:05", "0:xx", "1:00:00:00"] {
            XCTAssertNil(playbackSeconds(invalid))
        }
    }
}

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
        return try XCTUnwrap(playbackSeconds(value), "无法读取播放位置 \(value)", file: file, line: line)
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
