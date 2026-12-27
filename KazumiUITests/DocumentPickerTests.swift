#if KAZUMI_PICKER_DEMO && targetEnvironment(simulator)
import XCTest

/// Opt-in. Put the demo folder in Files in an isolated simulator. The normal
/// test setup for automatic folder selection is deliberately not used here.
@MainActor final class DocumentPickerTests: XCTestCase {
    private let app = XCUIApplication()

    private func capture(_ tag: String, after delay: Double = 0.7) {
        Thread.sleep(forTimeInterval: delay)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = tag
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tap(_ name: String, timeout: Double = 15) {
        let item = app.buttons[name].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: timeout), "按钮未显示 " + name)
        item.tap()
    }

    private func finder(_ names: [String]) -> XCUIElement? {
        let candidates = app.descendants(matching: .any)
        let rules = names.map { NSPredicate(format: "label BEGINSWITH[c] %@", $0) }
        let query = candidates.matching(NSCompoundPredicate(orPredicateWithSubpredicates: rules))
        return query.allElementsBoundByIndex.first { $0.isHittable }
    }

    private func openFolder(_ folder: XCUIElement) {
        // In icon view the cell includes two rows of text and unused space.
        // Touch the folder image, keeping list-view taps centered.
        let height = folder.frame.height
        folder.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: height > 100 ? 0.26 : 0.5)).tap()
    }

    private func chooseExample() {
        var browsed = false
        var enteredLocalStorage = false
        var tappedFolder = false
        let deadline = ContinuousClock.now.advanced(by: .seconds(70))
        while ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.8)
            // Some Files layouts show a title as a button, others omit the title.
            // Confirm only if the two expected episodes are actually in this directory.
            let first = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "暮色湖畔 01 · 归鸟")).firstMatch
            let second = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "暮色湖畔 02 · 末班车")).firstMatch
            if first.exists && second.exists {
                let confirm = app.buttons.matching(NSPredicate(format: "label IN %@", ["打开", "Open"])).firstMatch
                if confirm.waitForExistence(timeout: 6), confirm.isEnabled {
                    capture("DemoPicker")
                    confirm.tap()
                    return
                }
                break
            }
            if tappedFolder { continue }
            let folder = app.cells.matching(NSPredicate(format: "label MATCHES %@", "^暮色湖畔([,，].*)?$"))
            if let season = folder.allElementsBoundByIndex.first(where: { $0.isHittable }) {
                openFolder(season)
                tappedFolder = true
                continue
            }
            if !enteredLocalStorage,
                let local = finder([
                    "我的iPhone", "我的iPad", "我的 iPhone", "我的 iPad", "在我的iPhone", "在我的iPad",
                    "在我的 iPhone", "在我的 iPad", "On My iPhone", "On My iPad",
                ])
            {
                if !local.isSelected { local.tap() }
                enteredLocalStorage = true
                continue
            }
            if !enteredLocalStorage && !browsed, let browse = finder(["浏览", "Browse"]) {
                browsed = true
                browse.tap()
            }
        }
        capture("PickerNeedsAttention")
        XCTFail("请先将演示包的暮色湖畔文件夹放在独立模拟器的本地“文件”根目录。")
    }

    // Use the same horizontal scrub as a viewer. On both 40-second movies,
    // a full-width gesture spans 30 seconds. Confirm the actual paused time.
    private func seekToDemoCue(at second: Int) throws {
        let current = try app.elapsedPlaybackSeconds()
        let distance = CGFloat(second - current) / 30
        let origin = CGVector(dx: distance >= 0 ? 0.18 : 0.82, dy: 0.5)
        let destination = CGVector(dx: origin.dx + distance, dy: origin.dy)
        let start = app.coordinate(withNormalizedOffset: origin)
        let end = app.coordinate(withNormalizedOffset: destination)
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.65)
        let elapsed = try app.elapsedPlaybackSeconds()
        print("Demo target \(second), elapsed \(elapsed)")
        XCTAssertEqual(elapsed, second, accuracy: 1)
    }

    func testOpenSeasonFromFiles() throws {
        continueAfterFailure = false
        app.launchArguments = [
            "-UITesting", "-TestRunId", UUID().uuidString, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-preferredAudio", "ja", "-preferredSubtitles", "off", "-rememberText", "YES",
        ]
        app.launchInPortrait()
        tap("openMedia", timeout: 30)
        tap("chooseFolder")
        Thread.sleep(forTimeInterval: 1.6)
        chooseExample()
        let first = app.buttons["folderVideo-暮色湖畔 01 · 归鸟.mp4"].firstMatch
        let second = app.buttons["folderVideo-暮色湖畔 02 · 末班车.mkv"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 25))
        XCTAssertTrue(first.isSelected && second.isSelected)
        let srt = app.buttons["folderTrack-暮色湖畔 01 · 归鸟.mp4"].firstMatch
        XCTAssertEqual(srt.value as? String, "暮色湖畔 01 · 归鸟.zh-Hans.srt")
        capture("DemoFolder")
        tap("folderPlay")
        app.pauseAutoplayingVideo(timeout: 75)
        try seekToDemoCue(at: 19)
        let caption = app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "externalCaption", "通往家")
        ).firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 10))
        capture("DemoFirst")
        tap("playerEpisodes")
        let next = app.buttons["switchEpisode-2"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 14))
        XCTAssertTrue(next.label.contains("末班车"))
        XCTAssertTrue(app.buttons["switchEpisode-1"].firstMatch.label.contains("归鸟"))
        capture("DemoQueue", after: 1.8)
        next.tap()
        let changed = app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "playingChapter", "第 2 集")
        ).firstMatch
        XCTAssertTrue(changed.waitForExistence(timeout: 20))
        app.pauseAutoplayingVideo()
        tap("playerSubtitles")
        tap("subtitleTrack-0")
        let english = app.buttons["audioTrack-1"].firstMatch
        XCTAssertTrue(english.waitForExistence(timeout: 12))
        english.tap()
        XCTAssertTrue(english.isSelected)
        capture("DemoLanguages")
        XCTAssertTrue(app.buttons["subtitleTrack-0"].firstMatch.isSelected)
        tap("closeSheet")
        try seekToDemoCue(at: 16)
        capture("DemoSecond", after: 1.4)
        tap("closePlayer")
        let recent = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'continue-'")).firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 15))
        app.terminate()
        app.launch()
        XCTAssertTrue(recent.waitForExistence(timeout: 25))
        capture("DemoResume", after: 2)
        recent.tap()
        app.pauseAutoplayingVideo()
        let elapsed = app.staticTexts["elapsedTime"].firstMatch.value as? String
        XCTAssertGreaterThanOrEqual(Int(elapsed?.split(separator: ":").last ?? "") ?? 0, 14)
        XCTAssertTrue(changed.exists)
        tap("closePlayer")
    }
}
#endif
