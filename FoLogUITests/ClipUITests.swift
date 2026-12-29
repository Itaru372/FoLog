import XCTest

final class ClipUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }
    private func launch(large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "-preferredFocusMinutes", "25"]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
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
    func testHomeTimerModeAndDimmedPause() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "--ui-test", "--design-preview", "--reset-controls"]
        app.launch()
        let timer = app.buttons["modeTimer"]
        XCTAssertTrue(timer.waitForExistence(timeout: 15))
        timer.tap()
        XCTAssertTrue(timer.isSelected)
        XCTAssertTrue(app.buttons["startFocus"].label.contains("始める"))
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["時間だけ記録"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["startBreak"].exists)
        app.buttons["dimDisplay"].tap()
        XCTAssertTrue(app.buttons["dimDisplay"].isSelected)
        app.buttons["focusPauseResume"].tap()
        XCTAssertTrue(app.buttons["startBreak"].waitForExistence(timeout: 5))
        app.buttons["finishFocus"].tap()
        app.buttons["保存して終了"].tap()
        XCTAssertTrue(app.buttons["finishReflection"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["watchClipFirst"].exists)
        app.buttons["finishReflection"].tap()
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        XCTAssertTrue(timer.isSelected)
    }

    func testWeekReelOpensFromLogs() {
        let app = launch()
        app.tabButton("ログ").tap()
        let play = app.buttons["playWeek"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.tap()
        XCTAssertTrue(app.descendants(matching: .any)["weeklyPlayer"].waitForExistence(timeout: 10))
        app.buttons["閉じる"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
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
        let menu = app.buttons["clipShareMenu"]
        let share = app.buttons["shareClip"]
        show(menu, in: app)
        let memo = app.textFields["clipCaption"]
        memo.tap(); memo.typeText("!")
        let savedMemo = memo.value as? String
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["dailyClip"].tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
        show(menu, in: app)
        XCTAssertEqual(app.textFields["clipCaption"].value as? String, savedMemo)
        XCTAssertTrue(app.buttons["chooseClipMusic"].exists)
        XCTAssertFalse(app.staticTexts["音声なし"].exists)
        XCTAssertFalse(app.staticTexts["音声なしで撮影されます"].exists)
        XCTAssertFalse(app.staticTexts["AIの下書き・編集できる"].exists)
        XCTAssertTrue(menu.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        capture("daily-video-share", app)
        menu.tap()
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        share.tap()
        let copy = app.cells["コピー"].firstMatch
        let englishCopy = app.cells["Copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 15) || englishCopy.waitForExistence(timeout: 5))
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
        app.buttons["保存して終了"].tap()
        let done = app.buttons["finishReflection"]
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
    func testSetupKeepsNameAndGoalWithoutDownload() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--reset-controls"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 10))
        app.buttons["finishOnboarding"].tap()
        XCTAssertTrue(app.buttons["onboardingFocusStart"].waitForExistence(timeout: 5))
        app.buttons["onboardingFocusSkip"].tap()
        // The name is typed in place. A name kept from an earlier run is cleared from its end first.
        let name = app.textFields["onboardingName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboardingSkip"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["onboardingNext"].exists)
        if let old = name.value as? String, old != "ニックネーム" { name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
        // With nothing entered, the step can be left for later.
        name.typeText("\n")
        XCTAssertTrue(app.buttons["onboardingSkip"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["onboardingSkip"].isHittable)
        name.tap()
        name.typeText("あお\n")
        let next = app.buttons["onboardingNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        XCTAssertTrue(next.isHittable)
        capture("setup-name", app)
        next.tap()
        // The AI is fetched only when asked for.
        XCTAssertTrue(app.buttons["onboardingDownload"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboardingSkip"].isHittable)
        XCTAssertFalse(app.buttons["onboardingNext"].exists)
        capture("setup-optional-ai", app)
        app.buttons["onboardingSkip"].tap()
        // How firmly to step in is one tap, and can be left as it is.
        let gentle = app.buttons["supportLevel-gentle"]
        XCTAssertTrue(gentle.waitForExistence(timeout: 5))
        gentle.tap()
        XCTAssertTrue(gentle.isSelected)
        capture("setup-support", app)
        next.tap()
        let goal = app.descendants(matching: .any)["onboardingGoal"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        XCTAssertEqual(goal.value as? String, "1時間")
        goal.swipeLeft()
        let chosen = goal.value as? String
        XCTAssertNotEqual(chosen, "1時間")
        capture("setup-goal", app)
        next.tap()
        XCTAssertTrue(app.buttons["onboardingStart"].waitForExistence(timeout: 5))
        capture("setup-ready", app)
        // Going back keeps what was entered.
        app.buttons["onboardingBack"].tap()
        XCTAssertEqual(goal.value as? String, chosen)
        next.tap()
        app.buttons["onboardingStart"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["startFocus"].isHittable)
        // The goal chosen on the way in is the one on the home screen.
        let spoken = (chosen ?? "").replacingOccurrences(of: "分", with: "").components(separatedBy: "時間")
        let minutes = spoken.count == 2 ? (Int(spoken[0]) ?? 0) * 60 + (Int(spoken[1]) ?? 0) : Int(spoken[0]) ?? 0
        XCTAssertGreaterThan(minutes, 60)
        XCTAssertEqual(app.descendants(matching: .any)["todayFocusProgress"].value as? String, "0分、目標 \(minutes)分")
        app.buttons["設定"].tap()
        app.buttons["プロフィールを編集"].tap()
        let saved = app.textFields["名前"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, "あお")
    }
    func testRecordingSettingsPersistAndHomeStartsDirectly() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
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

    func testFirstFocusInOnboardingAdvancesToSetup() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--reset-controls"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let nextFromIntro = app.buttons["finishOnboarding"]
        XCTAssertTrue(nextFromIntro.waitForExistence(timeout: 15))
        XCTAssertEqual(nextFromIntro.label, "次へ")
        XCTAssertFalse(app.buttons["onboardingSetup"].exists)
        nextFromIntro.tap()

        XCTAssertTrue(app.staticTexts["onboardingFocusTitle"].waitForExistence(timeout: 5))
        let dial = app.descendants(matching: .any)["sessionDial"]
        XCTAssertEqual(dial.value as? String, "25分")
        XCTAssertFalse(app.buttons["startFocus"].isHittable)
        XCTAssertTrue(app.buttons["onboardingModeVideo"].isSelected)
        app.buttons["focusDuration15"].tap()
        XCTAssertEqual(dial.value as? String, "15分")
        app.buttons["onboardingModeTimer"].tap()
        XCTAssertTrue(app.buttons["onboardingModeTimer"].isSelected)
        capture("onboarding-first-focus", app)

        app.buttons["onboardingFocusStart"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        app.buttons["finishFocus"].tap()
        app.buttons["保存して終了"].tap()
        let finishReflection = app.buttons["finishReflection"]
        XCTAssertTrue(finishReflection.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["目標 15分"].exists)
        XCTAssertFalse(app.buttons["watchClipFirst"].exists)
        XCTAssertFalse(app.textFields["onboardingName"].isHittable)
        finishReflection.tap()

        XCTAssertTrue(app.textFields["onboardingName"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["onboardingFocusStart"].exists)
    }

    func testWatchBeforeRating() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--ui-test", "--design-preview", "--design-reflection"]
        app.launch()
        let watch = app.buttons["watchClipFirst"]
        XCTAssertTrue(watch.waitForExistence(timeout: 15))
        watch.tap()
        let player = app.buttons["clipPlayer"]
        XCTAssertTrue(player.waitForExistence(timeout: 10))
        assertAutoplay(player, value: "Playing")
        XCTAssertFalse(app.buttons["backToScore"].exists)
        app.buttons["backToRating"].tap()
        XCTAssertTrue(watch.waitForExistence(timeout: 5))
        for rating in 1...5 {
            XCTAssertFalse(app.buttons["reflectionRating-\(rating)"].isSelected)
        }
        watch.tap()
        XCTAssertTrue(player.waitForExistence(timeout: 5))
        app.buttons["finishReflection"].tap()
        XCTAssertTrue(player.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["startFocus"].isHittable)
    }

    func testRatingThenScoreThenVideoEditor() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-reflection"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let rating = app.buttons["reflectionRating-4"]
        XCTAssertTrue(rating.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["clipPlayer"].exists)
        XCTAssertFalse(app.scrollViews.allElementsBoundByIndex.contains { $0.isHittable })
        rating.tap()
        capture("reflection-rating", app)
        app.buttons["showFocusScore"].tap()
        XCTAssertTrue(app.staticTexts["focusScore"].waitForExistence(timeout: 5))
        let estimate = app.staticTexts["focusScore"].label
        XCTAssertTrue(estimate.contains("%"))
        XCTAssertTrue(estimate.contains("推定"))
        XCTAssertFalse(app.scrollViews.allElementsBoundByIndex.contains { $0.isHittable })
        capture("reflection-score", app)
        app.buttons["backToRating"].tap()
        XCTAssertTrue(rating.isSelected)
        app.buttons["showFocusScore"].tap()
        app.buttons["editReflectionClip"].tap()
        let player = app.buttons["clipPlayer"]
        XCTAssertTrue(player.waitForExistence(timeout: 10))
        assertAutoplay(player, value: "再生中")
        capture("reflection-video-editor", app)
        app.buttons["backToScore"].tap()
        XCTAssertEqual(app.staticTexts["focusScore"].label, estimate)
        app.buttons["finishReflection"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
    }

    private func assertAutoplay(_ player: XCUIElement, value: String, line: UInt = #line) {
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: player)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 5), .completed, line: line)
    }

    func testLargestTextKeepsOptionalStepsAndSetupActionsReachable() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["finishOnboarding"].isHittable)
        app.buttons["finishOnboarding"].tap()
        XCTAssertTrue(app.buttons["onboardingFocusStart"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboardingFocusStart"].isHittable)
        XCTAssertTrue(app.buttons["onboardingFocusSkip"].isHittable)
        app.buttons["onboardingFocusSkip"].tap()
        XCTAssertTrue(app.textFields["onboardingName"].waitForExistence(timeout: 5))
        // A step is put off when nothing is entered, and moved on from when a name was kept from an earlier run.
        let skip = app.buttons["onboardingSkip"], next = app.buttons["onboardingNext"]
        for _ in 0..<2 {
            let forward = skip.exists ? skip : next
            XCTAssertTrue(forward.isHittable)
            forward.tap()
        }
        for step in ["onboardingNext", "onboardingNext", "onboardingStart"] {
            XCTAssertTrue(app.buttons[step].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons[step].isHittable)
            app.buttons[step].tap()
        }
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        capture("direct-start-largest-text", app)
    }
}
