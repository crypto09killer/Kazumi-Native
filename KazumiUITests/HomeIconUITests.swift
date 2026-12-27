#if targetEnvironment(simulator)
import XCTest

@MainActor final class HomeIconUITests: XCTestCase {
    private let app = XCUIApplication()
    private let names = ["Amber", "Ocean", "Teal", "Indigo"]

    private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 0.75)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func choice(_ name: String) -> XCUIElement {
        app.buttons["homeIcon-" + name].firstMatch
    }

    private func openChoices() {
        let settings = app.buttons["settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 30))
        settings.tap()
        let link = app.buttons["settingsIcons"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 15))
        if !link.isHittable { app.swipeUp() }
        link.tap()
        XCTAssertTrue(choice("Amber").waitForExistence(timeout: 15))
    }

    private func launch() {
        continueAfterFailure = false
        app.launchArguments = [
            "-UITesting", "-TestRunId", UUID().uuidString,
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        app.launchInPortrait()
        openChoices()
    }

    func testAppIconSettings() {
        launch()
        for name in names {
            XCTAssertTrue(choice(name).exists)
            XCTAssertTrue(choice(name).isHittable)
        }
        XCTAssertEqual(names.filter { choice($0).isSelected }.count, 1)
        capture("Icons")
    }

    #if KAZUMI_ICON_CHECK
    // Run only on an isolated test simulator. This exercises the real
    // UIApplication operation, including the system's confirmation sheet.
    private func select(_ name: String) {
        let target = choice(name)
        if target.isSelected { return }
        XCTAssertTrue(target.isEnabled)
        target.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        let presented: XCUIElement? =
            alert.waitForExistence(timeout: 3)
            ? alert : (app.alerts.firstMatch.exists ? app.alerts.firstMatch : nil)
        if let presented {
            let ok = presented.buttons.matching(NSPredicate(format: "label IN %@", ["好", "确定", "OK", "完成"]))
                .firstMatch
            if ok.exists && presented.buttons.count == 1 { ok.tap() }
        }
        if !target.wait(for: \.isSelected, toEqual: true, timeout: 12) {
            capture("IconError")
            XCTFail("系统图标选择未更新 " + name)
        }
        XCTAssertTrue(choice(name).isSelected)
        XCTAssertEqual(names.filter { choice($0).isSelected }.count, 1)
        capture("Icon" + name)
    }

    func testChangeIconAndReadItBackAfterRelaunch() throws {
        launch()
        let initial = try XCTUnwrap(names.first(where: { choice($0).isSelected }))
        capture("Icons")
        select("Ocean")
        select("Teal")
        XCUIDevice.shared.press(.home)
        capture("HomeTeal")
        app.terminate()
        app.launch()
        openChoices()
        XCTAssertTrue(choice("Teal").isSelected)
        select("Indigo")
        select("Amber")
        XCUIDevice.shared.press(.home)
        capture("HomeAmber")
        app.activate()
        XCTAssertTrue(choice("Amber").waitForExistence(timeout: 8))
        XCTAssertTrue(choice("Amber").isSelected)
        select(initial)
    }
    #endif
}
#endif
