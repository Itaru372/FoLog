import XCTest

final class FoLogUITests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testResizingKeepsDurationAndActiveSession() {
        let device = XCUIDevice.shared
        device.orientation = .portrait
        defer { device.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview"]
        app.launch()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 10))
        app.buttons["50分"].tap()
        rotate(.landscapeLeft, app: app)
        XCTAssertTrue(app.buttons["50分"].isSelected)
        capture("adaptive-home-landscape", app)
        scrollTo(app.buttons["startFocus"], in: app)
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        scrollTo(app.buttons["一時停止"], in: app)
        app.buttons["一時停止"].tap()
        XCTAssertTrue(app.buttons["再開する"].waitForExistence(timeout: 5))
        let pausedTime = app.staticTexts["focusTimer"].label
        capture("adaptive-focus-landscape", app)
        rotate(.portrait, app: app)
        XCTAssertTrue(app.buttons["再開する"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["focusTimer"].label, pausedTime)
        scrollTo(app.buttons["finishFocus"], in: app)
        app.buttons["finishFocus"].tap()
        app.buttons["記録して終える"].tap()
        let save = app.buttons["完了"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        scrollTo(save, in: app); save.tap()
        app.tabBars.buttons["ログ"].tap()
        let record = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "英語、")).firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        scrollTo(record, in: app)
        record.tap()
        XCTAssertTrue(app.staticTexts["机に向かった時間 25分"].waitForExistence(timeout: 5))
        rotate(.landscapeLeft, app: app)
        XCTAssertTrue(app.staticTexts["机に向かった時間 25分"].waitForExistence(timeout: 5))
        capture("adaptive-log-detail-landscape", app)
    }

    func testLandscapeWelcomeCanStartWithoutScrolling() {
        checkLandscapeWelcome(largeText: false)
    }

    func testLandscapeWelcomeWithLargestTextCanStartWithoutScrolling() {
        checkLandscapeWelcome(largeText: true)
    }

    private func checkLandscapeWelcome(largeText: Bool) {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        let start = app.buttons["finishOnboarding"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        rotate(.landscapeLeft, app: app)
        XCTAssertTrue(start.isHittable)
        XCTAssertTrue(app.staticTexts["動画を残す"].exists)
        XCTAssertFalse(app.scrollViews.allElementsBoundByIndex.contains { $0.isHittable })
        capture(largeText ? "adaptive-welcome-landscape-largest-text" : "adaptive-welcome-landscape", app)
        start.tap(); skipOptionalSetup(in: app)
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
    }

    private func rotate(_ orientation: UIDeviceOrientation, app: XCUIApplication) {
        XCUIDevice.shared.orientation = orientation
        let landscape = orientation == .landscapeLeft || orientation == .landscapeRight
        let predicate = NSPredicate { _, _ in
            landscape ? app.frame.width > app.frame.height : app.frame.height > app.frame.width
        }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    func testWelcomeFeaturesAndMotionControlWithoutScrolling() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test"]
        app.launch()
        let start = app.buttons["finishOnboarding"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(start.isHittable)
        XCTAssertTrue(app.staticTexts["動画を残す"].exists)
        XCTAssertFalse(app.scrollViews.allElementsBoundByIndex.contains { $0.isHittable })

        let motion = app.buttons["welcomeMotion"]
        motion.tap()
        XCTAssertEqual(motion.label, "アニメーションを再生")
        app.buttons["welcomeFeature1"].tap()
        XCTAssertTrue(app.staticTexts["まとめて見る"].waitForExistence(timeout: 3))
        app.buttons["welcomeFeature2"].tap()
        XCTAssertTrue(app.staticTexts["共有する"].waitForExistence(timeout: 3))
        XCTAssertTrue(start.isHittable)
        XCTAssertFalse(app.scrollViews.allElementsBoundByIndex.contains { $0.isHittable })

        start.tap(); skipOptionalSetup(in: app)
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["focusTimer"].exists)
        app.buttons["設定"].tap()
        let replay = app.buttons["使い方を見る"]
        scrollTo(replay, in: app)
        replay.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap(); skipOptionalSetup(in: app)
        XCTAssertTrue(app.staticTexts["FoLogについて"].waitForExistence(timeout: 5))
    }

    func testPrepareIntentWaitsForOnboardingAndKeepsParameters() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--intent-prepare"]
        app.launch()
        let welcome = app.buttons["finishOnboarding"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["開始"].exists)
        welcome.tap(); skipOptionalSetup(in: app)
        XCTAssertTrue(app.sliders["focusMinutesSlider"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["教科・作業、数学"].exists)
        XCTAssertFalse(app.staticTexts["focusTimer"].exists)
        app.buttons["閉じる"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
    }

    func testRecordsIntentOpensLogsAfterOnboarding() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--intent-records"]
        app.launch()
        let welcome = app.buttons["finishOnboarding"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10)); welcome.tap(); skipOptionalSetup(in: app)
        let logs = app.tabBars.buttons["ログ"]
        XCTAssertTrue(logs.waitForExistence(timeout: 5))
        XCTAssertTrue(logs.isSelected)
    }

    func testStartFinishAndPrivateReflection() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test"]
        app.launch()
        let welcome = app.buttons["finishOnboarding"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10)); welcome.tap(); skipOptionalSetup(in: app)
        XCTAssertFalse(welcome.waitForExistence(timeout: 3))
        app.tabBars.buttons["ホーム"].tap()
        let today = XCTAttachment(screenshot: app.screenshot()); today.name = "today"; today.lifetime = .keepAlways; add(today)
        app.buttons["50分"].tap()
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        let room = XCTAttachment(screenshot: app.screenshot()); room.name = "focus-room"; room.lifetime = .keepAlways; add(room)
        app.buttons["一時停止"].tap()
        XCTAssertTrue(app.buttons["再開する"].waitForExistence(timeout: 3))
        app.buttons["再開する"].tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 5))
        app.buttons["休憩を始める"].tap()
        XCTAssertTrue(app.staticTexts["休憩中"].waitForExistence(timeout: 3))
        app.buttons["再開する"].tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 5))
        app.buttons["finishFocus"].tap()
        app.buttons["記録して終える"].tap()
        openRecordDetails(in: app)
        let rating = app.buttons["集中の実感 4、5段階中"]
        XCTAssertTrue(rating.waitForExistence(timeout: 5)); scrollTo(rating, in: app); rating.tap()
        let reflection = XCTAttachment(screenshot: app.screenshot()); reflection.name = "reflection"; reflection.lifetime = .keepAlways; add(reflection)
        scrollTo(app.buttons["完了"], in: app); app.buttons["完了"].tap()
        app.tabBars.buttons["ログ"].tap()
        XCTAssertTrue(app.staticTexts["実感 4/5"].waitForExistence(timeout: 5))
    }
    func testLeavingReturnsToPausedStudyAndKeepsIntentionalBreak() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "-focusReminderMode", "frequent", "-preferredCameraEnabled", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 10)); app.buttons["finishOnboarding"].tap(); skipOptionalSetup(in: app)
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 10))

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        let resume = app.buttons["focusPauseResume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        capture("return-to-study", app)
        resume.tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 5))

        app.buttons["休憩を始める"].tap()
        XCTAssertTrue(app.staticTexts["休憩中"].waitForExistence(timeout: 3))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.staticTexts["休憩中"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["勉強に戻ろう"].exists)
        app.buttons["再開する"].tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 5))
        app.buttons["一時停止"].tap()
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.buttons["再開する"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["勉強に戻ろう"].exists)
        app.buttons["finishFocus"].tap(); app.buttons["記録して終える"].tap()
    }

    func testNotificationsMoveToSettingsAndPersistWithoutLiveActivityToggle() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview"]
        app.launch()
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 10))
        app.buttons["設定"].tap()
        let notifications = app.buttons["notificationSettings"]
        scrollTo(notifications, in: app); notifications.tap()
        let mode = app.buttons["returnReminderMode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5)); mode.tap()
        app.buttons["オフ"].tap()
        XCTAssertTrue(app.staticTexts["戻る通知は送りません"].exists)
        XCTAssertTrue(app.buttons["iPhoneの通知設定を開く"].exists)
        XCTAssertFalse(app.switches["focusLiveActivity"].exists)
        capture("notification-settings", app)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        notifications.tap()
        XCTAssertTrue(app.staticTexts["戻る通知は送りません"].waitForExistence(timeout: 5))
    }

    func testRecurringScheduleSaves() {
        let app = XCUIApplication(); app.launchArguments = ["--ui-test"]; app.launch()
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 10)); app.buttons["finishOnboarding"].tap(); skipOptionalSetup(in: app)
        app.buttons["予定"].tap(); app.buttons["予定を追加"].tap()
        let field = app.textFields["予定の名前"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot()); screenshot.name = "schedule-editor"; screenshot.lifetime = .keepAlways; add(screenshot)
        app.buttons["保存"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.buttons["Allow"].waitForExistence(timeout: 2) { springboard.buttons["Allow"].tap() }
        if springboard.buttons["許可"].exists { springboard.buttons["許可"].tap() }
        if app.alerts["予定は保存しました"].waitForExistence(timeout: 2) { app.alerts.buttons["閉じる"].tap() }
        XCTAssertTrue(app.staticTexts["自分の時間 · 25分"].waitForExistence(timeout: 5))
    }
    func testLargestTextCanStartAndSave() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-preferredFocusMinutes", "25"]
        app.launch()
        let welcome = app.buttons["finishOnboarding"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        scrollTo(welcome, in: app); welcome.tap(); skipOptionalSetup(in: app)
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        scrollTo(start, in: app); start.tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        let finish = app.buttons["finishFocus"]
        scrollTo(finish, in: app); finish.tap()
        app.buttons["記録して終える"].tap()
        openRecordDetails(in: app)
        let rating = app.buttons["集中の実感 4、5段階中"]
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        scrollTo(rating, in: app); rating.tap()
        let save = app.buttons["完了"]
        scrollTo(save, in: app); save.tap()
        app.tabBars.buttons["ログ"].tap()
        XCTAssertTrue(app.staticTexts["実感 4/5"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "largest-text-log"; screenshot.lifetime = .keepAlways; add(screenshot)
    }
    func testSettingsPrivacyAndSetupDismissal() {
        let app = XCUIApplication(); app.launchArguments = ["--ui-test"]; app.launch()
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 10)); app.buttons["finishOnboarding"].tap(); skipOptionalSetup(in: app)
        app.buttons["設定"].tap()
        let settings = XCTAttachment(screenshot: app.screenshot()); settings.name = "settings"; settings.lifetime = .keepAlways; add(settings)
        let link = app.buttons["プライバシー"]
        scrollTo(link, in: app)
        XCTAssertTrue(link.waitForExistence(timeout: 5)); link.tap()
        XCTAssertTrue(app.staticTexts["動画とカメラ"].waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "privacy-details"; shot.lifetime = .keepAlways; add(shot)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["閉じる"].tap()
        app.buttons["設定"].tap()
        let recording = app.buttons["recordingSettings"]
        scrollTo(recording, in: app); recording.tap()
        XCTAssertTrue(app.sliders["focusMinutesSlider"].waitForExistence(timeout: 5))
        let setup = XCTAttachment(screenshot: app.screenshot()); setup.name = "recording-settings"; setup.lifetime = .keepAlways; add(setup)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["閉じる"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["focusTimer"].exists)
    }

    func testHomeLogAndFriendsNavigation() {
        let app = XCUIApplication(); app.launchArguments = ["--ui-test", "--design-preview"]; app.launch()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 10))
        app.buttons["25分"].tap()
        capture("home", app)
        app.tabBars.buttons["ログ"].tap()
        XCTAssertTrue(app.staticTexts["45分"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["英語"].exists)
        capture("logs", app)
        app.tabBars.buttons["友だち"].tap()
        XCTAssertTrue(app.staticTexts["あお"].waitForExistence(timeout: 5))
        capture("friends", app)
        app.tabBars.buttons["ホーム"].tap()
        app.buttons["15分"].tap()
        app.tabBars.buttons["ログ"].tap()
        app.tabBars.buttons["ホーム"].tap()
        XCTAssertTrue(app.buttons["15分"].isSelected)
    }
    func testActivityMeaningAndGroupNavigation() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-friends"]
        app.launch()
        let avatar = app.buttons["あお、勉強してる"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 10))
        capture("friends-groups", app)
        scrollTo(avatar, in: app); avatar.tap()
        XCTAssertTrue(app.alerts["いまの活動"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "勉強してる")).firstMatch.exists)
        app.alerts.buttons["OK"].tap()
        app.swipeDown()
        let group = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "放課後のいつメン")).firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 5)); group.tap()
        XCTAssertTrue(app.staticTexts["3人のグループ"].exists)
        capture("group", app)
        app.tabBars.buttons["ホーム"].tap()
        app.buttons["設定"].tap()
        let modelSettings = app.buttons["AI自動分類"]
        XCTAssertTrue(modelSettings.waitForExistence(timeout: 5))
        scrollTo(modelSettings, in: app); modelSettings.tap()
        XCTAssertTrue(app.staticTexts["未インストール"].waitForExistence(timeout: 5) || app.staticTexts["インストール済み"].exists)
        XCTAssertTrue(app.buttons["installAI"].exists || app.staticTexts["準備完了"].exists)
        capture("model-install", app)
    }
    func testReflectionScoreRespondsToSelfRatingAndPersists() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-reflection"]
        app.launch()
        XCTAssertTrue(app.buttons["完了"].waitForExistence(timeout: 15))
        let rating = app.buttons["集中の実感 4、5段階中"]
        XCTAssertTrue(rating.waitForExistence(timeout: 10))
        rating.tap()
        app.buttons["showFocusScore"].tap()
        XCTAssertTrue(app.staticTexts["focusScore"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["focusScore"].label, "81")
        capture("focus-report-rated", app)
        app.buttons["完了"].tap()
        app.tabBars.buttons["ログ"].tap()
        XCTAssertTrue(app.staticTexts["実感 4/5"].waitForExistence(timeout: 5))
    }

    func testAIRequiredBeforeStartAndCanCancelWithoutRecording() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--ai-install-required"]
        app.launch()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.buttons["installAI"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["開始するにはインストールが必要です"].exists)
        XCTAssertFalse(app.buttons["startAfterAIInstall"].exists)
        XCTAssertFalse(app.staticTexts["端末内AI"].exists)
        XCTAssertFalse(app.staticTexts["LFM3-VL-2B"].exists)
        XCTAssertFalse(app.staticTexts["focusTimer"].exists)
        capture("ai-required-before-start", app)
        app.buttons["閉じる"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["focusTimer"].exists)
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.buttons["installAI"].waitForExistence(timeout: 5))
    }

    func testTimeControlsShareGoalStyleAndSettingsHaveNoSiriSection() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        app.launch()
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        capture("home-glass-controls", app)
        app.buttons["設定"].tap()
        XCTAssertFalse(app.staticTexts["Siriとショートカット"].exists)
        let recording = app.buttons["recordingSettings"]
        scrollTo(recording, in: app); recording.tap()
        let increase = app.buttons["focusMinutesSliderIncrease"]
        XCTAssertTrue(increase.waitForExistence(timeout: 5)); increase.tap()
        XCTAssertEqual(app.staticTexts["focusMinutesSliderValue"].label, "30分")
        app.buttons["focusMinutesSliderDecrease"].tap()
        XCTAssertEqual(app.staticTexts["focusMinutesSliderValue"].label, "25分")
        let rest = app.buttons["breakMinutesSliderIncrease"]
        scrollTo(rest, in: app); rest.tap()
        XCTAssertEqual(app.staticTexts["breakMinutesSliderValue"].label, "10分")
        capture("shared-time-controls", app)
    }

    func testNativeDurationPickerSelectsAndKeepsSelection() {
        checkNativeDurationPicker(large: false)
    }
    func testNativeDurationPickerWithLargestText() {
        checkNativeDurationPicker(large: true)
    }
    private func checkNativeDurationPicker(large: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        let picker = app
        XCTAssertTrue(app.buttons["focusDuration25"].waitForExistence(timeout: 15))
        for minutes in [15, 50, 25] {
            let choice = picker.buttons["\(minutes)分"]
            XCTAssertTrue(choice.isHittable); choice.tap()
            XCTAssertTrue(choice.isSelected)
            XCTAssertTrue(app.buttons["startFocus"].label.contains("\(minutes)分"))
        }
        app.tabBars.buttons["ログ"].tap()
        app.tabBars.buttons["ホーム"].tap()
        XCTAssertTrue(picker.buttons["25分"].isSelected)
        capture(large ? "native-duration-largest-text" : "native-duration", app)
    }

    func testDurationDragSnapsOnlyOnRelease() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        app.launch()
        let middle = app.buttons["focusDuration25"]
        XCTAssertTrue(middle.waitForExistence(timeout: 15))
        let start = middle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 25, dy: 0)))
        XCTAssertTrue(middle.isSelected)
        let end = app.buttons["focusDuration50"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(app.buttons["focusDuration50"].isSelected)
        XCTAssertTrue(app.buttons["startFocus"].label.contains("50分"))
        // Exercise both directions into the middle, including repeated releases.
        for source in [50, 15, 50, 15] {
            let sourceButton = app.buttons["focusDuration\(source)"]
            sourceButton.tap()
            let sourceCenter = sourceButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            sourceCenter.press(forDuration: 0.1, thenDragTo: start)
            XCTAssertTrue(middle.isSelected)
            XCTAssertTrue(app.buttons["startFocus"].label.contains("25分"))
        }
        capture("continuous-duration-released", app)
    }

    func testDurationSelectionSnapsAndGoalButtonsUsePracticalSteps() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        app.launch()
        XCTAssertTrue(app.buttons["15分"].waitForExistence(timeout: 15))
        app.buttons["15分"].tap()
        XCTAssertTrue(app.buttons["15分"].isSelected)
        let from = app.buttons["15分"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = app.buttons["50分"].coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: to)
        XCTAssertEqual(["15分", "25分", "50分"].filter { app.buttons[$0].isSelected }.count, 1)
        app.buttons["50分"].tap()
        XCTAssertTrue(app.buttons["50分"].isSelected)
        capture("home-glass-duration", app)
        app.buttons["設定"].tap()
        XCTAssertTrue(app.buttons["dailyGoalIncrease"].waitForExistence(timeout: 5))
        app.buttons["dailyGoalIncrease"].tap()
        XCTAssertEqual(app.staticTexts["dailyGoalValue"].label, "1時間10分")
        app.buttons["dailyGoalDecrease"].tap()
        XCTAssertEqual(app.staticTexts["dailyGoalValue"].label, "1時間")
        let weekly = app.buttons["weeklyGoalIncrease"]
        scrollTo(weekly, in: app); weekly.tap()
        XCTAssertEqual(app.staticTexts["weeklyGoalValue"].label, "5時間30分")
        app.buttons["1週間の目標 10時間"].tap()
        XCTAssertEqual(app.staticTexts["weeklyGoalValue"].label, "10時間")
        capture("practical-goal-controls", app)
        app.buttons["閉じる"].tap()
        app.buttons["設定"].tap()
        scrollTo(app.staticTexts["weeklyGoalValue"], in: app)
        XCTAssertEqual(app.staticTexts["weeklyGoalValue"].label, "10時間")
    }

    func testGroupEmojiPresetsAndCustomEmoji() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-friends"]
        app.launch()
        XCTAssertTrue(app.buttons["createGroup"].waitForExistence(timeout: 15))
        app.buttons["createGroup"].tap()
        XCTAssertTrue(app.buttons["🫶"].waitForExistence(timeout: 5))
        app.buttons["🥹"].tap()
        XCTAssertTrue(app.buttons["🥹"].isSelected)
        capture("group-emoji-picker", app)
        let custom = app.textFields["customGroupEmoji"]
        custom.tap(); custom.typeText("🦦")
        XCTAssertEqual(app.staticTexts["selectedGroupEmoji"].label, "選択中の絵文字 🦦")
        custom.typeText("🐳")
        XCTAssertEqual(app.staticTexts["selectedGroupEmoji"].label, "選択中の絵文字 🐳")
        app.buttons["finishGroupEmoji"].tap()
        capture("group-custom-emoji", app)
        XCTAssertFalse(app.buttons["グループを作る"].isEnabled) // Preview never writes to the service.
    }

    func testLargestTextGoalControlsRemainReachable() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        app.buttons["設定"].tap()
        let daily = app.buttons["dailyGoalIncrease"]
        scrollTo(daily, in: app); daily.tap()
        XCTAssertEqual(app.staticTexts["dailyGoalValue"].label, "1時間10分")
        capture("goals-largest-text-daily", app)
        let weekly = app.buttons["weeklyGoalIncrease"]
        scrollTo(weekly, in: app); weekly.tap()
        XCTAssertEqual(app.staticTexts["weeklyGoalValue"].label, "5時間30分")
        capture("goals-largest-text-weekly", app)
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    private func openRecordDetails(in app: XCUIApplication) {
        if app.buttons["showFocusScore"].exists { return }
        let details = app.buttons["記録の詳細"]
        scrollTo(details, in: app)
        details.tap()
    }

    private func skipOptionalSetup(in app: XCUIApplication) {
        if app.buttons["onboardingSkip"].waitForExistence(timeout: 1) {
            app.buttons["onboardingSkip"].tap()
            app.buttons["onboardingSkip"].tap()
        }
    }
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        if !element.exists, app.buttons["sessionSetupNext"].exists {
            app.buttons["sessionSetupNext"].tap()
        }
        for _ in 0..<8 {
            if element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }

}
