import XCTest

@MainActor
final class RendererUITests: XCTestCase {
    func testConsentAndControlAndResumeHere() async throws {
        continueAfterFailure = false
        let endpoint = try XCTUnwrap(URL(string: "http://127.0.0.1:18374/ready"))
        let probe = URLSession(configuration: .ephemeral)
        defer { probe.invalidateAndCancel() }
        let check = try? await probe.data(for: URLRequest(url: endpoint, timeoutInterval: 3))
        try XCTSkipUnless(check?.0 == Data("kazumi-local-v1".utf8), "先运行本机 OfflineFixture.py")
        let app = XCUIApplication()
        app.launchArguments = [
            "-UITesting", "-TestRunId", UUID().uuidString, "-fixtureRenderer", "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
        ]
        app.launchInPortrait()
        func tap(_ key: String, timeout: Double = 10) {
            let item = app.buttons[key].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: timeout), "找不到 \(key)")
            item.tap()
        }
        func capture(_ title: String) {
            let photo = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            photo.name = title
            photo.lifetime = .keepAlways
            add(photo)
        }
        tap("openMedia", timeout: 26)
        tap("sampleMovie")
        let local = app.buttons["playPause"].firstMatch
        XCTAssertTrue(local.waitForExistence(timeout: 12))
        try await Task.sleep(for: .milliseconds(840))
        if local.label == "暂停" { local.tap() }
        app.sliders["timeline"].firstMatch.adjust(toNormalizedSliderPosition: 0.21)
        tap("playerOptions")
        tap("openRenderer")
        tap("inspectRenderer")
        let cast = app.buttons["startRenderer"].firstMatch
        XCTAssertTrue(cast.waitForExistence(timeout: 10))
        capture("RendererSetup")
        cast.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 7))
        XCTAssertTrue(
            alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "fixture-video.example.org"))
                .firstMatch.exists)
        capture("RendererConsent")
        alert.buttons["取消"].tap()
        XCTAssertTrue(cast.exists)
        XCTAssertFalse(app.buttons["playPauseTV"].firstMatch.exists)
        cast.tap()
        alert.buttons["确认投屏"].tap()
        let tv = app.buttons["playPauseTV"].firstMatch
        XCTAssertTrue(tv.waitForExistence(timeout: 16))
        XCTAssertEqual(tv.label, "暂停电视")
        tv.tap()
        XCTAssertTrue(tv.wait(for: \.label, toEqual: "播放电视", timeout: 10))
        let time = app.staticTexts["rendererElapsed"].firstMatch
        XCTAssertTrue(time.waitForExistence(timeout: 6))
        let original = time.label
        app.sliders["rendererTime"].firstMatch.adjust(toNormalizedSliderPosition: 0.56)
        try await Task.sleep(for: .seconds(2.5))
        XCTAssertNotEqual(time.label, original)
        XCTAssertTrue((15...29).contains(Int(time.label.split(separator: ":").last ?? "") ?? -1))
        capture("Renderer")
        XCUIDevice.shared.orientation = .landscapeLeft
        try await Task.sleep(for: .milliseconds(750))
        XCTAssertTrue(tv.isHittable)
        XCTAssertTrue(app.buttons["stopHere"].firstMatch.isHittable)
        capture("RendererWide")
        tap("detachRenderer")
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        alert.buttons["取消"].tap()
        tap("stopHere")
        XCTAssertTrue(local.waitForExistence(timeout: 14))
        XCTAssertEqual(local.label, "暂停")
        local.tap()
        let value = app.staticTexts["elapsedTime"].firstMatch.value as? String
        XCTAssertTrue((15...35).contains(Int((value ?? "").split(separator: ":").last ?? "") ?? -1))
        tap("closePlayer")
        XCTAssertTrue(app.buttons["openMedia"].firstMatch.waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .portrait
    }
}
