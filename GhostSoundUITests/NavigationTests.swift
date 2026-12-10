import XCTest

final class NavigationTests: XCTestCase {
    func testBundledPlaybackAndPersistentMiniPlayer() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["GHOSTSOUND"].waitForExistence(timeout:8))
        app.buttons["[ play ]"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout:8))
        app.buttons["Search"].tap()
        XCTAssertTrue(app.textFields["Tracks, artists, albums…"].exists)
        XCTAssertTrue(app.buttons["Pause"].exists)
        app.textFields["Tracks, artists, albums…"].tap()
        app.textFields["Tracks, artists, albums…"].typeText("Night Transit\n")
        XCTAssertTrue(app.staticTexts["Night Transit"].waitForExistence(timeout:4))
        app.buttons["Library"].tap()
        XCTAssertTrue(app.buttons["[ import audio ]"].waitForExistence(timeout:3))
    }
}

final class ScreenshotTests: XCTestCase {
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testMainScreens() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["GHOSTSOUND"].waitForExistence(timeout: 10))
        capture("01-Home")

        app.buttons["Search"].tap()
        XCTAssertTrue(app.textFields["Tracks, artists, albums…"].waitForExistence(timeout: 5))
        capture("02-Search")

        app.buttons["Library"].tap()
        XCTAssertTrue(app.buttons["[ import audio ]"].waitForExistence(timeout: 5))
        capture("03-Library")

        app.buttons["Profile"].tap()
        XCTAssertTrue(app.switches["Haptics"].waitForExistence(timeout: 5))
        capture("04-Profile")

        let equalizer = app.buttons["Equalizer"].firstMatch
        if !equalizer.isHittable { app.swipeUp() }
        equalizer.tap()
        XCTAssertTrue(app.switches["Processing"].waitForExistence(timeout: 5))
        capture("05-Equalizer")
    }

    func testPlayerScreen() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let feature = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play '")).firstMatch
        XCTAssertTrue(feature.waitForExistence(timeout: 10))
        feature.tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.sliders["Playback position"].waitForExistence(timeout: 8))
        capture("06-Player")
    }
}
