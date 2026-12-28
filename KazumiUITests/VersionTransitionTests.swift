import XCTest

// A dedicated runner installs each version on the same disposable simulator.
// Only its synthetic library and isolated defaults suite are shared across the two launches.
extension KazumiUITests {
    func testVersionTransition() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let phase = environment["KAZUMI_UPGRADE_PHASE"],
            let id = environment["KAZUMI_UPGRADE_ID"], UUID(uuidString: id) != nil
        else { throw XCTSkip("使用 Scripts/CI/upgrade.py 在独立模拟器运行版本切换") }
        let arguments = ["-TestRunId", id, "-autoNext", "NO"]
        let app = launch(arguments)
        defer { app.terminate() }
        tap(app.buttons["settings"].firstMatch, "设置", timeout: 32)
        tap(app.buttons["settingsPlayer"].firstMatch, "播放设置")
        let setting = app.switches["showPlaybackInfo"].firstMatch
        for _ in 0..<5 {
            if setting.exists && setting.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(setting.isHittable)
        XCTAssertEqual(setting.value as? String, phase == "upgrade" ? "0" : "1")
        if phase == "fresh" { return }
        guard phase == "seed" || phase == "upgrade" else { return XCTFail("无效升级阶段") }
        if phase == "seed" {
            setting.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            XCTAssertEqual(setting.value as? String, "0")
        }
        app.terminate()
        app.launchArguments = ["-UITesting", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + arguments
        if phase == "seed" { app.launchArguments.append("-fixtureLibrary") }
        app.launchInPortrait()
        if phase == "seed" {
            tap(app.buttons["openMedia"].firstMatch, "打开视频", timeout: 24)
            tap(app.buttons["fixtureLibrary"].firstMatch, "导入本机两集")
            tap(app.buttons["playPause"].firstMatch, "暂停", timeout: 20)
            app.sliders["timeline"].firstMatch.adjust(toNormalizedSliderPosition: 0.5)
            tap(app.buttons["closePlayer"].firstMatch, "保留历史并关闭")
        }
        XCTAssertTrue(app.buttons["openMedia"].firstMatch.waitForExistence(timeout: 20))
        tab(app, "搜索")
        tap(app.buttons["我的媒体库"].firstMatch, "本机搜索")
        let field = app.searchFields.firstMatch
        tap(field, "搜索文件名")
        field.typeText("Dusk\n")
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster--'")).firstMatch
        tap(result, "找到两集本地视频")
        let shelf = app.buttons["detailShelf"].firstMatch
        XCTAssertTrue(shelf.waitForExistence(timeout: 10))
        if phase == "seed" {
            tap(shelf, "追番状态")
            tap(app.buttons["在看"].firstMatch, "设为在看")
        }
        XCTAssertTrue(shelf.label.contains("在看"))
        if phase == "upgrade" {
            app.terminate()
            app.launchArguments += ["-TestIntent", "resume"]
            app.launchInPortrait()
            let play = app.buttons["playPause"].firstMatch
            tap(play, "新版本从旧版历史续播", timeout: 20)
            XCTAssertTrue(app.staticTexts["playingChapter"].firstMatch.label.contains("第 1 集"))
            XCTAssertGreaterThanOrEqual(try app.elapsedPlaybackSeconds(), 12)
            tap(app.buttons["closePlayer"].firstMatch, "关闭已续播视频")
        }
    }
}
