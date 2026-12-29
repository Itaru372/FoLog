import XCTest

// Walks to a screen and saves what it looks like, for design review.
// Skipped in a normal test run; set TEST_RUNNER_FOLOG_SHOTS to a folder to use it.
final class DesignCaptureUITests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var folder: URL!

    override func setUpWithError() throws {
        let path = ProcessInfo.processInfo.environment["FOLOG_SHOTS"]
        try XCTSkipUnless(path != nil, "Design captures run only when a folder is given.")
        folder = URL(fileURLWithPath: path!)
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image); attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
        try? image.pngRepresentation.write(to: folder.appendingPathComponent(name + ".png"))
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments.contains("-AppleLanguages") ? arguments : ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + arguments
        app.launch()
        return app
    }

    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    func testAdaptiveStudyFlow() {
        let base = ["--ui-test", "--design-preview", "--reset-controls",
                    "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        var app = launch(base)
        XCTAssertTrue(app.buttons["dailyClip"].waitForExistence(timeout: 15))
        sleep(1); shot("en-home")
        app.terminate()
        let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app = launch(base + large)
        XCTAssertTrue(app.buttons["modeTimer"].waitForExistence(timeout: 15))
        sleep(1); shot("en-home-large")
        app.buttons["modeTimer"].tap()
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        app.buttons["focusPauseResume"].tap()
        XCTAssertTrue(app.buttons["startBreak"].waitForExistence(timeout: 5))
        sleep(1); shot("en-pause-large")
        app.buttons["finishFocus"].tap()
        app.buttons["Save & End"].tap()
        XCTAssertTrue(app.buttons["finishReflection"].waitForExistence(timeout: 10))
        sleep(1); shot("en-finished-large")
        let rating = app.buttons["reflectionRating-4"]
        for _ in 0..<3 where !rating.isHittable { app.swipeUp() }
        rating.tap()
        XCTAssertTrue(rating.isSelected)
        XCTAssertTrue(app.buttons["finishReflection"].isHittable)
        app.buttons["finishReflection"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
        app.terminate()
        app = launch(base + ["--design-reflection"])
        XCTAssertTrue(app.buttons["watchClipFirst"].waitForExistence(timeout: 15))
        sleep(1); shot("en-reflection")
        app.buttons["watchClipFirst"].tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
        app.buttons["backToRating"].tap()
        XCTAssertTrue(app.buttons["watchClipFirst"].waitForExistence(timeout: 5))
    }

    func testStudyFlow() {
        let base = ["--ui-test", "--reset-controls"]
        var app = launch(base)
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 15))
        sleep(1); shot("01-intro")
        app.buttons["finishOnboarding"].tap()
        XCTAssertTrue(app.buttons["onboardingFocusStart"].waitForExistence(timeout: 5))
        sleep(1); shot("01b-first-focus")
        app.buttons["onboardingFocusSkip"].tap()
        let skip = app.buttons["onboardingSkip"], next = app.buttons["onboardingNext"]
        for _ in 0..<2 {
            XCTAssertTrue(skip.waitForExistence(timeout: 5) || next.waitForExistence(timeout: 1))
            (skip.exists ? skip : next).tap()
        }
        for id in ["onboardingNext", "onboardingNext", "onboardingStart"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 5))
            app.buttons[id].tap()
        }
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 8))
        sleep(1); shot("02-new-home")
        app.terminate()
        app = launch(base + ["--design-preview"])
        XCTAssertTrue(app.buttons["dailyClip"].waitForExistence(timeout: 15))
        sleep(1); shot("03-home")
        app.buttons["modeTimer"].tap()
        app.buttons["focusDuration50"].tap()
        sleep(1); shot("04-timer-home")
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        sleep(2); shot("05-timer")
        app.buttons["dimDisplay"].tap()
        sleep(1); shot("06-dim")
        app.buttons["focusPauseResume"].tap()
        sleep(1); shot("07-paused")
        app.buttons["startBreak"].tap()
        sleep(1); shot("08-break")
        app.buttons["finishFocus"].tap()
        app.buttons["保存して終了"].tap()
        sleep(2); shot("09-time-saved")
        app.buttons["finishReflection"].tap()
        app.tabButton("ログ").tap()
        sleep(1); shot("10-logs")
        app.buttons["playWeek"].tap()
        sleep(2); shot("11-week")
        app.terminate()
        app = launch(base + ["--design-preview", "--design-friends", "--design-cards"])
        XCTAssertTrue(app.buttons["addFriend"].waitForExistence(timeout: 15))
        sleep(1); shot("12-friends")
    }

    // MARK: After a session

    func testReflection() {
        let app = launch(["--ui-test", "--design-preview", "--reset-controls", "--design-reflection"])
        let rating = app.buttons["reflectionRating-4"]
        XCTAssertTrue(rating.waitForExistence(timeout: 15))
        sleep(1); shot("reflection-1-empty")
        rating.tap(); sleep(1); shot("reflection-2-rated")
        app.buttons["showFocusScore"].tap(); sleep(2); shot("reflection-3-score")
        app.buttons["editReflectionClip"].tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
        sleep(1); shot("reflection-4-clip")
        app.swipeUp(); sleep(1); shot("reflection-5-clip-lower")
    }

    func testScoreModelPrompt() {
        let base = ["--ui-test", "--design-preview", "--reset-controls", "--design-reflection", "--design-no-ai"]
        for loading in [false, true] {
            let app = launch(base + (loading ? ["--design-ai-downloading"] : []))
            let rating = app.buttons["reflectionRating-4"]
            XCTAssertTrue(rating.waitForExistence(timeout: 15))
            rating.tap()
            app.buttons["showFocusScore"].tap()
            let control = app.buttons[loading ? "ダウンロードを中断" : "installAI"]
            XCTAssertTrue(control.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["reflectionDetails"].exists)
            sleep(1)
            shot(loading ? "score-downloading" : "score-no-ai")
            app.terminate()
        }
    }

    func testRecordingSheets() {
        let base = ["--ui-test", "--design-preview", "--reset-controls"]
        var app = launch(base + ["--design-schedules"])
        XCTAssertTrue(app.buttons["予定"].waitForExistence(timeout: 15))
        app.buttons["予定"].tap()
        XCTAssertTrue(app.buttons["予定を追加"].waitForExistence(timeout: 5))
        sleep(1); shot("schedules")
        app.buttons["予定を追加"].tap()
        XCTAssertTrue(app.textFields["予定の名前"].waitForExistence(timeout: 5))
        sleep(1); shot("schedule-editor")
        app.terminate()

        app = launch(base + ["--design-no-ai", "--design-ai-downloading"])
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        app.buttons["設定"].tap()
        app.swipeUp()
        app.buttons["recordingSettings"].tap()
        XCTAssertTrue(app.sliders["focusMinutesSlider"].waitForExistence(timeout: 5))
        sleep(1); shot("recording")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["AI自動分類"].tap()
        XCTAssertTrue(app.buttons["ダウンロードを中断"].waitForExistence(timeout: 5))
        sleep(1); shot("settings-downloading")
        app.terminate()
    }

    func testLargestText() {
        let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        var app = launch(["--ui-test", "--design-preview", "--reset-controls", "--design-reflection"] + large)
        let rating = app.buttons["reflectionRating-4"]
        XCTAssertTrue(rating.waitForExistence(timeout: 15))
        sleep(1); shot("large-1-reflection")
        for _ in 0..<6 where !rating.isHittable { app.swipeUp() }
        shot("large-2-reflection-scrolled")
        rating.tap(); sleep(1); shot("large-3-reflection-rated")
        app.buttons["showFocusScore"].tap(); sleep(2); shot("large-4-score")
        app.buttons["finishReflection"].firstMatch.tap(); sleep(1)
        app.tabButton("ログ").tap(); sleep(1); shot("large-5-logs")
        app.swipeUp(); sleep(1); shot("large-6-logs-lower")
        app.swipeDown(); sleep(1)
        app.tabButton("友だち").tap(); sleep(1); shot("large-7-friends")
        app.terminate()
        app = launch(["--ui-test", "--design-preview", "--reset-controls"] + large)
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        app.buttons["設定"].tap(); sleep(1); shot("large-8-settings")
    }

    func testClip() {
        let app = launch(["--ui-test", "--design-preview", "--reset-controls"])
        XCTAssertTrue(app.buttons["dailyClip"].waitForExistence(timeout: 15))
        app.buttons["dailyClip"].tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
        sleep(1); shot("clip-1-day")
        app.swipeUp(); sleep(1); shot("clip-2-day-lower")
        app.buttons["英語、25分"].tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
        app.buttons["clipLike"].tap()
        sleep(1); shot("clip-3-single-liked")
        app.swipeUp(); sleep(1); shot("clip-4-single-lower")
    }

    // MARK: Friends, dialogs, settings, welcome

    func testFriends() {
        let app = launch(["--ui-test", "--design-preview", "--reset-controls", "--design-friends", "--design-cards"])
        XCTAssertTrue(app.buttons["createGroup"].waitForExistence(timeout: 15))
        sleep(1); shot("friends-1")
        app.swipeUp(); sleep(1); shot("friends-2-lower")
        app.swipeDown(); sleep(1)
        app.buttons["friendList"].tap(); sleep(1); shot("friends-3-list")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let group = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "放課後のいつメン")).firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 5)); group.tap(); sleep(1); shot("friends-4-group")
    }

    func testPromoScreens() {
        var app = launch(["--ui-test", "--design-preview", "--reset-controls"])
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
        sleep(1); shot("promo-home")
        app.buttons["dailyClip"].tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
        app.buttons["英語、25分"].tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
        sleep(1); shot("promo-clip-english")
        app.terminate()

        app = launch(["--ui-test", "--design-preview", "--reset-controls", "--design-reflection", "--design-reflection-english"])
        let rating = app.buttons["reflectionRating-4"]
        XCTAssertTrue(rating.waitForExistence(timeout: 15))
        rating.tap(); sleep(1)
        app.buttons["showFocusScore"].tap(); sleep(2); shot("promo-score-english")
        app.buttons["editReflectionClip"].tap()
        XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
        sleep(1); shot("promo-clip-english-clean")
        app.terminate()

        app = launch(["--ui-test", "--design-preview", "--reset-controls", "--design-friends", "--design-cards"])
        XCTAssertTrue(app.buttons["createGroup"].waitForExistence(timeout: 15))
        sleep(1); shot("promo-friends-cards")
        app.swipeUp(); sleep(1); shot("promo-friends-cards-lower")
        app.terminate()
    }

    func testDialogs() {
        let app = launch(["--ui-test", "--design-preview", "--reset-controls", "--design-friends"])
        XCTAssertTrue(app.buttons["addFriend"].waitForExistence(timeout: 15))
        app.buttons["addFriend"].tap()
        XCTAssertTrue(app.buttons["showFriendQR"].waitForExistence(timeout: 5)); sleep(1); shot("dialog-1-add")
        app.buttons["showFriendQR"].tap(); sleep(1); shot("dialog-2-qr")
        app.buttons["戻る"].tap(); app.buttons["enterInviteCode"].tap(); sleep(1); shot("dialog-3-code")
        app.buttons["閉じる"].tap()
        app.buttons["createGroup"].tap()
        XCTAssertTrue(app.buttons["chooseGroupFriends"].waitForExistence(timeout: 5)); sleep(1); shot("dialog-4-group")
        app.buttons["chooseGroupFriends"].tap(); app.buttons["あお"].tap(); sleep(1); shot("dialog-5-group-friends")
        app.buttons["finishGroupFriends"].tap()
        app.buttons["chooseGroupEmoji"].tap(); sleep(1); shot("dialog-6-group-emoji")
        app.buttons["戻る"].tap(); sleep(1); shot("dialog-7-group-filled")
    }

    func testInvite() {
        let app = launch(["--ui-test", "--design-preview", "--reset-controls", "--design-invite"])
        XCTAssertTrue(app.buttons["passkeySignIn"].waitForExistence(timeout: 15) || app.buttons["パスキーでログイン"].waitForExistence(timeout: 5))
        sleep(1); shot("invite-1")
    }

    func testSignIn() {
        let app = launch(["--ui-test", "-onboarded", "YES"])
        if app.buttons["finishOnboarding"].waitForExistence(timeout: 8) {
            app.buttons["finishOnboarding"].tap()
            if app.buttons["onboardingFocusSkip"].waitForExistence(timeout: 5) {
                app.buttons["onboardingFocusSkip"].tap()
                let skip = app.buttons["onboardingSkip"], next = app.buttons["onboardingNext"]
                for _ in 0..<2 { (skip.exists ? skip : next).tap() }
                for id in ["onboardingNext", "onboardingNext", "onboardingStart"] {
                    if app.buttons[id].waitForExistence(timeout: 5) { app.buttons[id].tap() }
                }
            }
        }
        app.tabButton("友だち").tap()
        sleep(2); shot("signin-1")
    }

    func testSettings() {
        let app = launch(["--ui-test", "--design-preview", "--reset-controls"])
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        app.buttons["設定"].tap(); sleep(1); shot("settings-1")
        app.swipeUp(); sleep(1); shot("settings-2-lower")
        app.swipeDown(); sleep(1)
        app.buttons["プロフィールを編集"].tap(); sleep(1); shot("settings-3-profile")
        app.buttons["閉じる"].firstMatch.tap(); sleep(1)
        app.swipeUp()
        app.buttons["recordingSettings"].tap(); sleep(1); shot("settings-4-recording")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["focusSupportSettings"].tap(); sleep(1); shot("settings-5-support")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["AI自動分類"].tap(); sleep(1); shot("settings-6-ai")
    }

    func testWelcome() {
        let app = launch(["--ui-test", "--reset-controls"])
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 15))
        // Held still, each beat shows how its small story ends and stays there to be captured.
        app.buttons["welcomeMotion"].tap()
        let sample = app.buttons["introHero"]
        for _ in 0..<3 where sample.value as? String != "1 / 3" { sample.tap() }
        sleep(1); shot("welcome-1-shoot")
        sample.tap(); sleep(1); shot("welcome-2-keep")
        sample.tap(); sleep(1); shot("welcome-3-friends")
        app.buttons["finishOnboarding"].tap(); sleep(1); shot("welcome-3b-focus")
        app.buttons["onboardingFocusSkip"].tap(); sleep(1); shot("welcome-4-name")
        // A name kept from an earlier run is cleared from its end before typing.
        let name = app.textFields["onboardingName"]
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        if let old = name.value as? String, old != "ニックネーム" { name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
        name.typeText("あお"); sleep(1); shot("welcome-5-name-typing")
        name.typeText("\n"); sleep(1)
        app.buttons["みどり"].tap(); sleep(1); shot("welcome-6-name-colour")
        app.buttons["onboardingNext"].tap(); sleep(2); shot("welcome-7-ai")
        app.buttons["onboardingSkip"].tap(); sleep(1); shot("welcome-7b-support")
        app.buttons["supportLevel-gentle"].tap(); sleep(1)
        app.buttons["onboardingNext"].tap(); sleep(1); shot("welcome-8-goal")
        app.descendants(matching: .any)["onboardingGoal"].swipeLeft(); sleep(1); shot("welcome-9-goal-turned")
        app.buttons["onboardingNext"].tap(); sleep(2); shot("welcome-10-ready")
        app.buttons["onboardingStart"].tap(); sleep(2); shot("welcome-11-home")
    }

    // The states of the AI step that only a download would reach, and the tour replayed from settings.
    func testWelcomeStates() {
        var app = launch(["--ui-test", "--onboarding-step", "model", "--design-ai-downloading"])
        XCTAssertTrue(app.buttons["onboardingNext"].waitForExistence(timeout: 15))
        sleep(2); shot("welcome-state-1-ai-downloading")
        app.buttons["onboardingNext"].tap(); sleep(1); shot("welcome-state-1b-support-while-downloading")
        app.buttons["onboardingNext"].tap(); sleep(1); shot("welcome-state-2-goal-while-downloading")
        app.buttons["onboardingNext"].tap(); sleep(2); shot("welcome-state-3-ready-while-downloading")
        app.terminate()
        app = launch(["--ui-test", "--onboarding-step", "model", "--design-ai-installed"])
        XCTAssertTrue(app.buttons["onboardingNext"].waitForExistence(timeout: 15))
        sleep(2); shot("welcome-state-4-ai-ready")
        app.terminate()
        app = launch(["--ui-test", "--design-preview", "--reset-controls"])
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        app.buttons["設定"].tap(); app.swipeUp()
        app.buttons["使い方を見る"].tap()
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 5))
        sleep(3); shot("welcome-state-5-replay")
        app.buttons["finishOnboarding"].tap(); sleep(2); shot("welcome-state-6-back-in-settings")
    }

    func testWelcomeLargestText() {
        let app = launch(["--ui-test", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 15))
        // A step is put off when nothing is entered yet, and moved on from when a name was kept from an earlier run.
        let skip = app.buttons["onboardingSkip"], next = app.buttons["onboardingNext"]
        sleep(3); shot("welcome-large-1-intro")
        app.buttons["finishOnboarding"].tap(); sleep(1); shot("welcome-large-1b-focus")
        app.buttons["onboardingFocusSkip"].tap(); sleep(1); shot("welcome-large-2-name")
        app.swipeUp(); sleep(1); shot("welcome-large-3-name-lower")
        (skip.exists ? skip : next).tap(); sleep(2); shot("welcome-large-4-ai")
        app.swipeUp(); sleep(1); shot("welcome-large-5-ai-lower")
        (skip.exists ? skip : next).tap(); sleep(1); shot("welcome-large-5b-support")
        app.swipeUp(); sleep(1); shot("welcome-large-5c-support-lower")
        next.tap(); sleep(1); shot("welcome-large-6-goal")
        next.tap(); sleep(2); shot("welcome-large-7-ready")
    }

    func testWelcomeLandscape() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch(["--ui-test", "--reset-controls"])
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 15))
        XCUIDevice.shared.orientation = .landscapeLeft
        let skip = app.buttons["onboardingSkip"], next = app.buttons["onboardingNext"]
        app.buttons["welcomeMotion"].tap()
        let sample = app.buttons["introHero"]
        for _ in 0..<3 where sample.value as? String != "1 / 3" { sample.tap() }
        sleep(1); shot("welcome-landscape-1-shoot")
        sample.tap(); sleep(1); shot("welcome-landscape-2-keep")
        sample.tap(); sleep(1); shot("welcome-landscape-3-friends")
        app.buttons["finishOnboarding"].tap(); sleep(1); shot("welcome-landscape-3b-focus")
        app.buttons["onboardingFocusSkip"].tap(); sleep(1); shot("welcome-landscape-4-name")
        (skip.exists ? skip : next).tap(); sleep(2); shot("welcome-landscape-5-ai")
        (skip.exists ? skip : next).tap(); sleep(1); shot("welcome-landscape-5b-support")
        next.tap(); sleep(1); shot("welcome-landscape-6-goal")
        next.tap(); sleep(2); shot("welcome-landscape-7-ready")
    }

    // MARK: Focus support

    // The levels in settings and the first-launch support step.
    func testSupport() {
        var app = launch(["--ui-test", "--design-preview", "--reset-controls"])
        XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 15))
        app.buttons["設定"].tap(); app.swipeUp()
        app.buttons["focusSupportSettings"].tap(); sleep(1); shot("support-1-settings")
        app.buttons["supportLevel-gentle"].tap(); sleep(1); shot("support-2-settings-gentle")
        app.buttons["supportLevel-firm"].tap()
        app.terminate()
        app = launch(["--ui-test", "--onboarding-step", "support"])
        XCTAssertTrue(app.buttons["supportLevel-firm"].waitForExistence(timeout: 15))
        sleep(2); shot("support-3-welcome")
        app.buttons["supportLevel-gentle"].tap(); sleep(1); shot("support-4-welcome-gentle")
        app.buttons["supportLevel-firm"].tap()
    }

    // MARK: Live Activity

    func testIsland() {
        let app = launch(["--ui-test", "--design-preview", "--reset-controls"])
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        sleep(3)
        captureIsland("away")
        app.activate()
        let resume = app.buttons["focusPauseResume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5)); resume.tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 5)); resume.tap()
        XCTAssertTrue(app.buttons["startBreak"].waitForExistence(timeout: 5))
        app.buttons["startBreak"].tap()
        // Long enough for the break's ticks to visibly advance on their own.
        XCUIDevice.shared.press(.home)
        sleep(40)
        app.activate(); sleep(1)
        captureIsland("rest")
        app.activate()
        XCTAssertTrue(resume.waitForExistence(timeout: 5)); resume.tap()
        sleep(1); resume.tap()
        sleep(1)
        captureIsland("paused")
        app.terminate()
    }

    // Half-way through a session, caught before the app reports that it was left.
    func testIslandMidway() {
        let app = launch(["--ui-test", "--design-preview", "--reset-controls", "--design-focus"])
        XCTAssertTrue(app.buttons["focusPauseResume"].waitForExistence(timeout: 15))
        sleep(2)
        XCUIDevice.shared.press(.home)
        shot("island-midway-1-compact")
        sleep(3)
        shot("island-midway-2-compact-away")
        point(0.5, 0.035).press(forDuration: 1.0)
        sleep(1)
        shot("island-midway-3-expanded")
        app.terminate()
    }

    func testLocalizationScreens() {
        for (lang, locale) in [("en", "en_US"), ("ja", "ja_JP")] {
            let base = ["-AppleLanguages", "(\(lang))", "-AppleLocale", locale, "--ui-test", "-folog.profile.local.name", ""]
            let preview = base + ["--design-preview", "--reset-controls"]
            let isJa = lang == "ja"

            var app = launch(base)
            XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 15))
            sleep(1); shot("loc-\(lang)-1-onboarding")
            app.terminate()

            app = launch(preview)
            XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
            sleep(1); shot("loc-\(lang)-2-home")
            app.buttons["startFocus"].tap()
            XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
            sleep(1); shot("loc-\(lang)-3-focus")
            app.terminate()

            app = launch(preview + ["--design-reflection"])
            let rating = app.buttons["reflectionRating-4"]
            XCTAssertTrue(rating.waitForExistence(timeout: 15))
            rating.tap(); sleep(1); shot("loc-\(lang)-4-reflection")
            app.buttons["showFocusScore"].tap(); sleep(2); shot("loc-\(lang)-5-score")
            app.terminate()

            app = launch(preview)
            XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
            app.tabButton(isJa ? "ログ" : "Logs").tap(); sleep(1); shot("loc-\(lang)-6-logs")
            app.tabButton(isJa ? "ホーム" : "Home").tap()
            if app.buttons["dailyClip"].waitForExistence(timeout: 5) {
                app.buttons["dailyClip"].tap()
                XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
                sleep(1); shot("loc-\(lang)-6b-clip")
            }
            app.terminate()

            app = launch(preview + ["--design-friends", "--design-cards"])
            XCTAssertTrue(app.buttons["addFriend"].waitForExistence(timeout: 15))
            sleep(1); shot("loc-\(lang)-7-friends")
            app.tabButton(isJa ? "ホーム" : "Home").tap()
            app.buttons[isJa ? "設定" : "Settings"].tap(); sleep(1); shot("loc-\(lang)-8-settings")
            app.terminate()
        }
    }

    func testIPadScreens() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let preview = ["--ui-test", "--design-preview", "--reset-controls"]

        func tapTab(_ title: String, in app: XCUIApplication) {
            let button = app.tabButton(title)
            if button.waitForExistence(timeout: 3) { button.tap() }
        }

        for (tag, orientation) in [("portrait", UIDeviceOrientation.portrait), ("landscape", UIDeviceOrientation.landscapeLeft)] {
            XCUIDevice.shared.orientation = orientation

            // 1. Home + Clip + Logs + Settings + Schedules
            var app = launch(preview)
            XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
            sleep(1); shot("ipad-\(tag)-01-home")

            if app.buttons["dailyClip"].waitForExistence(timeout: 5) {
                app.buttons["dailyClip"].tap()
                XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
                sleep(1); shot("ipad-\(tag)-02-clip")
                app.navigationBars.buttons.element(boundBy: 0).tap()
                XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
            }

            tapTab("ログ", in: app)
            sleep(1); shot("ipad-\(tag)-03-logs")

            tapTab("ホーム", in: app)
            XCTAssertTrue(app.buttons["設定"].waitForExistence(timeout: 5))
            app.buttons["設定"].tap()
            sleep(1); shot("ipad-\(tag)-04-settings")
            app.buttons["閉じる"].firstMatch.tap()
            sleep(1)

            if app.buttons["予定"].waitForExistence(timeout: 5) {
                app.buttons["予定"].tap()
                sleep(1); shot("ipad-\(tag)-05-schedules")
                app.buttons["閉じる"].firstMatch.tap()
            }
            app.terminate()

            // 2. Focus Room + End confirmation popover
            app = launch(preview + ["--design-focus"])
            XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 15))
            sleep(1); shot("ipad-\(tag)-06-focus")
            app.buttons["finishFocus"].tap()
            sleep(1); shot("ipad-\(tag)-07-focus-end-popover")
            app.terminate()

            // 3. Reflection (Rating -> Score -> Clip)
            app = launch(preview + ["--design-reflection"])
            let rating = app.buttons["reflectionRating-4"]
            XCTAssertTrue(rating.waitForExistence(timeout: 15))
            rating.tap()
            sleep(1); shot("ipad-\(tag)-08-reflection-rating")
            app.buttons["showFocusScore"].tap()
            sleep(2); shot("ipad-\(tag)-09-reflection-score")
            app.buttons["editReflectionClip"].tap()
            XCTAssertTrue(app.buttons["clipPlayer"].waitForExistence(timeout: 10))
            sleep(1); shot("ipad-\(tag)-10-reflection-clip")
            app.terminate()

            // 4. Friends + Dialog
            app = launch(preview + ["--design-friends", "--design-cards"])
            XCTAssertTrue(app.buttons["addFriend"].waitForExistence(timeout: 15))
            sleep(1); shot("ipad-\(tag)-11-friends")
            app.buttons["addFriend"].tap()
            XCTAssertTrue(app.buttons["showFriendQR"].waitForExistence(timeout: 5))
            sleep(1); shot("ipad-\(tag)-12-friends-dialog")
            app.terminate()

            // 5. Onboarding (Intro + Focus + Goal + Ready)
            app = launch(["--ui-test", "--reset-controls"])
            XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 15))
            app.buttons["welcomeMotion"].tap()
            sleep(1); shot("ipad-\(tag)-13-onboarding-intro")
            app.buttons["finishOnboarding"].tap()
            XCTAssertTrue(app.buttons["onboardingFocusStart"].waitForExistence(timeout: 5))
            sleep(1); shot("ipad-\(tag)-13b-onboarding-focus")
            app.terminate()

            app = launch(["--ui-test", "--onboarding-step", "goal"])
            XCTAssertTrue(app.buttons["onboardingNext"].waitForExistence(timeout: 15))
            sleep(1); shot("ipad-\(tag)-14-onboarding-goal")
            app.buttons["onboardingNext"].tap()
            sleep(2); shot("ipad-\(tag)-15-onboarding-ready")
            app.terminate()
        }
    }

    private func captureIsland(_ name: String) {
        XCUIDevice.shared.press(.home)
        sleep(4)
        shot("island-\(name)-1-compact")
        point(0.5, 0.035).press(forDuration: 1.0)
        sleep(1)
        shot("island-\(name)-2-expanded")
        point(0.5, 0.62).tap()
        sleep(1)
        point(0.2, 0.0).press(forDuration: 0.1, thenDragTo: point(0.2, 0.8))
        sleep(2)
        shot("island-\(name)-3-lock")
        point(0.5, 0.995).press(forDuration: 0.1, thenDragTo: point(0.5, 0.3))
        sleep(1)
    }
}
