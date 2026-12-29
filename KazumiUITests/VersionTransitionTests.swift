import XCTest

// A dedicated runner installs each version on the same disposable simulator.
// Only its synthetic library and isolated defaults suite are shared across launches.
extension KazumiUITests {
    // A sheet or a scrolling form may still be moving when its controls become hittable.
    private func waitForStationaryControl(_ control: XCUIElement) -> Bool {
        let deadline = ContinuousClock.now + .seconds(6)
        var previous = CGRect.null
        var since = ContinuousClock.now
        while ContinuousClock.now < deadline {
            let frame = control.frame
            let ready = !frame.isEmpty && control.isHittable && control.isEnabled
            if !ready || frame != previous {
                previous = ready ? frame : .null
                since = .now
            } else if ContinuousClock.now - since >= .milliseconds(800) {
                return true
            }
            Thread.sleep(forTimeInterval: 0.15)
        }
        return false
    }

    func testVersionTransition() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let phase = environment["KAZUMI_UPGRADE_PHASE"],
            let id = environment["KAZUMI_UPGRADE_ID"], UUID(uuidString: id) != nil
        else { throw XCTSkip("使用 Scripts/CI/upgrade.py 在独立模拟器运行版本切换") }
        let arguments = ["-TestRunId", id, "-autoNext", "NO"]
        let app = launch(arguments)
        defer { app.terminate() }

        func readSetting() -> XCUIElement {
            tap(app.buttons["settings"].firstMatch, "设置", timeout: 32)
            let player = app.buttons["settingsPlayer"].firstMatch
            XCTAssertTrue(player.waitForExistence(timeout: 8), "找不到播放设置")
            XCTAssertTrue(waitForStationaryControl(player), "播放设置入口尚未稳定")
            player.tap()
            let audio = app.buttons["preferredAudio"].firstMatch
            XCTAssertTrue(audio.waitForExistence(timeout: 8), "未进入播放设置页")
            let setting = app.switches["showPlaybackInfo"].firstMatch
            for _ in 0..<5 {
                if setting.exists && setting.isHittable { break }
                app.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(setting.isHittable)
            return setting
        }

        let setting = readSetting()
        XCTAssertEqual(setting.value as? String, phase == "upgrade" ? "0" : "1")
        if phase == "fresh" { return }
        guard phase == "seed" || phase == "upgrade" else { return XCTFail("无效升级阶段") }
        if phase == "seed" {
            // SwiftUI may expose the system control inside a row that is also a switch.
            let control = setting.switches.firstMatch
            let hasControl = control.exists
            XCTAssertTrue(waitForStationaryControl(hasControl ? control : setting), "旧版播放设置未停止滚动")
            if hasControl {
                control.tap()
            } else {
                setting.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            }
            let off = app.switches.matching(
                NSPredicate(format: "identifier == %@ AND value == %@", "showPlaybackInfo", "0")
            ).firstMatch
            XCTAssertTrue(off.waitForExistence(timeout: 4), "旧版应关闭锁屏播放信息")
            XCTAssertEqual(setting.value as? String, "0")

            // Confirm persistence via the same preferences suite in the old app before upgrading.
            app.terminate()
            app.launchInPortrait()
            XCTAssertEqual(readSetting().value as? String, "0", "旧版重启后应保持关闭")
        }
        app.terminate()
        app.launchArguments = ["-UITesting", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + arguments
        if phase == "seed" { app.launchArguments.append("-fixtureLibrary") }
        app.launchInPortrait()
        if phase == "seed" {
            tap(app.buttons["openMedia"].firstMatch, "打开视频", timeout: 24)
            tap(app.buttons["fixtureLibrary"].firstMatch, "导入本机两集")
            // The controls may fade between XCTest locating the button and tapping it.
            app.pauseAutoplayingVideo(timeout: 20)
            let timeline = app.sliders["timeline"].firstMatch
            XCTAssertTrue(timeline.wait(for: \.isEnabled, toEqual: true, timeout: 8))
            timeline.adjust(toNormalizedSliderPosition: 0.5)
            let position = try app.elapsedPlaybackSeconds()
            print("旧版滑块宽度 \(timeline.frame.width) 点，定位到 \(position) 秒")
            XCTAssertEqual(position, 20, accuracy: 3, "旧版应定位到样片中点")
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
            app.pauseAutoplayingVideo(timeout: 20)
            XCTAssertTrue(app.staticTexts["playingChapter"].firstMatch.label.contains("第 1 集"))
            XCTAssertGreaterThanOrEqual(try app.elapsedPlaybackSeconds(), 12)
            tap(app.buttons["closePlayer"].firstMatch, "关闭已续播视频")
        }
    }
}
