import XCTest

final class LocalizationUITests: XCTestCase {
    private static let japanesePattern = try! NSRegularExpression(pattern: #"[\u3040-\u30ff\u4e00-\u9fff\u3000-\u303f\uff01-\uff5e]"#)
    private static let latinWordPattern = try! NSRegularExpression(pattern: #"[A-Za-z]{2,}"#)
    private static let allowedJapanesePhrases = [
        "Wi-Fi", "Hugging Face", "Dynamic Island", "MLX Swift LM", "MLX Swift", "LFM3-VL-2B", "llama.cpp",
    ]
    private static let allowedJapaneseWords: Set<String> = [
        "FoLog", "iPhone", "iPad", "iOS", "iPadOS", "Siri", "AI", "QR", "Wi", "Fi", "BGM",
        "Supabase", "Vercel", "Hugging", "Face", "Dynamic", "Island",
        "IP", "SDK", "GB", "MB", "KB", "LFM", "VL", "llama", "cpp", "MLX", "Swift", "LM", "MIT",
        // Numeric / clock / system accessibility tokens
        "AM", "PM",
    ]

    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(language: String, locale: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", locale] + extra
        app.launch()
        return app
    }

    private func assertScreenLanguage(in app: XCUIApplication, isJapanese: Bool, screen: String, checkTechnicalTerms: Bool = false) {
        guard let root = try? app.snapshot() else {
            XCTFail("Couldn't capture accessibility snapshot on \(screen)")
            return
        }
        var violations: [String] = []
        var techLeaks: [String] = []
        let forbiddenTech = ["on-device", "LFM3-VL-2B", "MLX", "GGUF"]
        var stack: [XCUIElementSnapshot] = [root]
        while let element = stack.popLast() {
            stack.append(contentsOf: element.children)
            // Skip Apple system SF Symbol internal accessibility descriptions inside buttons that already carry localized labels.
            if element.elementType == .image, element.label == "Facetimeビデオ通話" { continue }
            let values = [element.label, element.title, (element.value as? String) ?? ""]
            for text in values where !text.isEmpty {
                if text.hasPrefix("http") || text.contains("0.1.0") { continue }
                if isJapanese {
                    var cleaned = text
                    for phrase in Self.allowedJapanesePhrases { cleaned = cleaned.replacingOccurrences(of: phrase, with: " ") }
                    let range = NSRange(cleaned.startIndex..., in: cleaned)
                    let bad = Self.latinWordPattern.matches(in: cleaned, range: range).compactMap { match -> String? in
                        guard let r = Range(match.range, in: cleaned) else { return nil }
                        let word = String(cleaned[r])
                        return Self.allowedJapaneseWords.contains(word) ? nil : word
                    }
                    if !bad.isEmpty { violations.append("[\(bad.joined(separator: ","))] in '\(text)'") }
                } else {
                    let range = NSRange(text.startIndex..., in: text)
                    if Self.japanesePattern.firstMatch(in: text, range: range) != nil {
                        violations.append("JA in '\(text)'")
                    }
                    if checkTechnicalTerms {
                        for term in forbiddenTech where text.localizedCaseInsensitiveContains(term) {
                            techLeaks.append("\(term) in '\(text)'")
                        }
                    }
                }
            }
        }
        XCTAssertTrue(violations.isEmpty, "Language violations on \(screen) (isJa=\(isJapanese)): \(Array(Set(violations)).prefix(20))")
        if checkTechnicalTerms {
            XCTAssertTrue(techLeaks.isEmpty, "Technical terms leaked on \(screen): \(techLeaks)")
        }
    }

    func testEnglishFlowHasNoJapanese() {
        let app = launch(language: "en", locale: "en_US", extra: ["--ui-test", "-folog.profile.local.name", ""])
        XCTAssertTrue(app.buttons["finishOnboarding"].waitForExistence(timeout: 15))
        assertScreenLanguage(in: app, isJapanese: false, screen: "onboarding-intro-en", checkTechnicalTerms: true)
        app.buttons["finishOnboarding"].tap()
        XCTAssertTrue(app.buttons["onboardingFocusStart"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: app, isJapanese: false, screen: "onboarding-focus-en", checkTechnicalTerms: true)
        app.buttons["onboardingFocusSkip"].tap()
        XCTAssertTrue(app.textFields["onboardingName"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: app, isJapanese: false, screen: "onboarding-name-en")
        app.terminate()

        let home = launch(language: "en", locale: "en_US", extra: ["--ui-test", "--design-preview", "--reset-controls", "-folog.profile.local.name", ""])
        XCTAssertTrue(home.buttons["startFocus"].waitForExistence(timeout: 15))
        XCTAssertTrue(home.buttons["startFocus"].label.contains("25 min"), "Got: \(home.buttons["startFocus"].label)")
        assertScreenLanguage(in: home, isJapanese: false, screen: "home-en", checkTechnicalTerms: true)
        home.buttons["Settings"].tap()
        XCTAssertTrue(home.buttons["recordingSettings"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: home, isJapanese: false, screen: "settings-en")
        home.buttons["focusSupportSettings"].tap()
        XCTAssertTrue(home.buttons["supportLevel-firm"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: home, isJapanese: false, screen: "focus-support-en")
        home.navigationBars.buttons.element(boundBy: 0).tap()
        home.buttons["AI Smart Tags"].tap()
        XCTAssertTrue(home.buttons["installAI"].waitForExistence(timeout: 5) || home.staticTexts["Ready"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: home, isJapanese: false, screen: "ai-en")
        home.navigationBars.buttons.element(boundBy: 0).tap()
        home.buttons["Close"].tap()
        home.tabButton("Logs").tap()
        XCTAssertTrue(home.navigationBars["Logs"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: home, isJapanese: false, screen: "logs-en", checkTechnicalTerms: true)
        home.tabButton("Friends").tap()
        XCTAssertTrue(home.buttons["addFriend"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: home, isJapanese: false, screen: "friends-en")
        home.buttons["createGroup"].tap()
        XCTAssertTrue(home.buttons["chooseGroupFriends"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: home, isJapanese: false, screen: "group-dialog-en")
    }

    func testOtherSystemLanguageFallsBackToEnglish() {
        let app = launch(language: "fr", locale: "fr_FR", extra: ["--ui-test", "--design-preview", "--reset-controls"])
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["startFocus"].label.contains("Record"), "Expected English fallback, got: \(app.buttons["startFocus"].label)")
        XCTAssertTrue(app.tabButton("Home").exists)
        XCTAssertTrue(app.tabButton("Logs").exists)
        XCTAssertTrue(app.tabButton("Friends").exists)
        assertScreenLanguage(in: app, isJapanese: false, screen: "home-fr-fallback")
    }

    func testJapaneseFlowHasNoUnexpectedEnglish() {
        let intro = launch(language: "ja", locale: "ja_JP", extra: ["--ui-test", "--reset-controls"])
        XCTAssertTrue(intro.buttons["finishOnboarding"].waitForExistence(timeout: 15))
        assertScreenLanguage(in: intro, isJapanese: true, screen: "onboarding-intro-ja")
        intro.buttons["finishOnboarding"].tap()
        XCTAssertTrue(intro.buttons["onboardingFocusStart"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: intro, isJapanese: true, screen: "onboarding-focus-ja")
        intro.terminate()

        let app = launch(language: "ja", locale: "ja_JP", extra: ["--ui-test", "--design-preview", "--reset-controls"])
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["startFocus"].label.contains("25分"), "Got: \(app.buttons["startFocus"].label)")
        assertScreenLanguage(in: app, isJapanese: true, screen: "home-ja")
        app.buttons["設定"].tap()
        XCTAssertTrue(app.buttons["recordingSettings"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: app, isJapanese: true, screen: "settings-ja")
        app.buttons["focusSupportSettings"].tap()
        XCTAssertTrue(app.buttons["supportLevel-firm"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: app, isJapanese: true, screen: "focus-support-ja")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["閉じる"].tap()
        app.tabButton("ログ").tap()
        XCTAssertTrue(app.navigationBars["ログ"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: app, isJapanese: true, screen: "logs-ja")
        app.tabButton("友だち").tap()
        XCTAssertTrue(app.buttons["addFriend"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: app, isJapanese: true, screen: "friends-ja")
        app.buttons["createGroup"].tap()
        XCTAssertTrue(app.buttons["chooseGroupFriends"].waitForExistence(timeout: 5))
        assertScreenLanguage(in: app, isJapanese: true, screen: "group-dialog-ja")
    }
}

extension XCUIApplication {
    // On iPadOS 26+, TabView's floating top tab bar exposes items as regular buttons instead of UITabBar children.
    func tabButton(_ title: String) -> XCUIElement {
        let inTabBar = tabBars.buttons[title]
        return inTabBar.exists ? inTabBar : buttons[title].firstMatch
    }
}
