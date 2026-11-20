import XCTest

final class ClipUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }
    private func launch(large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "-preferredFocusMinutes", "25"]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        XCTAssertTrue(app.buttons["dailyClip"].waitForExistence(timeout: 15))
        return app
    }
    private func show(_ element: XCUIElement, in app: XCUIApplication) {
        if !element.exists, app.buttons["sessionSetupNext"].exists { app.buttons["sessionSetupNext"].tap() }
        for _ in 0..<8 {
            if element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }
    private func capture(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    func testVideoDoubleTapLikesOnceAndAllowsUndoAndSubjectCorrection() {
        let app = launch()
        app.buttons["dailyClip"].tap()
        let english = app.buttons["英語、25分"]
        show(english, in: app); english.tap()
        let player = app.buttons["clipPlayer"]
        XCTAssertTrue(player.waitForExistence(timeout: 8))
        player.doubleTap()
        let like = app.buttons["clipLike"]
        show(like, in: app)
        XCTAssertEqual(like.value as? String, "オン")
        // The explicit control supports undo; the gesture always adds a like.
        like.tap()
        XCTAssertEqual(like.value as? String, "オフ")
        app.buttons["editClipSubject"].tap()
        app.buttons["数学"].tap()
        let subject = app.buttons["editClipSubject"]
        XCTAssertTrue(subject.waitForExistence(timeout: 5))
        XCTAssertTrue(subject.label.contains("数学"))
        capture("clip-player-liked-and-caption", app)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let math = app.buttons["数学、25分"]
        show(math, in: app); math.tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 5))
        show(app.buttons["clipLike"], in: app)
        XCTAssertEqual(app.buttons["clipLike"].value as? String, "オフ")
    }
    func testDailyVideoMusicEntryAndShareSheet() {
        let app = launch()
        capture("clip-home", app)
        app.buttons["dailyClip"].tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
        let share = app.buttons["shareClip"]
        show(share, in: app)
        let memo = app.textFields["clipCaption"]
        memo.tap(); memo.typeText("!")
        let savedMemo = memo.value as? String
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["dailyClip"].tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
        show(app.buttons["shareClip"], in: app)
        XCTAssertEqual(app.textFields["clipCaption"].value as? String, savedMemo)
        XCTAssertTrue(app.buttons["chooseClipMusic"].exists)
        XCTAssertFalse(app.staticTexts["音声なし"].exists)
        XCTAssertFalse(app.staticTexts["音声なしで撮影されます"].exists)
        XCTAssertFalse(app.staticTexts["AIの下書き・編集できる"].exists)
        capture("daily-video-share", app)
        share.tap()
        let copy = app.cells["コピー"].firstMatch
        let englishCopy = app.cells["Copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 5) || englishCopy.waitForExistence(timeout: 2))
        capture("video-system-share", app)
    }
    func testLargestTextKeepsStartVisibleAndCanFinishWithoutCamera() {
        let app = launch(large: true)
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.isHittable)
        capture("clip-home-largest-text", app)
        start.tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        let finish = app.buttons["finishFocus"]
        show(finish, in: app); finish.tap()
        app.buttons["記録して終える"].tap()
        let done = app.buttons["完了"]
        XCTAssertTrue(done.waitForExistence(timeout: 8))
        XCTAssertTrue(done.isHittable)
        done.tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
    }

}

final class SetupFlowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }
    private func capture(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    func testOptionalSetupAndLocalProfileWithoutDownload() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test"]
        app.launch()
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 10))
        app.buttons["finishOnboarding"].tap()
        XCTAssertTrue(app.buttons["onboardingSkip"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboardingSkip"].isHittable)
        XCTAssertFalse(app.scrollViews.allElementsBoundByIndex.contains { $0.isHittable })
        capture("setup-optional-ai", app)
        app.buttons["onboardingSkip"].tap()
        app.buttons["onboardingProfile"].tap()
        let name = app.textFields["名前"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        if let old = name.value as? String, old != "名前" { name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
        name.typeText("あお")
        let save = app.buttons["保存"]
        if !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(app.buttons["onboardingNext"].waitForExistence(timeout: 5))
        capture("setup-optional-profile", app)
        app.buttons["onboardingNext"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
        app.buttons["設定"].tap()
        app.buttons["プロフィールを編集"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "あお")
    }
    func testRecordingSettingsPersistAndHomeStartsDirectly() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        app.launch()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
        app.buttons["設定"].tap()
        let recording = app.buttons["recordingSettings"]
        for _ in 0..<5 { if recording.isHittable { break }; app.swipeUp() }
        recording.tap()
        let slider = app.sliders["focusMinutesSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0.4)
        let selected = slider.value as? String
        let camera = app.switches["動画を残す"]
        if camera.value as? String == "1" { camera.tap() }
        capture("recording-preferences", app)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        recording.tap()
        XCTAssertEqual(slider.value as? String, selected)
        XCTAssertEqual(camera.value as? String, "0")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["閉じる"].tap()
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["sessionSetupNext"].exists)
        XCTAssertFalse(app.switches["focusLiveActivity"].exists)
    }

    func testRatingThenScoreThenVideoEditor() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-reflection"]
        app.launch()
        let rating = app.buttons["集中の実感 4、5段階中"]
        XCTAssertTrue(rating.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["clipPlayer"].exists)
        XCTAssertFalse(app.scrollViews.allElementsBoundByIndex.contains { $0.isHittable })
        rating.tap()
        capture("reflection-rating", app)
        app.buttons["showFocusScore"].tap()
        XCTAssertTrue(app.staticTexts["focusScore"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["focusScore"].label, "81")
        XCTAssertFalse(app.scrollViews.allElementsBoundByIndex.contains { $0.isHittable })
        capture("reflection-score", app)
        app.buttons["backToRating"].tap()
        XCTAssertTrue(rating.isSelected)
        app.buttons["showFocusScore"].tap()
        app.buttons["editReflectionClip"].tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
        capture("reflection-video-editor", app)
        app.buttons["backToScore"].tap()
        XCTAssertEqual(app.staticTexts["focusScore"].label, "81")
        app.buttons["完了"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
    }
    func testLargestTextKeepsOptionalStepsAndSetupActionsReachable() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["finishOnboarding"].isHittable)
        app.buttons["finishOnboarding"].tap()
        XCTAssertTrue(app.buttons["onboardingSkip"].isHittable)
        app.buttons["onboardingSkip"].tap()
        XCTAssertTrue(app.buttons["onboardingNext"].isHittable)
        app.buttons["onboardingNext"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        capture("direct-start-largest-text", app)
    }
}
