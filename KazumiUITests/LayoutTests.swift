import UIKit
import XCTest

@MainActor
final class LayoutTests: XCTestCase {
    private func open(_ arguments: [String]) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-UITesting", "-TestRunId", UUID().uuidString, "-AppleLanguages", "(zh-Hans)",
                "-AppleLocale", "zh_CN",
            ] + arguments
        app.launchInPortrait()
        return app
    }
    private func tab(_ title: String, in app: XCUIApplication) {
        let tab = app.tabBars.buttons[title].firstMatch
        if tab.exists {
            tab.tap()
        } else if app.cells[title].firstMatch.exists {
            app.cells[title].firstMatch.tap()
        } else {
            app.buttons[title].firstMatch.tap()
        }
    }
    private func capture(_ name: String, delay: Double = 0.7) {
        Thread.sleep(forTimeInterval: delay)
        let photo = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        photo.name = name
        photo.lifetime = .keepAlways
        add(photo)
    }
    private func checkScreens(_ app: XCUIApplication, group: String) {
        let hero = app.buttons["heroPlay"].firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 32))
        capture(group + "Home", delay: 2.6)
        let artwork = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "hero-")).firstMatch
        XCTAssertTrue(artwork.waitForExistence(timeout: 7))
        artwork.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.18)).tap()
        let primary = app.buttons["playPrimary"].firstMatch
        XCTAssertTrue(primary.waitForExistence(timeout: 12))
        capture(group + "Detail", delay: 2.8)
        tab("媒体库", in: app)
        XCTAssertTrue(app.buttons["history"].firstMatch.waitForExistence(timeout: 9))
        capture(group + "Library")
        tab("时间表", in: app)
        XCTAssertTrue(app.buttons["scheduleReminders"].firstMatch.waitForExistence(timeout: 9))
        capture(group + "Schedule")
        tab("搜索", in: app)
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 9))
        capture(group + "Search", delay: 1.4)
    }

    func testLargestAccessibilitySize() {
        let app = open(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        checkScreens(app, group: "Large")
    }

    func testLargePlayer() {
        let app = open(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let link = app.buttons["openMedia"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 22))
        link.tap()
        let movie = app.buttons["sampleMovie"].firstMatch
        XCTAssertTrue(app.buttons["chooseFile"].firstMatch.waitForExistence(timeout: 10))
        capture("LargeOpen")
        for _ in 0..<5 {
            if movie.exists && movie.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(movie.waitForExistence(timeout: 8))
        movie.tap()
        let pause = app.buttons["playPause"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 13))
        Thread.sleep(forTimeInterval: 1.2)
        if pause.label == "暂停" { pause.tap() }
        capture("LargePlayer")
        XCTAssertTrue(app.buttons["forward"].firstMatch.isHittable)
        XCTAssertTrue(app.sliders["timeline"].firstMatch.isHittable)
        XCUIDevice.shared.orientation = .landscapeLeft
        capture("LargePlayerWide", delay: 1)
        XCTAssertTrue(app.buttons["playerOptions"].firstMatch.isHittable)
        XCTAssertTrue(app.buttons["closePlayer"].firstMatch.isHittable)
        app.buttons["closePlayer"].firstMatch.tap()
        XCUIDevice.shared.orientation = .portrait
    }

    private func openLargeImport() -> XCUIApplication {
        let app = open([
            "-fixtureFolder", "-rememberText", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
        let link = app.buttons["openMedia"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 30))
        link.tap()
        let folder = app.buttons["chooseFolder"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 14))
        if !folder.isHittable { app.swipeUp() }
        folder.tap()
        let play = app.buttons["folderPlay"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        return app
    }

    func testLargeImportRotation() {
        let app = openLargeImport()
        let play = app.buttons["folderPlay"].firstMatch
        let save = app.buttons["folderSave"].firstMatch
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        capture("FolderLargeWide", delay: 1.1)
        let wide = app.windows.firstMatch.frame
        XCTAssertGreaterThan(wide.width, wide.height)
        XCTAssertTrue(wide.contains(play.frame) && wide.contains(save.frame))
        XCTAssertTrue(play.isHittable && save.isHittable)
        XCUIDevice.shared.orientation = .portrait
        for _ in 0..<30 {
            let bounds = app.windows.firstMatch.frame
            if bounds.height > bounds.width, bounds.contains(play.frame), play.isHittable { break }
            Thread.sleep(forTimeInterval: 0.16)
        }
        let tall = app.windows.firstMatch.frame
        XCTAssertGreaterThan(tall.height, tall.width)
        XCTAssertTrue(tall.contains(play.frame) && tall.contains(save.frame))
        XCTAssertTrue(play.isHittable && save.isHittable)
    }

    func testLargeImportAndEpisodeList() {
        let app = openLargeImport()
        let play = app.buttons["folderPlay"].firstMatch
        let save = app.buttons["folderSave"].firstMatch
        capture("FolderLarge")
        XCTAssertTrue(play.isHittable && save.isHittable)
        play.tap()
        app.pauseAutoplayingVideo()
        app.buttons["playerEpisodes"].firstMatch.tap()
        let second = app.buttons["switchEpisode-2"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        capture("EpisodeQueueLarge")
        XCTAssertTrue(second.isHittable)
        second.tap()
        XCTAssertTrue(app.buttons["closePlayer"].firstMatch.waitForExistence(timeout: 15))
    }

    private func inNarrowWindow(_ app: XCUIApplication, check: () -> Void) throws {
        let window = app.windows.firstMatch
        let original = window.frame
        guard original.width > 620 else { throw XCTSkip("当前场景已经处于紧凑宽度") }
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
            .withOffset(CGVector(dx: -8, dy: -8))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: 379, dy: original.height - 64))
        corner.press(forDuration: 0.25, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.45)
        Thread.sleep(forTimeInterval: 1.3)
        let compact = window.frame
        print("Kazumi window \(original) resized to \(compact)")
        try XCTSkipUnless(compact.width < original.width - 100, "此模拟器未启用窗口调节")
        check()
        let grip = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
            .withOffset(CGVector(dx: -8, dy: -8))
        let full = window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: original.maxX - compact.minX - 2, dy: original.maxY - compact.minY - 2))
        grip.press(forDuration: 0.25, thenDragTo: full, withVelocity: .slow, thenHoldForDuration: 0.45)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(window.frame.width, original.width, accuracy: 1)
    }

    func testImportSurvivesTabletWindowResize() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "仅平板验证调整窗口")
        let app = open(["-fixtureFolder", "-rememberText", "YES"])
        let link = app.buttons["openMedia"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 30))
        link.tap()
        app.buttons["chooseFolder"].firstMatch.tap()
        let all = app.buttons["folderSelectAll"].firstMatch
        let play = app.buttons["folderPlay"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 12))
        all.tap()
        XCTAssertFalse(play.isEnabled)
        var keptPreview = false
        try inNarrowWindow(app) {
            capture("FolderWindow")
            keptPreview = all.exists && play.exists && !play.isEnabled
        }
        XCTAssertTrue(keptPreview)
        XCTAssertTrue(all.exists && play.exists && !play.isEnabled)
        all.tap()
        XCTAssertTrue(play.isEnabled)

        // The first resize exercised an empty selection. Now restore only
        // episodes 1 and 2, and explicitly choose one of two subtitle tracks.
        let first = app.buttons["folderVideo-暮色湖畔 1.mp4"].firstMatch
        let second = app.buttons["folderVideo-暮色湖畔 2.mp4"].firstMatch
        let last = app.buttons["folderVideo-暮色湖畔 10.mp4"].firstMatch
        let tracks = app.buttons["folderTrack-暮色湖畔 1.mp4"].firstMatch
        let chosen = "暮色湖畔 1.zh-Hans.srt"
        XCTAssertTrue(last.waitForExistence(timeout: 8))
        func checkClearance() {
            guard app.windows.firstMatch.frame.height >= 960 else { return }
            XCTAssertTrue(last.isHittable)
            XCTAssertLessThanOrEqual(last.frame.maxY, play.frame.minY, "整页恢复后，最后一行应在导入按钮上方")
        }
        checkClearance()
        if !last.isHittable { app.swipeUp() }
        last.tap()
        XCTAssertEqual(tracks.value as? String, "未选择")
        tracks.tap()
        let language = app.buttons[chosen].firstMatch
        XCTAssertTrue(language.waitForExistence(timeout: 8))
        language.tap()
        func selectionMatches() -> Bool {
            first.exists && first.isSelected && second.exists && second.isSelected
                && last.exists && !last.isSelected && tracks.exists && tracks.value as? String == chosen
                && play.exists && play.isEnabled
        }
        XCTAssertTrue(selectionMatches())
        var keptSelection = false
        try inNarrowWindow(app) {
            capture("FolderWindowSelection")
            keptSelection = selectionMatches()
        }
        XCTAssertTrue(keptSelection)
        XCTAssertTrue(selectionMatches())
        checkClearance()
        capture("FolderWindowRestored")
        play.tap()
        app.pauseAutoplayingVideo()
        let caption = app.staticTexts["externalCaption"].firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 10))
        XCTAssertTrue(caption.label.contains("暮色渐浓"))
        app.buttons["playerEpisodes"].firstMatch.tap()
        XCTAssertTrue(app.buttons["switchEpisode-2"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["switchEpisode-1"].firstMatch.isSelected)
        XCTAssertFalse(app.buttons["switchEpisode-3"].firstMatch.exists)
        XCTAssertFalse(app.buttons["switchEpisode-10"].firstMatch.exists)
    }

    func testTabletPlaybackKeys() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "仅平板验证键盘操作")
        let app = open(["-skipSeconds", "10"])
        let openMedia = app.buttons["openMedia"].firstMatch
        XCTAssertTrue(openMedia.waitForExistence(timeout: 24))
        openMedia.tap()
        app.buttons["sampleMovie"].firstMatch.tap()
        let toggle = app.buttons["playPause"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 12))
        XCTAssertTrue(app.sliders["timeline"].firstMatch.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 9))
        app.typeKey(.space, modifierFlags: [])
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 5))
        let paused = try app.elapsedPlaybackSeconds()
        app.typeKey(.rightArrow, modifierFlags: [])
        XCTAssertEqual(try app.elapsedPlaybackSeconds(), paused + 10, accuracy: 1)

        app.buttons["playerOptions"].firstMatch.tap()
        let close = app.buttons["closeSheet"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        app.typeKey(.rightArrow, modifierFlags: [])
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertEqual(try app.elapsedPlaybackSeconds(), paused + 10, accuracy: 1)
        app.typeKey(.leftArrow, modifierFlags: [])
        XCTAssertEqual(try app.elapsedPlaybackSeconds(), paused, accuracy: 1)
        app.typeKey(.space, modifierFlags: [])
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "暂停", timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(openMedia.waitForExistence(timeout: 8))
    }

    func testTabletKeyboardWhileSearchingEpisodes() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "仅平板验证键盘输入")
        let app = open(["-fixtureSources", "-fixtureEpisodeList", "-skipSeconds", "10"])
        app.pauseAutoplayingVideo()
        let paused = try app.elapsedPlaybackSeconds()
        app.buttons["playerEpisodes"].firstMatch.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("1 0")
        XCTAssertEqual(search.value as? String, "1 0")
        search.typeKey(.leftArrow, modifierFlags: [])
        search.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertEqual(search.value as? String, "10")
        XCTAssertTrue(app.buttons["switchEpisode-10"].firstMatch.waitForExistence(timeout: 6))
        app.buttons["closeSheet"].firstMatch.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 6))
        XCTAssertEqual(app.buttons["playPause"].firstMatch.label, "播放")
        XCTAssertEqual(try app.elapsedPlaybackSeconds(), paused)
        app.typeKey(.rightArrow, modifierFlags: [])
        XCTAssertEqual(try app.elapsedPlaybackSeconds(), paused + 10, accuracy: 1)
    }

    func testResizeTabletWindow() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "仅平板验证调整窗口")
        let app = open([])
        let hero = app.buttons["heroPlay"].firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 32))
        var active = false
        try inNarrowWindow(app) {
            active = hero.isHittable
            checkScreens(app, group: "Window")
            tab("首页", in: app)
            if !hero.waitForExistence(timeout: 1.5) {
                app.navigationBars.buttons.element(boundBy: 0).tap()
            }
        }
        capture("WindowRestored")
        XCTAssertTrue(active)
        XCTAssertTrue(hero.isHittable)
    }

    func testControlsAccessibilityAudit() throws {
        let app = open([])
        let link = app.buttons["openMedia"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 22))
        link.tap()
        let movie = app.buttons["sampleMovie"].firstMatch
        XCTAssertTrue(movie.waitForExistence(timeout: 10))
        movie.tap()
        let pause = app.buttons["playPause"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 13))
        Thread.sleep(forTimeInterval: 1.1)
        if pause.label == "暂停" { pause.tap() }
        Thread.sleep(forTimeInterval: 0.6)
        continueAfterFailure = true
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .trait, .textClipped])
    }
}
