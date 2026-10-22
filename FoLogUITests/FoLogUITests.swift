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
        XCTAssertTrue(app.steppers["集中する時間：50分"].waitForExistence(timeout: 5))
        scrollTo(app.buttons["開始"], in: app)
        app.buttons["開始"].tap()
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
        XCTAssertTrue(app.staticTexts["時間を記録"].exists)
        XCTAssertFalse(app.scrollViews.allElementsBoundByIndex.contains { $0.isHittable })
        capture(largeText ? "adaptive-welcome-landscape-largest-text" : "adaptive-welcome-landscape", app)
        start.tap()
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
        XCTAssertTrue(app.staticTexts["時間を記録"].exists)
        XCTAssertFalse(app.scrollViews.allElementsBoundByIndex.contains { $0.isHittable })

        let motion = app.buttons["welcomeMotion"]
        motion.tap()
        XCTAssertEqual(motion.label, "アニメーションを再生")
        app.buttons["welcomeFeature1"].tap()
        XCTAssertTrue(app.staticTexts["記録を振り返る"].waitForExistence(timeout: 3))
        app.buttons["welcomeFeature2"].tap()
        XCTAssertTrue(app.staticTexts["友だちと続ける"].waitForExistence(timeout: 3))
        XCTAssertTrue(start.isHittable)
        XCTAssertFalse(app.scrollViews.allElementsBoundByIndex.contains { $0.isHittable })

        start.tap()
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
        app.launch()
        let welcome = app.buttons["はじめる"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["開始"].exists)
        welcome.tap()
        XCTAssertTrue(app.steppers["集中する時間：40分"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["教科・作業、数学"].exists)
        XCTAssertFalse(app.staticTexts["focusTimer"].exists)
        app.buttons["閉じる"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 5))
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.buttons["教科・作業、おまかせ"].waitForExistence(timeout: 5))
    }

    func testRecordsIntentOpensLogsAfterOnboarding() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--intent-records"]
        app.launch()
        let welcome = app.buttons["はじめる"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10)); welcome.tap()
        let logs = app.tabBars.buttons["ログ"]
        XCTAssertTrue(logs.waitForExistence(timeout: 5))
        XCTAssertTrue(logs.isSelected)
    }

    func testStartFinishAndPrivateReflection() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test"]
        app.launch()
        let welcome = app.buttons["はじめる"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10)); welcome.tap()
        XCTAssertFalse(welcome.waitForExistence(timeout: 3))
        app.tabBars.buttons["集中"].tap()
        let today = XCTAttachment(screenshot: app.screenshot()); today.name = "today"; today.lifetime = .keepAlways; add(today)
        app.buttons["50分"].tap()
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.steppers["集中する時間：50分"].waitForExistence(timeout: 5))
        let begin = app.buttons["開始"]
        XCTAssertTrue(begin.waitForExistence(timeout: 5)); scrollTo(begin, in: app); begin.tap()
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
        let rating = app.buttons["集中の実感 4、5段階中"]
        XCTAssertTrue(rating.waitForExistence(timeout: 5)); scrollTo(rating, in: app); rating.tap()
        let reflection = XCTAttachment(screenshot: app.screenshot()); reflection.name = "reflection"; reflection.lifetime = .keepAlways; add(reflection)
        scrollTo(app.buttons["完了"], in: app); app.buttons["完了"].tap()
        app.tabBars.buttons["ログ"].tap()
        XCTAssertTrue(app.staticTexts["実感 4/5"].waitForExistence(timeout: 5))
    }
    func testLeavingReturnsToPausedStudyAndKeepsIntentionalBreak() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "-focusReminderMode", "frequent", "-focusLiveActivityEnabled", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["はじめる"].waitForExistence(timeout: 10)); app.buttons["はじめる"].tap()
        app.buttons["startFocus"].tap()
        let camera = app.switches["カメラで記録"]
        if camera.value as? String == "1" { camera.tap() }
        let begin = app.buttons["開始"]
        scrollTo(begin, in: app); begin.tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 10))

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        let resume = app.buttons["勉強を再開"]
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
        XCTAssertFalse(app.buttons["勉強を再開"].exists)
        app.buttons["再開する"].tap()
        XCTAssertTrue(app.buttons["一時停止"].waitForExistence(timeout: 5))
        app.buttons["一時停止"].tap()
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.buttons["再開する"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["勉強を再開"].exists)
        app.buttons["finishFocus"].tap(); app.buttons["記録して終える"].tap()
    }

    func testFocusSupportSetupCanDisableRemindersAndLiveActivity() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test"]
        app.launch()
        XCTAssertTrue(app.buttons["はじめる"].waitForExistence(timeout: 10)); app.buttons["はじめる"].tap()
        app.buttons["startFocus"].tap()
        let mode = app.buttons["returnReminderMode"]
        scrollTo(mode, in: app); mode.tap()
        app.buttons["こまめ"].tap()
        mode.tap()
        app.buttons["オフ"].tap()
        XCTAssertTrue(app.staticTexts["戻る通知は送りません"].exists)
        let activity = app.switches["focusLiveActivity"]
        scrollTo(activity, in: app)
        if activity.value as? String == "0" {
            activity.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        activity.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let disabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "0"), object: activity)
        XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 3), .completed)
        capture("focus-support-setup", app)
        app.buttons["閉じる"].tap()
        app.buttons["startFocus"].tap()
        scrollTo(app.staticTexts["戻る通知は送りません"], in: app)
        XCTAssertTrue(app.staticTexts["戻る通知は送りません"].exists)
        XCTAssertEqual(app.switches["focusLiveActivity"].value as? String, "0")
    }

    func testRecurringScheduleSaves() {
        let app = XCUIApplication(); app.launchArguments = ["--ui-test"]; app.launch()
        XCTAssertTrue(app.buttons["はじめる"].waitForExistence(timeout: 10)); app.buttons["はじめる"].tap()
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
        let welcome = app.buttons["はじめる"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        scrollTo(welcome, in: app); welcome.tap()
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        scrollTo(start, in: app); start.tap()
        let begin = app.buttons["開始"]
        scrollTo(begin, in: app)
        XCTAssertTrue(begin.exists); begin.tap()
        XCTAssertTrue(app.staticTexts["focusTimer"].waitForExistence(timeout: 10))
        let finish = app.buttons["finishFocus"]
        scrollTo(finish, in: app); finish.tap()
        app.buttons["記録して終える"].tap()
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
        XCTAssertTrue(app.buttons["はじめる"].waitForExistence(timeout: 10)); app.buttons["はじめる"].tap()
        app.buttons["設定"].tap()
        let settings = XCTAttachment(screenshot: app.screenshot()); settings.name = "settings"; settings.lifetime = .keepAlways; add(settings)
        let link = app.buttons["プライバシー"]
        scrollTo(link, in: app)
        XCTAssertTrue(link.waitForExistence(timeout: 5)); link.tap()
        XCTAssertTrue(app.staticTexts["カメラ画像の取り扱い"].waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "privacy-details"; shot.lifetime = .keepAlways; add(shot)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["閉じる"].tap()
        app.buttons["15分"].tap(); app.buttons["startFocus"].tap()
        XCTAssertTrue(app.steppers["集中する時間：15分"].waitForExistence(timeout: 5))
        let setup = XCTAttachment(screenshot: app.screenshot()); setup.name = "session-setup"; setup.lifetime = .keepAlways; add(setup)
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
        app.tabBars.buttons["集中"].tap()
        app.buttons["15分"].tap()
        app.tabBars.buttons["ログ"].tap()
        app.tabBars.buttons["集中"].tap()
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
        app.tabBars.buttons["集中"].tap()
        app.buttons["設定"].tap()
        let modelSettings = app.buttons["端末内AI"]
        XCTAssertTrue(modelSettings.waitForExistence(timeout: 5))
        scrollTo(modelSettings, in: app); modelSettings.tap()
        XCTAssertTrue(app.staticTexts["未インストール"].waitForExistence(timeout: 5) || app.staticTexts["インストール済み"].exists)
        XCTAssertTrue(app.buttons["AIをインストール"].exists || app.staticTexts["準備完了"].exists)
        capture("model-install", app)
    }
    func testReflectionScoreRespondsToSelfRatingAndPersists() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test", "--design-preview", "--design-reflection"]
        app.launch()
        XCTAssertTrue(app.staticTexts["focusScore"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["focusScore"].label, "—")
        XCTAssertNotEqual(app.staticTexts["focusPercent"].label, "—")
        capture("focus-report-before-rating", app)
        let rating = app.buttons["集中の実感 4、5段階中"]
        scrollTo(rating, in: app); rating.tap()
        app.swipeDown(); app.swipeDown()
        XCTAssertEqual(app.staticTexts["focusScore"].label, "81")
        capture("focus-report-rated", app)
        scrollTo(app.buttons["完了"], in: app); app.buttons["完了"].tap()
        app.tabBars.buttons["ログ"].tap()
        XCTAssertTrue(app.staticTexts["実感 4/5"].waitForExistence(timeout: 5))
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 {
            if element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }

}
