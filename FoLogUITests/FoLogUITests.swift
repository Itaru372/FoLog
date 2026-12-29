import XCTest

final class FoLogUITests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testOnboardingLaunchPerformance() {
        measureLaunch(onboarded: false, button: "welcomeMotion")
    }

    func testHomeLaunchPerformance() {
        measureLaunch(onboarded: true, button: "startFocus")
    }

    private func measureLaunch(onboarded: Bool, button: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "-onboarded", onboarded ? "YES" : "NO"]
        let options = XCTMeasureOptions()
        options.iterationCount = 10
        measure(metrics: [XCTApplicationLaunchMetric()], options: options) {
            app.launch()
            XCTAssertTrue(app.buttons[button].waitForExistence(timeout: 10))
            app.terminate()
        }
    }

    func testSessionDial() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "--ui-test", "--design-preview", "--reset-controls"]
        app.launch()
        let dial = app.descendants(matching: .any)["sessionDial"]
        XCTAssertTrue(dial.waitForExistence(timeout: 10))
        XCTAssertEqual(dial.label, "勉強する時間")
        app.buttons["focusDuration25"].tap()
        let start = app.buttons["startFocus"]
        func assertDuration(_ minutes: Int, line: UInt = #line) {
            XCTAssertEqual(dial.value as? String, "\(minutes)分", line: line)
            XCTAssertTrue(start.label.hasSuffix("\(minutes)分"), start.label, line: line)
        }
        assertDuration(25)
        let center = dial.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let radius = min(dial.frame.width, dial.frame.height, 400) * 0.42
        let top = center.withOffset(CGVector(dx: 0, dy: -radius))
        // Travel 9° to cross one 6° tick without reaching the second tick.
        let oneTick = Double.pi / 20
        let clockwise = center.withOffset(CGVector(dx: radius * sin(oneTick), dy: -radius * cos(oneTick)))
        top.press(forDuration: 0.1, thenDragTo: clockwise)
        assertDuration(26)
        clockwise.press(forDuration: 0.1, thenDragTo: top)
        assertDuration(25)

        let right = center.withOffset(CGVector(dx: radius, dy: 0))
        right.press(forDuration: 0.1, thenDragTo: top)
        right.press(forDuration: 0.1, thenDragTo: top)
        assertDuration(5)

        top.press(forDuration: 0.1, thenDragTo: clockwise)
        assertDuration(6)
        app.buttons["modeTimer"].tap()
        assertDuration(6)
        start.tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        app.buttons["finishFocus"].tap()
        app.buttons["保存して終了"].tap()
        XCTAssertTrue(app.staticTexts["目標 6分"].waitForExistence(timeout: 5))
        app.buttons["finishReflection"].tap()
        XCTAssertTrue(dial.waitForExistence(timeout: 5))
        assertDuration(6)
    }

    func testResizingKeepsDurationAndActiveSession() {
        let device = XCUIDevice.shared
        device.orientation = .portrait
        defer { device.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 10))
        app.buttons["focusDuration50"].tap()
        rotate(.landscapeLeft, app: app)
        XCTAssertTrue(app.buttons["focusDuration50"].isSelected)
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
        app.buttons["保存して終了"].tap()
        let save = app.buttons["finishReflection"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        scrollTo(save, in: app); save.tap()
        app.tabButton("ログ").tap()
        let record = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "英語、")).firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        scrollTo(record, in: app)
        record.tap()
        // A log with a video opens its video; the written record sits below it.
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 8))
        rotate(.landscapeLeft, app: app)
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 5))
        capture("adaptive-log-detail-landscape", app)
    }

    func testFocusRoomStaysOpenWhenSwipedDown() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        // The room opens out of the shutter, but only ending the session may close it.
        app.swipeDown(velocity: .fast)
        app.swipeDown()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["一時停止"].isHittable)
        XCTAssertFalse(app.buttons["startFocus"].isHittable)
        app.buttons["finishFocus"].tap()
        app.buttons["保存して終了"].tap()
        XCTAssertTrue(app.buttons["finishReflection"].waitForExistence(timeout: 8))
    }

    func testLandscapeWelcomeCanStartWithoutScrolling() {
        checkLandscapeWelcome(largeText: false)
    }

    func testLandscapeWelcomeWithLargestTextCanStartWithoutScrolling() {
        checkLandscapeWelcome(largeText: true)
    }

    func testLandscapeWelcomeWithLargestTextCanAdvanceWithoutSample() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let motion = app.buttons["welcomeMotion"]
        XCTAssertTrue(motion.waitForExistence(timeout: 10))
        motion.tap()
        rotate(.landscapeLeft, app: app)

        let next = app.buttons["introNextBeat"]
        XCTAssertTrue(next.isHittable)
        XCTAssertFalse(app.buttons["introHero"].isHittable)
        let headlines = ["勉強する手元を撮ろう", "25分の勉強が10秒の動画になる", "勉強中の友だちが見える"]
        let headline = app.staticTexts["introHeadline"]
        guard var index = headlines.firstIndex(of: headline.label) else {
            return XCTFail("The current introduction scene must have a headline")
        }
        for _ in headlines {
            XCTAssertTrue(next.isHittable)
            // In landscape XCTest can pick a point on the film for the default tap.
            next.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            index = (index + 1) % headlines.count
            let updated = NSPredicate(format: "label == %@", headlines[index])
            expectation(for: updated, evaluatedWith: headline)
            waitForExpectations(timeout: 3)
            XCTAssertEqual(next.value as? String, "\(index + 1) / \(headlines.count)")
        }
        XCTAssertTrue(app.buttons["finishOnboarding"].isHittable)
        capture("adaptive-welcome-compact-navigation", app)
    }

    private func checkLandscapeWelcome(largeText: Bool) {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let start = app.buttons["finishOnboarding"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        rotate(.landscapeLeft, app: app)
        XCTAssertTrue(start.isHittable)
        XCTAssertTrue(app.staticTexts["introHeadline"].isHittable)
        capture(largeText ? "adaptive-welcome-landscape-largest-text" : "adaptive-welcome-landscape", app)
        start.tap()
        XCTAssertTrue(app.buttons["onboardingFocusStart"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboardingFocusStart"].isHittable)
        XCTAssertTrue(app.buttons["onboardingFocusSkip"].isHittable)
        app.buttons["onboardingFocusSkip"].tap()
        finishSetupSteps(in: app)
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
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let start = app.buttons["finishOnboarding"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(start.isHittable)

        // Held, the introduction stops moving on by itself; the sample still steps through all three.
        let motion = app.buttons["welcomeMotion"]
        motion.tap()
        XCTAssertEqual(motion.label, "プレビューを再生")
        let headlines = ["勉強する手元を撮ろう", "25分の勉強が10秒の動画になる", "勉強中の友だちが見える"]
        let sample = app.buttons["introHero"], headline = app.staticTexts["introHeadline"]
        XCTAssertTrue(sample.isHittable)
        var index = Int((sample.value as? String)?.prefix(1) ?? "") ?? 0
        XCTAssertTrue((1...3).contains(index))
        for _ in 0..<3 {
            XCTAssertEqual(headline.label, headlines[index - 1])
            sample.tap()
            index = index % 3 + 1
            XCTAssertEqual(sample.value as? String, "\(index) / 3")
        }
        // Pulled sideways, the film moves one beat at a time and stops at its ends.
        for _ in 0..<3 { sample.swipeLeft() }
        XCTAssertEqual(sample.value as? String, "3 / 3")
        sample.swipeRight()
        XCTAssertEqual(sample.value as? String, "2 / 3")
        XCTAssertEqual(headline.label, headlines[1])
        XCTAssertTrue(start.isHittable)

        start.tap()
        XCTAssertTrue(app.buttons["onboardingFocusStart"].waitForExistence(timeout: 5))
        app.buttons["onboardingFocusSkip"].tap()
        finishSetupSteps(in: app)
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["focusTimer"].exists)
        app.buttons["設定"].tap()
        let replay = app.buttons["使い方を見る"]
        scrollTo(replay, in: app)
        replay.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.staticTexts["FoLogについて"].waitForExistence(timeout: 5))
    }

    func testPrepareIntentWaitsForOnboardingAndKeepsParameters() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--intent-prepare"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let welcome = app.buttons["finishOnboarding"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["開始"].exists)
        completeOnboarding(in: app)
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
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let welcome = app.buttons["finishOnboarding"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10)); completeOnboarding(in: app)
        let logs = app.tabButton("ログ")
        XCTAssertTrue(logs.waitForExistence(timeout: 5))
        XCTAssertTrue(logs.isSelected)
    }

    func testStartFinishAndPrivateReflection() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let welcome = app.buttons["finishOnboarding"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10)); completeOnboarding(in: app)
        XCTAssertFalse(welcome.waitForExistence(timeout: 3))
        app.tabButton("ホーム").tap()
        let today = XCTAttachment(screenshot: app.screenshot()); today.name = "today"; today.lifetime = .keepAlways; add(today)
        app.buttons["focusDuration50"].tap()
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        let room = XCTAttachment(screenshot: app.screenshot()); room.name = "focus-room"; room.lifetime = .keepAlways; add(room)
        app.buttons["一時停止"].tap()
        XCTAssertTrue(app.buttons["再開する"].waitForExistence(timeout: 3))
        app.buttons["再開する"].tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 5))
        app.buttons["一時停止"].tap()
        app.buttons["startBreak"].tap()
        XCTAssertTrue(app.staticTexts["休憩中"].waitForExistence(timeout: 3))
        app.buttons["再開する"].tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 5))
        app.buttons["finishFocus"].tap()
        app.buttons["保存して終了"].tap()
        openRecordDetails(in: app)
        let rating = app.buttons["reflectionRating-4"]
        XCTAssertTrue(rating.waitForExistence(timeout: 5)); scrollTo(rating, in: app); rating.tap()
        let reflection = XCTAttachment(screenshot: app.screenshot()); reflection.name = "reflection"; reflection.lifetime = .keepAlways; add(reflection)
        scrollTo(app.buttons["finishReflection"], in: app); app.buttons["finishReflection"].tap()
        app.tabButton("ログ").tap()
        assertSavedRating(in: app)
    }
    func testLeavingReturnsToPausedStudyAndKeepsIntentionalBreak() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "-focusReminderMode", "frequent", "-preferredCameraEnabled", "NO"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 10)); completeOnboarding(in: app)
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 10))

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        let resume = app.buttons["focusPauseResume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        let returnCard = app.descendants(matching: .any)["focusReturnCard"]
        XCTAssertTrue(returnCard.waitForExistence(timeout: 5))
        capture("return-to-study", app)
        resume.tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 5))
        XCTAssertFalse(returnCard.exists)

        app.buttons["一時停止"].tap()
        app.buttons["startBreak"].tap()
        XCTAssertTrue(app.staticTexts["休憩中"].waitForExistence(timeout: 3))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.staticTexts["休憩中"].waitForExistence(timeout: 5))
        XCTAssertFalse(returnCard.exists)
        app.buttons["再開する"].tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 5))
        app.buttons["一時停止"].tap()
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.buttons["再開する"].waitForExistence(timeout: 5))
        XCTAssertFalse(returnCard.exists)
        app.buttons["finishFocus"].tap(); app.buttons["保存して終了"].tap()
    }

    func testFocusSupportLevelIsChosenInSettingsAndPersists() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 10))
        app.buttons["設定"].tap()
        let support = app.buttons["focusSupportSettings"]
        scrollTo(support, in: app); support.tap()
        let off = app.buttons["supportLevel-off"], gentle = app.buttons["supportLevel-gentle"], firm = app.buttons["supportLevel-firm"]
        XCTAssertTrue(firm.waitForExistence(timeout: 5))
        XCTAssertEqual(FocusSupportLevelNames.all.filter { app.buttons["supportLevel-" + $0].exists }.count, 3)
        XCTAssertTrue(app.buttons["通知設定"].exists)
        gentle.tap()
        XCTAssertTrue(gentle.isSelected)
        capture("focus-support-settings", app)
        off.tap()
        XCTAssertTrue(off.isSelected)
        XCTAssertFalse(app.buttons["通知設定"].exists)
        XCTAssertFalse(app.switches["focusLiveActivity"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertEqual(support.value as? String, "オフ")
        support.tap()
        XCTAssertTrue(off.waitForExistence(timeout: 5))
        XCTAssertTrue(off.isSelected)
        app.buttons["supportLevel-firm"].tap()
    }

    func testRecurringScheduleSaves() {
        let app = XCUIApplication(); app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "--ui-test"]; app.launch()
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 10)); completeOnboarding(in: app)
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
        XCTAssertTrue(app.staticTexts["平日"].waitForExistence(timeout: 5))
    }
    func testLargestTextCanStartAndSave() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-preferredFocusMinutes", "25"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let welcome = app.buttons["finishOnboarding"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        scrollTo(welcome, in: app); completeOnboarding(in: app)
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        scrollTo(start, in: app); start.tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        let finish = app.buttons["finishFocus"]
        scrollTo(finish, in: app); finish.tap()
        app.buttons["保存して終了"].tap()
        openRecordDetails(in: app)
        let rating = app.buttons["reflectionRating-4"]
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        scrollTo(rating, in: app); rating.tap()
        let save = app.buttons["finishReflection"]
        scrollTo(save, in: app); save.tap()
        app.tabButton("ログ").tap()
        assertSavedRating(in: app)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "largest-text-log"; screenshot.lifetime = .keepAlways; add(screenshot)
    }
    func testSettingsPrivacyAndSetupDismissal() {
        let app = XCUIApplication(); app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "--ui-test"]; app.launch()
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 10)); completeOnboarding(in: app)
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
        let app = XCUIApplication(); app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "--ui-test", "--design-preview"]; app.launch()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 10))
        app.buttons["25分"].tap()
        capture("home", app)
        app.tabButton("ログ").tap()
        XCTAssertTrue(app.staticTexts["45分"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["英語"].exists)
        capture("logs", app)
        app.tabButton("友だち").tap()
        XCTAssertTrue(app.staticTexts["あお"].waitForExistence(timeout: 5))
        capture("friends", app)
        app.tabButton("ホーム").tap()
        app.buttons["15分"].tap()
        app.tabButton("ログ").tap()
        app.tabButton("ホーム").tap()
        XCTAssertTrue(app.buttons["15分"].isSelected)
    }
    func testLongPressDeletesALogAfterConfirming() {
        let app = XCUIApplication(); app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "--ui-test", "--design-preview", "--reset-controls"]; app.launch()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
        app.tabButton("ログ").tap()
        XCTAssertTrue(app.staticTexts["45分"].waitForExistence(timeout: 5))
        let english = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "英語、")).firstMatch
        scrollTo(english, in: app)
        english.press(forDuration: 1.2)
        let delete = app.buttons["ログを削除"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        capture("log-delete-menu", app)
        delete.tap()
        XCTAssertTrue(app.staticTexts["このログを削除？"].waitForExistence(timeout: 5))
        capture("log-delete-confirm", app)
        app.buttons["ログを削除"].firstMatch.tap()
        XCTAssertTrue(english.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["20分"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "数学、")).firstMatch.exists)
        // The tab bar folds away while the list is scrolled down.
        let home = app.tabButton("ホーム")
        for _ in 0..<3 where !home.exists { app.swipeDown() }
        home.tap()
        XCTAssertEqual(app.descendants(matching: .any)["todayFocusProgress"].value as? String, "20分、目標 60分")
    }
    func testBlockedPeopleAreReachableFromSettings() {
        let app = XCUIApplication(); app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "--ui-test", "--design-preview", "--reset-controls"]; app.launch()
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        app.buttons["設定"].tap()
        let blocked = app.buttons["blockedUsers"]
        scrollTo(blocked, in: app); blocked.tap()
        XCTAssertTrue(app.staticTexts["ゆう"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["ゆうさんのブロックを解除"].exists)
        capture("blocked-people", app)
    }
    func testSharedLogsAreManageableFromSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        app.buttons["設定"].tap()
        let sharedLogs = app.buttons["sharedLogs"]
        scrollTo(sharedLogs, in: app); sharedLogs.tap()
        let unshare = app.buttons["共有をやめる"]
        XCTAssertTrue(unshare.waitForExistence(timeout: 5))
        capture("shared-logs", app)
        unshare.tap()
        XCTAssertTrue(app.staticTexts["このログの共有をやめる？"].waitForExistence(timeout: 5))
        app.buttons["共有を取り消す"].tap()
        XCTAssertTrue(app.staticTexts["共有したログはありません"].waitForExistence(timeout: 5))
    }
    func testActivityMeaningAndGroupNavigation() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-friends"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let avatar = app.buttons["あお、勉強してる"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 10))
        capture("friends-groups", app)
        scrollTo(avatar, in: app); avatar.tap()
        XCTAssertTrue(app.alerts["いまの活動"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "勉強してる")).firstMatch.exists)
        app.alerts.buttons["閉じる"].tap()
        app.swipeDown()
        let group = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "放課後のいつメン")).firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 5)); group.tap()
        XCTAssertTrue(app.staticTexts["3人のグループ"].exists)
        capture("group", app)
        app.tabButton("ホーム").tap()
        app.buttons["設定"].tap()
        let modelSettings = app.buttons["AI自動分類"]
        XCTAssertTrue(modelSettings.waitForExistence(timeout: 5))
        scrollTo(modelSettings, in: app); modelSettings.tap()
        XCTAssertTrue(app.staticTexts["未ダウンロード"].waitForExistence(timeout: 5) || app.staticTexts["ダウンロード済み"].exists)
        XCTAssertTrue(app.buttons["installAI"].exists || app.staticTexts["準備完了"].exists)
        capture("model-install", app)
    }
    func testReflectionEstimateIsIndependentOfSelfRatingAndPersists() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-reflection"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["finishReflection"].waitForExistence(timeout: 15))
        let rating = app.buttons["reflectionRating-4"]
        XCTAssertTrue(rating.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["showFocusScore"].isEnabled)
        app.buttons["showFocusScore"].tap()
        let score = app.staticTexts["focusScore"]
        XCTAssertTrue(score.waitForExistence(timeout: 5))
        let estimate = score.label
        XCTAssertTrue(estimate.contains("%"))
        XCTAssertTrue(estimate.contains("推定"))
        app.buttons["backToRating"].tap()
        rating.tap()
        app.buttons["showFocusScore"].tap()
        XCTAssertEqual(score.label, estimate)
        capture("focus-report-rated", app)
        app.buttons["finishReflection"].tap()
        app.tabButton("ログ").tap()
        assertSavedRating(in: app)
    }

    func testStartWithoutAIAndOfferDownloadAtScoreReview() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls", "--design-no-ai"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["installAI"].exists)
        XCTAssertFalse(app.staticTexts["AIを使えません"].exists)
        app.terminate()

        app.launchArguments += ["--design-reflection"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let rating = app.buttons["reflectionRating-4"]
        XCTAssertTrue(rating.waitForExistence(timeout: 15))
        rating.tap()
        app.buttons["showFocusScore"].tap()
        let download = app.buttons["installAI"]
        XCTAssertTrue(download.waitForExistence(timeout: 5))
        XCTAssertTrue(download.isHittable)
        XCTAssertEqual(app.staticTexts["focusScore"].label, "まだ判定なし")
        XCTAssertEqual(app.descendants(matching: .any)["focusDuration"].value as? String, "20分")
        XCTAssertFalse(app.buttons["reflectionDetails"].exists)
        XCTAssertTrue(app.buttons["editReflectionClip"].isHittable)
        for term in ["モデル", "端末内AI", "オンデバイス", "LFM3-VL-2B", "MLX", "GGUF"] {
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", term)).firstMatch.exists, term)
        }
        capture("score-without-ai", app)
    }

    func testTimeControlsShareGoalStyleAndSettingsHaveNoSiriSection() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        capture("home-glass-controls", app)
        app.buttons["設定"].tap()
        XCTAssertFalse(app.staticTexts["Siriとショートカット"].exists)
        let recording = app.buttons["recordingSettings"]
        scrollTo(recording, in: app); recording.tap()
        let focus = app.sliders["focusMinutesSlider"]
        XCTAssertTrue(focus.waitForExistence(timeout: 5))
        for id in ["focusMinutesSlider", "breakMinutesSlider"] {
            XCTAssertFalse(app.buttons[id + "Increase"].exists)
            XCTAssertFalse(app.buttons[id + "Decrease"].exists)
        }
        app.buttons["集中する時間 50分"].tap()
        XCTAssertEqual(app.staticTexts["focusMinutesSliderValue"].label, "50分")
        focus.adjust(toNormalizedSliderPosition: 0)
        XCTAssertEqual(app.staticTexts["focusMinutesSliderValue"].label, "5分")
        app.buttons["集中する時間 25分"].tap()
        XCTAssertEqual(app.staticTexts["focusMinutesSliderValue"].label, "25分")
        let rest = app.sliders["breakMinutesSlider"]
        scrollTo(rest, in: app)
        rest.adjust(toNormalizedSliderPosition: 1)
        XCTAssertEqual(app.staticTexts["breakMinutesSliderValue"].label, "30分")
        app.buttons["休憩 10分"].tap()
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
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let picker = app
        XCTAssertTrue(app.buttons["focusDuration25"].waitForExistence(timeout: 15))
        for minutes in [15, 50, 25] {
            let choice = picker.buttons["\(minutes)分"]
            XCTAssertTrue(choice.isHittable); choice.tap()
            XCTAssertTrue(choice.isSelected)
            XCTAssertTrue(app.buttons["startFocus"].label.contains("\(minutes)分"))
        }
        app.tabButton("ログ").tap()
        app.tabButton("ホーム").tap()
        XCTAssertTrue(picker.buttons["25分"].isSelected)
        capture(large ? "native-duration-largest-text" : "native-duration", app)
    }

    func testHomeProgressCreditsFinishedSessionAgainstDailyGoal() {
        let app = XCUIApplication()
        // The preview has 45 recorded minutes and starts a camera-free session at 12:48.
        app.launchArguments = ["--ui-test", "--design-preview", "--design-focus", "-dailyGoal", "50"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let pause = app.buttons["一時停止"]
        XCTAssertTrue(pause.waitForExistence(timeout: 15))
        pause.tap()
        app.buttons["finishFocus"].tap()
        app.buttons["保存して終了"].tap()
        let done = app.buttons["finishReflection"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()

        let progress = app.descendants(matching: .any)["todayFocusProgress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        let credited = NSPredicate { element, _ in
            guard let value = (element as? XCUIElement)?.value as? String,
                  let minutes = Int(value.prefix(while: \.isNumber)) else { return false }
            return minutes >= 57 && value.hasSuffix("目標達成")
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: credited, object: progress)], timeout: 5),
                       .completed)
        capture("home-progress-goal", app)
    }

    func testDurationDragSnapsOnlyOnRelease() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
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

    func testHomeHighlightsCustomDurationAndStartsThatGoal() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls", "-preferredFocusMinutes", "40"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let custom = app.buttons["focusDuration40"]
        XCTAssertTrue(custom.waitForExistence(timeout: 15))
        XCTAssertTrue(custom.isSelected)
        XCTAssertFalse(app.buttons["focusDuration25"].isSelected)
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.label.contains("40分"))
        capture("home-custom-40", app)
        start.tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["40分"].exists)
    }

    func testFocusRoomShowsGoalReachedAndKeepsRecordingTime() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls", "--design-focus", "--design-focus-target"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let timer = app.staticTexts["focusTimer"]
        XCTAssertTrue(timer.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "focusTargetReached").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["時間だけ記録"].exists)
        XCTAssertTrue(app.buttons["一時停止"].isEnabled)
        let reachedTime = timer.label
        expectation(for: NSPredicate(format: "label != %@", reachedTime), evaluatedWith: timer)
        waitForExpectations(timeout: 5)
        capture("focus-keeps-going", app)
    }

    func testSchedulesSortByMinuteWithinTheSameHour() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls", "--design-schedules"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        let schedules = app.buttons["予定"]
        XCTAssertTrue(schedules.waitForExistence(timeout: 15))
        schedules.tap()
        let early = app.staticTexts["19:00"]
        let late = app.staticTexts["19:30"]
        XCTAssertTrue(early.waitForExistence(timeout: 5))
        XCTAssertTrue(late.exists)
        XCTAssertLessThan(early.frame.minY, late.frame.minY)
        capture("schedules-by-minute", app)
    }

    func testProfileCardOpensSystemShareSheet() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "--ui-test", "--design-preview"]
        app.launch()
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 10))
        app.buttons["設定"].tap()
        let share = app.buttons["shareProfileCard"]
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        share.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 8))
        sleep(1)
        capture("profile-share", app)
    }

    func testDurationSelectionAndGoalDialsPersistIndependentDrafts() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["15分"].waitForExistence(timeout: 15))
        app.buttons["15分"].tap()
        XCTAssertTrue(app.buttons["15分"].isSelected)
        let from = app.buttons["15分"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = app.buttons["focusDuration50"].coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: to)
        XCTAssertEqual(["15分", "25分", "50分"].filter { app.buttons[$0].isSelected }.count, 1)
        app.buttons["focusDuration50"].tap()
        XCTAssertTrue(app.buttons["focusDuration50"].isSelected)
        capture("home-glass-duration", app)
        app.buttons["設定"].tap()
        let daily = app.buttons["dailyGoalValue"]
        let weekly = app.buttons["weeklyGoalValue"]
        XCTAssertTrue(daily.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["shareProfileCard"].exists)
        capture("settings-goal-dial-initial", app)
        let dial = app.descendants(matching: .any)["settingsGoalDial"].firstMatch
        let initial = daily.value as? String
        dial.swipeLeft(velocity: .slow)
        XCTAssertNotEqual(daily.value as? String, initial)
        app.buttons["goalPreset-90"].tap()
        XCTAssertTrue(app.buttons["saveGoals"].isEnabled)
        weekly.tap()
        app.buttons["goalPreset-600"].tap()
        daily.tap()
        XCTAssertTrue(app.buttons["goalPreset-90"].isSelected)
        app.buttons["saveGoals"].tap()
        XCTAssertFalse(app.buttons["saveGoals"].isEnabled)
        capture("settings-goal-dial", app)
        app.buttons["閉じる"].tap()
        app.buttons["設定"].tap()
        XCTAssertTrue(app.buttons["goalPreset-90"].isSelected)
        weekly.tap()
        XCTAssertTrue(app.buttons["goalPreset-600"].isSelected)
        app.buttons["goalPreset-1200"].tap()
        app.buttons["閉じる"].tap()
        app.buttons["設定"].tap()
        weekly.tap()
        XCTAssertTrue(app.buttons["goalPreset-600"].isSelected)

    }

    func testGroupEmojiPresetsAndCustomEmoji() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-friends"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["createGroup"].waitForExistence(timeout: 15))
        app.buttons["createGroup"].tap()
        let icon = app.buttons["chooseGroupEmoji"]
        XCTAssertTrue(icon.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["🔤"].exists)
        XCTAssertGreaterThan(icon.frame.minY, 80)
        capture("group-centered-dialog", app)
        app.buttons["editGroupName"].tap()
        let name = app.textFields["groupNameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 5)); name.tap(); name.typeText("放課後")
        app.buttons["finishGroupName"].tap()
        XCTAssertTrue(app.buttons["editGroupName"].label.contains("放課後"))
        app.buttons["chooseGroupEmoji"].tap()
        XCTAssertTrue(app.buttons["🔤"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["📐"].exists)
        app.buttons["🌱を外す"].tap()
        app.buttons["📐"].tap()
        app.buttons["applyGroupIcons"].tap()
        XCTAssertEqual(app.buttons["chooseGroupEmoji"].value as? String, "📐")
        app.buttons["chooseGroupEmoji"].tap()
        app.buttons["enterCustomGroupEmoji"].tap()
        let custom = app.textFields["customGroupEmoji"]
        custom.tap(); custom.typeText("🦦")
        custom.typeText("🐳")
        XCTAssertEqual(custom.value as? String, "🐳")
        app.buttons["finishGroupEmoji"].tap()
        app.buttons["🔤"].tap()
        XCTAssertFalse(app.buttons["enterCustomGroupEmoji"].isEnabled)
        app.buttons["applyGroupIcons"].tap()
        app.buttons["chooseGroupFriends"].tap()
        app.buttons["あお"].tap()
        XCTAssertTrue(app.buttons["あお"].isSelected)
        app.buttons["finishGroupFriends"].tap()
        XCTAssertTrue(app.buttons["chooseGroupFriends"].label.contains("1人"))
        XCTAssertEqual(app.buttons["chooseGroupEmoji"].value as? String, "📐🐳🔤")
        XCTAssertFalse(app.buttons["submitCreateGroup"].isEnabled) // Preview never writes to the service.
        capture("group-custom-emoji", app)
    }

    func testGroupCreationOffersOnlySupportedEmojiOnLegacyBackend() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-friends", "--design-legacy-group-emoji"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["createGroup"].waitForExistence(timeout: 15))
        app.buttons["createGroup"].tap()
        let icon = app.buttons["chooseGroupEmoji"]
        XCTAssertTrue(icon.waitForExistence(timeout: 5))
        XCTAssertEqual(icon.value as? String, "🌱")
        icon.tap()
        XCTAssertTrue(app.buttons["🌱"].waitForExistence(timeout: 5))
        for emoji in ["📚", "☀️", "🎨", "🚀", "🎧"] { XCTAssertTrue(app.buttons[emoji].exists) }
        XCTAssertFalse(app.buttons["enterCustomGroupEmoji"].exists)
        XCTAssertFalse(app.buttons["📐"].exists)
        capture("group-production-emoji", app)
    }

    func testFriendCodeUsesSeparateCenteredPage() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-friends"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["addFriend"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.switches["活動を共有"].exists)
        app.buttons["addFriend"].tap()
        XCTAssertTrue(app.buttons["enterInviteCode"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["inviteCodeField"].exists)
        capture("friend-centered-dialog", app)
        app.buttons["enterInviteCode"].tap()
        let field = app.textFields["inviteCodeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("A123456789BC")
        XCTAssertTrue(app.buttons["acceptInviteCode"].isHittable)
        capture("friend-code-keyboard", app)
        app.buttons["戻る"].tap()
        app.buttons["showFriendQR"].tap()
        XCTAssertTrue(app.staticTexts["A123456789BC"].waitForExistence(timeout: 5))
        capture("friend-qr-dialog", app)
        app.buttons["戻る"].tap()
        app.buttons["enterInviteCode"].tap()
        XCTAssertEqual(app.textFields["inviteCodeField"].value as? String, "A123456789BC")
        app.buttons["閉じる"].tap()
        XCTAssertTrue(app.buttons["createGroup"].waitForExistence(timeout: 5))
    }

    func testSocialDialogsInLandscape() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-friends"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["createGroup"].waitForExistence(timeout: 15))
        app.buttons["createGroup"].tap()
        XCTAssertTrue(app.buttons["chooseGroupEmoji"].waitForExistence(timeout: 5))
        rotate(.landscapeLeft, app: app)
        XCTAssertTrue(app.buttons["submitCreateGroup"].isHittable)
        app.buttons["chooseGroupEmoji"].tap()
        XCTAssertTrue(app.buttons["enterCustomGroupEmoji"].isHittable)
        app.buttons["戻る"].tap()
        app.buttons["閉じる"].tap()
        rotate(.portrait, app: app)
        app.buttons["addFriend"].tap()
        app.buttons["showFriendQR"].tap()
        rotate(.landscapeLeft, app: app)
        XCTAssertTrue(app.staticTexts["A123456789BC"].isHittable)
        XCTAssertTrue(app.buttons["新しいコード"].isHittable)
        XCTAssertTrue(app.buttons["閉じる"].isHittable)
        XCTAssertTrue(app.frame.contains(app.buttons["閉じる"].frame))
        // App-region captures are cropped incorrectly after rotation on this runtime.
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "friend-qr-landscape-screen"; shot.lifetime = .keepAlways; add(shot)
    }

    func testGroupMemberPagesWithLargeText() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-friends", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["createGroup"].waitForExistence(timeout: 15))
        app.buttons["createGroup"].tap()
        XCTAssertTrue(app.buttons["chooseGroupFriends"].waitForExistence(timeout: 5))
        app.buttons["chooseGroupFriends"].tap()
        XCTAssertTrue(app.buttons["あお"].waitForExistence(timeout: 5))
        app.buttons["あお"].tap()
        app.buttons["次のページ"].tap()
        XCTAssertTrue(app.buttons["はる"].waitForExistence(timeout: 5))
        app.buttons["はる"].tap()
        app.buttons["前のページ"].tap()
        XCTAssertTrue(app.buttons["あお"].isSelected)
        XCTAssertTrue(app.buttons["finishGroupFriends"].isHittable)
        capture("group-members-largest-text", app)
    }

    func testGoalDialInDarkAppearance() {
        let app = XCUIApplication()
        let previous = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = previous }
        XCUIDevice.shared.appearance = .dark
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        app.buttons["設定"].tap()
        let preset = app.buttons["goalPreset-120"]
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        preset.tap()
        app.buttons["saveGoals"].tap()
        capture("settings-goals-dark", app)
        let sharing = app.switches["sharePresenceSetting"]
        scrollTo(sharing, in: app)
        XCTAssertTrue(sharing.isHittable)
        let privacy = app.buttons["プライバシー"]
        scrollTo(privacy, in: app)
        XCTAssertTrue(privacy.isHittable)
        capture("settings-lower-dark", app)
    }

    func testLargestTextGoalControlsRemainReachable() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--reset-controls", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + app.launchArguments
        app.launch()
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        app.buttons["設定"].tap()
        let daily = app.buttons["goalPreset-90"]
        scrollTo(daily, in: app)
        daily.tap()
        let save = app.buttons["saveGoals"]
        scrollTo(save, in: app); save.tap()
        capture("goals-largest-text-daily", app)
        let weekly = app.buttons["weeklyGoalValue"]
        for _ in 0..<6 where !weekly.isHittable { app.swipeDown() }
        XCTAssertTrue(weekly.isHittable); weekly.tap()
        let preset = app.buttons["goalPreset-600"]
        scrollTo(preset, in: app); preset.tap()
        scrollTo(save, in: app); save.tap()
        capture("goals-largest-text-weekly", app)

    }

    private func completeOnboarding(in app: XCUIApplication) {
        let introNext = app.buttons["finishOnboarding"]
        XCTAssertTrue(introNext.waitForExistence(timeout: 10))
        introNext.tap()
        let focusSkip = app.buttons["onboardingFocusSkip"]
        XCTAssertTrue(focusSkip.waitForExistence(timeout: 5))
        focusSkip.tap()
        finishSetupSteps(in: app)
    }

    private func finishSetupSteps(in app: XCUIApplication) {
        let skip = app.buttons["onboardingSkip"], next = app.buttons["onboardingNext"]
        for _ in 0..<2 {
            XCTAssertTrue(skip.waitForExistence(timeout: 5) || next.waitForExistence(timeout: 1))
            (skip.exists ? skip : next).tap()
        }
        for id in ["onboardingNext", "onboardingNext", "onboardingStart"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
        }
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    private func assertSavedRating(in app: XCUIApplication) {
        // A navigation link exposes the session's title, score and rating as a single label.
        let ratedRow = app.buttons.matching(identifier: "savedSession")
            .matching(NSPredicate(format: "label CONTAINS %@", "いい感じ")).firstMatch
        XCTAssertTrue(app.navigationBars["ログ"].waitForExistence(timeout: 5))
        for _ in 0..<4 where !ratedRow.exists { app.swipeUp() }
        XCTAssertTrue(ratedRow.waitForExistence(timeout: 5))
    }

    private func openRecordDetails(in app: XCUIApplication) {
        if app.buttons["showFocusScore"].waitForExistence(timeout: 5) { return }
        let details = app.buttons["ログを見る"]
        scrollTo(details, in: app)
        details.tap()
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

private enum FocusSupportLevelNames {
    static let all = ["off", "gentle", "firm"]
}
