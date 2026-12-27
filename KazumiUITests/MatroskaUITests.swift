import XCTest

@MainActor final class MatroskaUITests: XCTestCase {
    private let app = XCUIApplication()
    private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 0.65)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
    private func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    private func tap(_ id: String, timeout: Double = 10) {
        let item = button(id)
        XCTAssertTrue(item.waitForExistence(timeout: timeout), id)
        item.tap()
    }

    func testImportNativeTracksSwitchLanguageAndResume() {
        continueAfterFailure = false
        let key = UUID().uuidString
        let flags = [
            "-UITesting", "-TestRunId", key, "-preferredAudio", "ja", "-preferredSubtitles", "off",
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        app.launchArguments = flags + ["-fixtureMatroska"]
        app.launchInPortrait()
        // Creating the source requires system encoding and an AVAssetReader pass.
        // This is separate from the import action under test.
        XCTAssertTrue(app.textFields["incomingName"].firstMatch.waitForExistence(timeout: 150), "生成 MKV 测试输入超时")
        XCTAssertTrue(app.staticTexts["暮色湖畔.mkv"].firstMatch.exists)
        capture("MatroskaImport")
        tap("importAndPlay")
        let play = button("playPause")
        guard play.waitForExistence(timeout: 75) else {
            capture("MatroskaFailed")
            XCTFail(app.alerts.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " "))
            return
        }
        Thread.sleep(forTimeInterval: 1.1)
        if play.label == "暂停" { play.tap() }
        tap("playerSubtitles")
        let chinese = button("subtitleTrack-0")
        XCTAssertTrue(chinese.waitForExistence(timeout: 8))
        XCTAssertTrue(["中文", "汉语", "Chinese"].contains { chinese.label.contains($0) })
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        chinese.tap()
        XCTAssertTrue(chinese.isSelected)
        tap("closeSheet")
        let slider = app.sliders["timeline"].firstMatch
        slider.adjust(toNormalizedSliderPosition: 0.14)
        capture("MatroskaCaptions")
        tap("playerSubtitles")
        let english = button("audioTrack-1")
        XCTAssertTrue(english.waitForExistence(timeout: 8))
        XCTAssertTrue(english.isHittable)
        XCTAssertTrue(english.label.contains("英") || english.label.contains("English"))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        capture("MatroskaAudio")
        english.tap()
        XCTAssertTrue(english.isSelected)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        tap("closeSheet")
        slider.adjust(toNormalizedSliderPosition: 0.52)
        Thread.sleep(forTimeInterval: 0.9)
        tap("closePlayer")
        let resume = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "continue-")).firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 12))
        app.terminate()
        app.launchArguments = flags
        app.launch()
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        resume.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 13))
        Thread.sleep(forTimeInterval: 1.2)
        if play.label == "暂停" { play.tap() }
        let elapsed = app.staticTexts["elapsedTime"].firstMatch.value as? String
        XCTAssertGreaterThanOrEqual(Int(elapsed?.split(separator: ":").last ?? "") ?? 0, 14)
        XCTAssertTrue(app.staticTexts["playingChapter"].firstMatch.label.contains("mkv"))
    }
}
