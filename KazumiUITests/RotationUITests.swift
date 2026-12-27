import UIKit
import XCTest

@MainActor final class RotationUITests: XCTestCase {
    private let app = XCUIApplication()
    private func tap(_ name: String, _ seconds: Double = 10) {
        let item = app.buttons[name].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: seconds), name)
        item.tap()
    }
    private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 0.75)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testRotateWithControlsKeepPausedAndRestoreOnlyOnPhone() {
        continueAfterFailure = false
        app.launchArguments = [
            "-UITesting", "-TestRunId", UUID().uuidString,
            "-fixtureLibrary", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        app.launchInPortrait()
        tap("openMedia", 23)
        tap("fixtureLibrary")
        let play = app.buttons["playPause"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1.1)
        if play.label == "暂停" { play.tap() }
        let rotate = app.buttons["rotatePlayer"].firstMatch
        let timeline = app.sliders["timeline"].firstMatch
        timeline.adjust(toNormalizedSliderPosition: 0.43)
        XCTAssertEqual(play.label, "播放")
        let position = app.staticTexts["elapsedTime"].firstMatch.value as? String
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertFalse(rotate.exists)
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(app.buttons["下一集"].firstMatch.waitForExistence(timeout: 9))
            XCTAssertFalse(rotate.exists)
            XCTAssertEqual(play.label, "播放")
            XCTAssertEqual(app.staticTexts["elapsedTime"].firstMatch.value as? String, position)
            capture("RotateLandscape")
            tap("closePlayer")
            XCTAssertTrue(app.buttons["openMedia"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertGreaterThan(app.frame.width, app.frame.height)
            XCUIDevice.shared.orientation = .portrait
            return
        }
        XCTAssertTrue(rotate.isHittable)
        XCTAssertEqual(rotate.label, "切换到横屏")
        capture("RotatePortrait")
        rotate.tap()
        XCTAssertTrue(app.buttons["下一集"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(rotate.label, "切换到竖屏")
        XCTAssertEqual(play.label, "播放")
        XCTAssertEqual(app.staticTexts["elapsedTime"].firstMatch.value as? String, position)
        capture("RotateLandscape")
        rotate.tap()
        XCTAssertTrue(app.buttons["下一集"].firstMatch.waitForNonExistence(timeout: 8))
        XCTAssertEqual(rotate.label, "切换到横屏")
        XCTAssertEqual(play.label, "播放")
        rotate.tap()
        XCTAssertTrue(app.buttons["下一集"].firstMatch.waitForExistence(timeout: 10))
        tap("closePlayer")
        XCTAssertTrue(app.buttons["openMedia"].firstMatch.waitForExistence(timeout: 10))
        let until = Date().addingTimeInterval(8)
        while Date() < until && app.frame.width > app.frame.height { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertLessThan(app.frame.width, app.frame.height)
    }
}
