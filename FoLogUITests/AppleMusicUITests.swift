import XCTest

final class AppleMusicUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }
    private func launch(denied: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", denied ? "--music-denied-fixture" : "--music-catalog-fixture"]
        app.launch()
        XCTAssertTrue(app.buttons["dailyClip"].waitForExistence(timeout: 15))
        app.buttons["dailyClip"].tap()
        let english = app.buttons["英語、25分"]
        show(english, in: app); english.tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 8))
        return app
    }
    private func show(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<7 { if element.isHittable { return }; app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }
    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name
        attachment.lifetime = .keepAlways; add(attachment)
    }
    func testSelectJapaneseChartSongAdjustRangeAndReopen() {
        let app = launch()
        let choose = app.buttons["chooseClipMusic"]
        show(choose, in: app); choose.tap()
        XCTAssertTrue(app.staticTexts["日本で人気"].waitForExistence(timeout: 5))
        let song = app.buttons["musicTrack-fixture-a"]
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        capture("apple-music-catalog-fixture", app)
        song.tap()
        let end = app.sliders["musicEnd"]
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        end.adjust(toNormalizedSliderPosition: 0.6)
        app.sliders["musicStart"].adjust(toNormalizedSliderPosition: 0.25)
        let range = app.staticTexts["musicRange"].label
        XCTAssertNotEqual(range, "0:00〜0:02")
        let preview = app.buttons["previewMusic"]
        show(preview, in: app); preview.tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 4))
        preview.tap()
        capture("apple-music-range-fixture", app)
        app.buttons["saveMusic"].tap()
        let saved = app.staticTexts["savedMusicRange"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5)); XCTAssertEqual(saved.label, range)
        XCTAssertFalse(app.buttons["shareClip"].exists)
        capture("apple-music-attached-fixture", app)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let english = app.buttons["英語、25分"]
        show(english, in: app); english.tap()
        let player = app.buttons["clipPlayer"]
        XCTAssertTrue(player.waitForExistence(timeout: 5))
        player.tap()
        let playing = NSPredicate(format: "value == %@", "再生中")
        expectation(for: playing, evaluatedWith: player); waitForExpectations(timeout: 4)
        player.tap()
        let paused = NSPredicate(format: "value == %@", "一時停止")
        expectation(for: paused, evaluatedWith: player); waitForExpectations(timeout: 4)
        app.sliders["再生位置"].adjust(toNormalizedSliderPosition: 0.5)
        player.tap()
        expectation(for: playing, evaluatedWith: player); waitForExpectations(timeout: 4)
        XCUIDevice.shared.press(.home); app.activate()
        expectation(for: paused, evaluatedWith: player); waitForExpectations(timeout: 4)
        show(app.staticTexts["savedMusicRange"], in: app)
        XCTAssertEqual(app.staticTexts["savedMusicRange"].label, range)
        app.buttons["removeClipMusic"].tap()
        XCTAssertTrue(app.buttons["shareClip"].waitForExistence(timeout: 5))
    }
    func testRefusedAppleMusicAccessShowsRecoveryWithoutFakeCharts() {
        let app = launch(denied: true)
        show(app.buttons["chooseClipMusic"], in: app); app.buttons["chooseClipMusic"].tap()
        XCTAssertTrue(app.buttons["musicSettings"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["musicTrack-fixture-a"].exists)
        XCTAssertFalse(app.staticTexts["MP4に含まれません"].exists)
        XCTAssertTrue(app.buttons["ファイルから"].exists)
        capture("apple-music-denied", app)
    }
}
