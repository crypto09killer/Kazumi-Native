import XCTest

@MainActor
final class SourceFlowTests: XCTestCase {
    func testChooseFirstSourceAndReturnWithoutLosingTheEpisode() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-UITesting", "-fixtureCatalog", "-fixtureSources", "-TestRunId", UUID().uuidString,
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        app.launchInPortrait()
        func tap(_ name: String, timeout: Double = 10) {
            let item = app.buttons[name].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: timeout), "找不到 \(name)")
            item.tap()
        }
        func picture(_ name: String) {
            Thread.sleep(forTimeInterval: 0.7)
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        XCTAssertTrue(app.buttons["browseSourceCatalog"].firstMatch.waitForExistence(timeout: 25))
        XCTAssertTrue(app.buttons["linkOwnMedia"].firstMatch.exists)
        XCTAssertFalse(app.buttons["searchAllSources"].firstMatch.exists)
        picture("SourceSetup")
        tap("browseSourceCatalog")
        tap("catalogInstallAll")
        tap("确认安装")
        let back = app.buttons["catalogReturnToSource"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 16))
        picture("SourceInstalled")
        back.tap()
        XCTAssertTrue(app.buttons["searchAllSources"].firstMatch.waitForExistence(timeout: 10))
        picture("SourceChoices")
        tap("searchAllSources")
        let match = app.buttons["暮色湖畔"].firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["retrySourceSearch"].firstMatch.exists)
        picture("SourceMatches")
        tap("retrySourceSearch")
        XCTAssertTrue(match.exists)
        match.tap()
        XCTAssertTrue(app.buttons["playMatchedEpisode"].firstMatch.waitForExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(match.waitForExistence(timeout: 7))
        match.tap()
        tap("playMatchedEpisode")
        let play = app.buttons["playPause"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 14))
        Thread.sleep(forTimeInterval: 0.9)
        if play.label == "暂停" { play.tap() }
        XCTAssertTrue(app.staticTexts["playingChapter"].firstMatch.label.contains("第 1 集"))
        tap("closePlayer")
        XCTAssertTrue(app.buttons["openMedia"].firstMatch.waitForExistence(timeout: 10))
    }
}
