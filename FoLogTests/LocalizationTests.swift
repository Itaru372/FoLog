import XCTest
@testable import FoLog

final class LocalizationTests: XCTestCase {
    private static let japanesePattern = try! NSRegularExpression(pattern: #"[\u3040-\u30ff\u4e00-\u9fff\u3000-\u303f\uff01-\uff5e]"#)
    private static let latinWordPattern = try! NSRegularExpression(pattern: #"[A-Za-z]{2,}"#)
    private static let placeholderPattern = try! NSRegularExpression(pattern: #"\$\{[A-Za-z0-9_]+\}|%(?:\d+\$)?(?:lld|ld|d|u|f|@|%)"#)
    private static let allowedJapanesePhrases = [
        "Wi-Fi", "Hugging Face", "Dynamic Island", "MLX Swift LM", "MLX Swift", "LFM3-VL-2B", "llama.cpp",
    ]
    private static let allowedJapaneseWords: Set<String> = [
        "FoLog", "iPhone", "iPad", "iOS", "iPadOS", "Siri", "AI", "QR", "Wi", "Fi", "BGM",
        "Supabase", "Vercel", "Hugging", "Face", "Dynamic", "Island",
        "IP", "SDK", "GB", "MB", "KB", "LFM", "VL", "llama", "cpp", "MLX", "Swift", "LM", "MIT",
    ]

    private func containsJapanese(_ value: String) -> Bool {
        let range = NSRange(value.startIndex..., in: value)
        return Self.japanesePattern.firstMatch(in: value, range: range) != nil
    }

    private func unexpectedEnglishWords(in value: String) -> [String] {
        var cleaned = Self.placeholderPattern.stringByReplacingMatches(
            in: value,
            range: NSRange(value.startIndex..., in: value),
            withTemplate: " "
        )
        for phrase in Self.allowedJapanesePhrases {
            cleaned = cleaned.replacingOccurrences(of: phrase, with: " ")
        }
        let range = NSRange(cleaned.startIndex..., in: cleaned)
        return Self.latinWordPattern.matches(in: cleaned, range: range).compactMap { match in
            guard let r = Range(match.range, in: cleaned) else { return nil }
            let word = String(cleaned[r])
            return Self.allowedJapaneseWords.contains(word) ? nil : word
        }
    }

    private func assertSeparated(_ value: String, isJapanese: Bool, context: String) {
        XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty string for \(context)")
        if isJapanese {
            XCTAssertEqual(unexpectedEnglishWords(in: value), [], "Unexpected English leaked into ja for \(context): \(value)")
        } else {
            XCTAssertFalse(containsJapanese(value), "Japanese leaked into en for \(context): \(value)")
        }
    }

    func testGoalProgressShowsRemainingTimeUntilFullyReached() {
        XCTAssertEqual(DurationCopy.goalStatus(minutes: 60, elapsed: 0),
                       String(localized: "Goal \(DurationCopy.hoursAndMinutes(60))"))
        XCTAssertEqual(DurationCopy.goalStatus(minutes: 60, elapsed: 1201),
                       String(localized: "\(DurationCopy.minutes(40)) left"))
        XCTAssertEqual(DurationCopy.goalStatus(minutes: 60, elapsed: 3599.5),
                       String(localized: "\(DurationCopy.seconds(1)) left"))
        XCTAssertEqual(DurationCopy.goalStatus(minutes: 60, elapsed: 3600), String(localized: "Goal met"))
        XCTAssertEqual(DurationCopy.goalStatus(minutes: 60, elapsed: 3900), String(localized: "Goal met"))
    }

    func testBundleContainsEnglishAndJapaneseResourcesWithEnglishDefault() throws {
        let bundle = Bundle.main
        XCTAssertEqual(bundle.infoDictionary?["CFBundleDevelopmentRegion"] as? String, "en")
        let localizations = Set(bundle.infoDictionary?["CFBundleLocalizations"] as? [String] ?? [])
        XCTAssertTrue(localizations.contains("en"))
        XCTAssertTrue(localizations.contains("ja"))

        for code in ["en", "ja"] {
            let localized = try XCTUnwrap(bundle.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)), "Missing \(code).lproj")
            for table in ["Localizable", "InfoPlist", "AppShortcuts"] {
                let url = localized.url(forResource: table, withExtension: "strings")
                    ?? localized.url(forResource: table, withExtension: "stringsdict")
                XCTAssertNotNil(url, "Missing \(table) in \(code).lproj")
            }
        }
    }

    func testCompiledStringsTablesAreStrictlySeparated() throws {
        for code in ["en", "ja"] {
            let localized = try XCTUnwrap(Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)))
            let isJa = code == "ja"
            for table in ["Localizable", "InfoPlist", "AppShortcuts"] {
                guard let url = localized.url(forResource: table, withExtension: "strings"),
                      let dict = NSDictionary(contentsOf: url) as? [String: String] else {
                    XCTFail("Couldn't read \(code).lproj/\(table).strings")
                    continue
                }
                XCTAssertFalse(dict.isEmpty, "\(code).lproj/\(table).strings is empty")
                for (key, value) in dict {
                    assertSeparated(value, isJapanese: isJa, context: "\(code)/\(table)[\(key)]")
                }
            }
        }
    }

    func testRuntimeModelAndErrorStringsMatchActiveLanguage() {
        let isJa = AppLanguage.isJapanese
        for value in Activity.allCases.map(\.label) { assertSeparated(value, isJapanese: isJa, context: "Activity") }
        for value in Subject.allCases.flatMap({ [$0.label, $0.inferredLabel] }) { assertSeparated(value, isJapanese: isJa, context: "Subject") }
        for days in [[2, 3, 4, 5, 6], [1, 7], [1, 2, 3, 4, 5, 6, 7]] {
            assertSeparated(ScheduleWeekdays.summary(days), isJapanese: isJa, context: "ScheduleWeekdays.summary")
            assertSeparated(ScheduleWeekdays.accessibilitySummary(days), isJapanese: isJa, context: "ScheduleWeekdays.accessibilitySummary")
        }
        for value in FocusState.allCases.map(\.label) { assertSeparated(value, isJapanese: isJa, context: "FocusState") }
        let reasons: [FocusReason] = [.engaged, .lowMotion, .distraction, .absent, .unclear, .unavailable, .manual, .screenStudy, .screenLeisure]
        for value in reasons.map(\.label) { assertSeparated(value, isJapanese: isJa, context: "FocusReason") }
        for value in FocusReminderMode.allCases.flatMap({ [$0.label, $0.explanation] }) { assertSeparated(value, isJapanese: isJa, context: "FocusReminderMode") }
        for value in FocusSupportLevel.allCases.flatMap({ [$0.label, $0.summary] }) { assertSeparated(value, isJapanese: isJa, context: "FocusSupportLevel") }
        assertSeparated(FocusNudge.drift.title, isJapanese: isJa, context: "FocusNudge.title")
        assertSeparated(FocusNudge.drift.body, isJapanese: isJa, context: "FocusNudge.body")
        for value in SharedActivity.allCases.map(\.label) { assertSeparated(value, isJapanese: isJa, context: "SharedActivity") }
        for value in CardReaction.allCases.map(\.label) { assertSeparated(value, isJapanese: isJa, context: "CardReaction") }
        for value in RatingScale.labels { assertSeparated(value, isJapanese: isJa, context: "RatingScale") }
        for value in [ClipCaption.session(subject: .unknown), ClipCaption.session(subject: .math), ClipCaption.day(subjects: []), ClipCaption.day(subjects: [.math]), ClipCaption.day(subjects: [.math, .english]), ClipCaption.day(subjects: [.math, .english, .science])] {
            assertSeparated(value, isJapanese: isJa, context: "ClipCaption")
        }
        for value in [DurationCopy.minutes(25), DurationCopy.compactMinutes(25), DurationCopy.seconds(10), DurationCopy.hoursAndMinutes(30), DurationCopy.hoursAndMinutes(120), DurationCopy.hoursAndMinutes(95), DurationCopy.minutesAndSeconds(125), DurationCopy.short(45), DurationCopy.clip(4500)] {
            assertSeparated(value, isJapanese: isJa, context: "DurationCopy")
        }
        let errors: [Error] = [
            SocialError.unavailable, SocialError.expired, SocialError.nameRejected, SocialError.reportAlreadyOpen, SocialError.failed(409), SocialError.failed(500),
            WebAuthenticationError.invalidCallback, WebAuthenticationError.expired, WebAuthenticationError.wrongAccount, WebAuthenticationError.unavailable,
            ClipError.write, ClipError.missing, ClipError.noAudio,
            ModelInstallError.versionCheckFailed, ModelInstallError.missingFiles, ModelInstallError.insufficientSpace("2 GB"), ModelInstallError.verificationFailed, ModelInstallError.serverUnavailable, ModelInstallError.prepareFailed,
            LFMError.simulatorUnsupported, LFMError.downloadRequired, LFMError.setupRequired,
            ScheduleError.notificationsDisabled, ScheduleError.updateFailed,
            VideoShareError.unavailable, VideoShareError.recipientKeyMissing, VideoShareError.keyMismatch,
            VideoShareError.videoTooLarge, VideoShareError.compressionFailed, VideoShareError.encryptionFailed,
            VideoShareError.decryptionFailed, VideoShareError.expired, VideoShareError.rateLimited,
            VideoShareError.invalidResponse, VideoShareError.notFriends, VideoShareError.shareUnavailable,
            VideoShareError.failed(500),
        ]
        for error in errors {
            assertSeparated(error.localizedDescription, isJapanese: isJa, context: "Error(\(error))")
        }
        let phases: [FoLogFocusAttributes.ContentState.Phase] = [.focusing, .paused, .away, .resting, .finished]
        for phase in phases {
            let state = FoLogFocusAttributes.ContentState(phase: phase, remainingSeconds: 600, targetSeconds: 1500)
            assertSeparated(state.label, isJapanese: isJa, context: "Phase(\(phase))")
        }
    }

    func testUnknownSystemErrorsFallBackToLocalizedCopy() {
        let foreign = NSError(domain: "TestDomain", code: 99, userInfo: [NSLocalizedDescriptionKey: "raw English system error"])
        XCTAssertEqual(SocialError.userMessage(for: foreign), SocialError.failed(0).localizedDescription)
        XCTAssertEqual(ModelInstallError.userMessage(for: foreign), ModelInstallError.prepareFailed.localizedDescription)
        XCTAssertEqual(ScheduleError.userMessage(for: foreign), ScheduleError.updateFailed.localizedDescription)
        XCTAssertEqual(VideoShareError.userMessage(for: foreign), VideoShareError.failed(0).localizedDescription)
        XCTAssertEqual(ClipError.userMessage(for: foreign, fallback: "fallback"), "fallback")
    }
}
