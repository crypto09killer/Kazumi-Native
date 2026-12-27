import XCTest

@MainActor
final class CommentUITests: XCTestCase {
    private let app = XCUIApplication()

    private func launch(_ flags: [String]) {
        continueAfterFailure = false
        app.launchArguments =
            [
                "-UITesting", "-TestRunId", UUID().uuidString,
                "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            ] + flags
        app.launchInPortrait()
    }

    private func item(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func tap(_ id: String, timeout: Double = 12) {
        let target = app.buttons[id].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: timeout), "缺少 \(id)")
        target.tap()
    }

    private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 0.75)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testOptionalServiceIsOffUntilConfigured() {
        launch([])
        tap("settings", timeout: 22)
        tap("settingsDanmaku")
        tap("settingsComments")
        XCTAssertTrue(item("commentAppID").waitForExistence(timeout: 10))
        XCTAssertTrue(app.secureTextFields["commentSecret"].firstMatch.exists)
        XCTAssertFalse(app.buttons["verifyComments"].firstMatch.isEnabled)
        capture("CommentService")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(item("settingsComments").waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["settingsDanmaku"].firstMatch.waitForExistence(timeout: 8))
        let service = app.buttons["settingsComments"].firstMatch
        if !service.exists || !service.isHittable {
            app.collectionViews["settingsForm"].firstMatch.swipeUp()
        }
        tap("settingsComments")
        XCTAssertTrue(item("commentAppID").waitForExistence(timeout: 8))
    }

    func testMatchPrivateMovieAndKeepExistingCommentsOnFailure() {
        launch(["-fixtureLibrary", "-fixtureComments", "-rememberText", "YES"])
        tap("openMedia", timeout: 24)
        tap("fixtureLibrary")
        let play = app.buttons["playPause"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 14))
        Thread.sleep(forTimeInterval: 1.0)
        play.tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        tap("playerSubtitles")
        tap("searchComments")
        let field = app.textFields["commentQuery"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 9))
        XCTAssertFalse((field.value as? String ?? "").contains("暮色湖畔"))
        XCTAssertFalse(app.buttons["submitCommentQuery"].firstMatch.isEnabled)
        field.tap()
        field.typeText("Dusk")
        tap("submitCommentQuery")
        XCTAssertTrue(item("commentSeries-28").waitForExistence(timeout: 7))
        capture("CommentMatches")
        tap("commentSeries-27")
        XCTAssertTrue(item("commentEpisode-7414").waitForExistence(timeout: 8))
        capture("CommentEpisodes")
        tap("commentEpisode-7414")
        tap("加载弹幕")
        let toggle = item("visibleComments")
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertTrue(toggle.label.contains("4"))
        capture("CommentLoaded")
        tap("searchComments")
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Dusk")
        tap("submitCommentQuery")
        tap("commentSeries-27")
        tap("commentEpisode-8216")
        tap("替换本集弹幕")
        XCTAssertTrue(app.staticTexts["本集暂时没有可显示的弹幕。"].firstMatch.waitForExistence(timeout: 8))
        tap("好")
        XCUIDevice.shared.orientation = .portrait
    }
}
