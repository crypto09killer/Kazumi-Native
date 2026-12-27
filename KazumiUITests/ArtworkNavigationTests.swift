import XCTest

@MainActor
final class ArtworkNavigationTests: XCTestCase {
    func testOpenAndReturnFromArtworkInPlace() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-UITesting", "-TestRunId", UUID().uuidString,
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        app.launchInPortrait()
        let hero = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "hero-")).firstMatch
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "poster-")).firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 32))
        XCTAssertTrue(tile.waitForExistence(timeout: 14))
        let detail = app.buttons["playPrimary"].firstMatch
        let mark = app.staticTexts["detailTitle"].firstMatch

        func visit(_ origin: XCUIElement) {
            XCTAssertTrue(origin.isHittable)
            let title = origin.label
            let point = origin.frame.midY
            origin.tap()
            XCTAssertTrue(detail.waitForExistence(timeout: 10))
            XCTAssertTrue(mark.waitForExistence(timeout: 7))
            XCTAssertTrue(title.contains(mark.label), "打开的标题与点选的封面不同")
            let bar = app.navigationBars.containing(.button, identifier: "detailFavorite").firstMatch
            let back = bar.buttons.element(boundBy: 0)
            XCTAssertTrue(back.waitForExistence(timeout: 6))
            XCTAssertNotEqual(back.identifier, "detailFavorite")
            back.tap()
            XCTAssertTrue(detail.waitForNonExistence(timeout: 10))
            XCTAssertTrue(origin.waitForExistence(timeout: 10))
            XCTAssertTrue(origin.isHittable)
            XCTAssertEqual(origin.label, title)
            XCTAssertEqual(origin.frame.midY, point, accuracy: 8)
        }
        visit(hero)
        visit(tile)
    }
}
