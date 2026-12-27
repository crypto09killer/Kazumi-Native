import XCTest

@MainActor final class FolderUITests: XCTestCase {
    private let app = XCUIApplication()

    private func tap(_ identifier: String, timeout: Double = 10) {
        let item = app.buttons[identifier].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: timeout), "找不到 \(identifier)")
        item.tap()
    }

    private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testKeepNumbersAcrossGap() {
        continueAfterFailure = false
        app.launchArguments = [
            "-UITesting", "-TestRunId", UUID().uuidString, "-fixtureFolder",
            "-rememberText", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        app.launchInPortrait()
        tap("openMedia", timeout: 25)
        tap("chooseFolder")
        let keep = app.switches["folderKeepNumbers"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 14))
        XCTAssertEqual(keep.value as? String, "0")
        XCTAssertTrue(keep.isHittable)
        let control = keep.switches.firstMatch
        if control.exists {
            control.tap()
        } else {
            keep.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -38, dy: 0))
                .tap()
        }
        let enabled = app.switches.matching(
            NSPredicate(format: "identifier == %@ AND value == %@", "folderKeepNumbers", "1")
        ).firstMatch
        XCTAssertTrue(enabled.waitForExistence(timeout: 6))
        let summary = app.staticTexts["folderOrderSummary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("第 3–9 集"), summary.label)
        let row = app.buttons["folderVideo-暮色湖畔 10.mp4"].firstMatch
        let play = app.buttons["folderPlay"].firstMatch
        if !row.isHittable || row.frame.maxY > play.frame.minY - 6 { summary.swipeUp() }
        XCTAssertLessThan(row.frame.maxY, play.frame.minY)
        capture("FolderNumbers")
        XCTAssertTrue(row.label.contains("第 10 集"), row.label)
        tap("folderPlay")
        app.pauseAutoplayingVideo()
        let episodes = app.buttons["playerEpisodes"].firstMatch
        XCTAssertTrue(episodes.waitForExistence(timeout: 18))
        episodes.tap()
        XCTAssertTrue(app.buttons["switchEpisode-10"].firstMatch.waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["switchEpisode-3"].firstMatch.exists)
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        XCTAssertTrue(app.buttons["switchEpisode-1"].firstMatch.isSelected)
        XCTAssertTrue(app.staticTexts["episodeGap-3"].firstMatch.waitForExistence(timeout: 5))
        capture("FolderNumbersResult")
    }

    func testInspectFolderChooseOneLanguageAndPlayBothEpisodes() {
        continueAfterFailure = false
        app.launchArguments = [
            "-UITesting", "-TestRunId", UUID().uuidString, "-fixtureFolder",
            "-rememberText", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        app.launchInPortrait()
        tap("openMedia", timeout: 23)
        capture("OpenMedia")
        tap("chooseFolder")
        let first = app.buttons["folderVideo-暮色湖畔 1.mp4"].firstMatch
        let second = app.buttons["folderVideo-暮色湖畔 2.mp4"].firstMatch
        let last = app.buttons["folderVideo-暮色湖畔 10.mp4"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 12))
        XCTAssertTrue(second.waitForExistence(timeout: 6))
        XCTAssertTrue(last.waitForExistence(timeout: 6))
        XCTAssertLessThan(first.frame.midY, second.frame.midY)
        XCTAssertLessThan(second.frame.midY, last.frame.midY)
        XCTAssertTrue(first.isSelected)
        tap("folderSelectAll")
        XCTAssertFalse(app.buttons["folderPlay"].firstMatch.isEnabled)
        tap("folderSelectAll")
        if !last.isHittable { app.swipeUp() }
        last.tap()
        XCTAssertFalse(last.isSelected)
        let options = app.buttons["folderTrack-暮色湖畔 1.mp4"].firstMatch
        XCTAssertEqual(options.value as? String, "未选择")
        options.tap()
        capture("FolderLanguages")
        tap("暮色湖畔 1.zh-Hans.srt")
        XCTAssertEqual(options.value as? String, "暮色湖畔 1.zh-Hans.srt")
        capture("FolderReview")
        tap("folderPlay")
        let caption = app.staticTexts["externalCaption"].firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 16))
        XCTAssertTrue(caption.label.contains("暮色渐浓"))
        let play = app.buttons["playPause"].firstMatch
        if play.exists && play.label == "暂停" { play.tap() }
        capture("FolderCaption")
        tap("playerEpisodes")
        XCTAssertTrue(app.buttons["switchEpisode-2"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["switchEpisode-3"].firstMatch.exists)
        tap("switchEpisode-2")
        let next = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "群山的倒影")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        XCTAssertFalse(caption.label.contains("暮色渐浓"))
    }

    func testClearCacheAndResumeWithCaptions() {
        continueAfterFailure = false
        app.launchArguments = [
            "-UITesting", "-TestRunId", UUID().uuidString, "-fixtureFolder",
            "-rememberText", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        app.launchInPortrait()
        tap("openMedia", timeout: 30)
        tap("chooseFolder")
        let track = app.buttons["folderTrack-暮色湖畔 1.mp4"].firstMatch
        XCTAssertTrue(track.waitForExistence(timeout: 15))
        if !track.isHittable { app.swipeUp() }
        track.tap()
        tap("暮色湖畔 1.zh-Hans.srt")
        tap("folderPlay")
        app.pauseAutoplayingVideo()
        let caption = app.staticTexts["externalCaption"].firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 14))
        app.sliders["timeline"].firstMatch.adjust(toNormalizedSliderPosition: 0.4)
        tap("playerEpisodes")
        let current = app.buttons["switchEpisode-1"].firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 14))
        Thread.sleep(forTimeInterval: 1.4)
        current.tap()
        tap("closePlayer")
        let resume = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'continue-'")).firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        tap("settings")
        let network = app.buttons["settingsNetwork"].firstMatch
        if !network.isHittable { app.swipeUp() }
        tap("settingsNetwork")
        let size = app.descendants(matching: .any)["cachedThumbnails"].firstMatch
        XCTAssertTrue(size.waitForExistence(timeout: 15))
        XCTAssertNotNil(size.value)
        XCTAssertNotEqual(size.value as? String, "0 KB")
        XCTAssertNotEqual(size.value as? String, "无法读取")
        let clear = app.buttons["clearCache"].firstMatch
        if !clear.isHittable { app.swipeUp() }
        capture("CacheUsage")
        clear.tap()
        let confirm = app.buttons["confirmClearCache"].firstMatch
        if confirm.waitForExistence(timeout: 3) { confirm.tap() } else { tap("清除") }
        let zero = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == %@ AND value == %@", "cachedThumbnails", "0 KB")
        ).firstMatch
        XCTAssertTrue(zero.waitForExistence(timeout: 15))
        capture("CacheCleared")
        app.terminate()
        app.launch()
        XCTAssertTrue(resume.waitForExistence(timeout: 22))
        resume.tap()
        app.pauseAutoplayingVideo()
        XCTAssertTrue(caption.waitForExistence(timeout: 15))
        XCTAssertTrue(caption.label.contains("暮色渐浓"))
        let position = app.staticTexts["elapsedTime"].firstMatch.value as? String
        XCTAssertGreaterThanOrEqual(Int(position?.split(separator: ":").last ?? "") ?? 0, 12)
        tap("closePlayer")
    }
}
