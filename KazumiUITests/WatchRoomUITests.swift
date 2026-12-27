import XCTest

@MainActor
final class WatchRoomUITests: XCTestCase {
    func testPrepareRoomWithoutJoining() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-UITesting", "-TestRunId", UUID().uuidString, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        app.launchInPortrait()
        func tap(_ key: String, timeout: TimeInterval = 10) {
            let button = app.buttons[key].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: timeout), "找不到 \(key)")
            button.tap()
        }
        tap("openMedia", timeout: 24)
        tap("sampleMovie")
        let play = app.buttons["playPause"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 14))
        Thread.sleep(forTimeInterval: 0.9)
        play.tap()
        tap("playerOptions")
        let start = app.buttons["watchTogether"].firstMatch
        if !start.isHittable { app.swipeUp() }
        tap("watchTogether")
        let name = app.textFields["roomName"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        let priorName = String(describing: name.value)
        tap("newRoom")
        XCTAssertNotEqual(priorName, String(describing: name.value))
        let join = app.buttons["joinRoom"].firstMatch
        XCTAssertTrue(join.waitForExistence(timeout: 8))
        XCTAssertTrue(join.isEnabled)
        Thread.sleep(forTimeInterval: 0.5)
        let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        capture.name = "WatchRoom"
        capture.lifetime = .keepAlways
        add(capture)
        let address = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "服务器")).firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 8))
        address.tap()
        let host = app.textFields["roomServer"].firstMatch
        XCTAssertTrue(host.waitForExistence(timeout: 6))
        host.tap()
        host.typeText("/invalid\n")
        XCTAssertFalse(join.isEnabled)
        tap("resetServer")
        XCTAssertTrue(join.isEnabled)
        XCTAssertEqual(String(describing: host.value as? String ?? ""), "syncplay.pl")
        // Intentionally leave the form without connecting to a public room.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("closeSheet")
        tap("closePlayer")
        XCTAssertTrue(app.buttons["openMedia"].firstMatch.waitForExistence(timeout: 10))
    }
}
