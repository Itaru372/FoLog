import XCTest
import SwiftData
import CoreImage
@testable import FoLog

final class FoLogTests: XCTestCase {
    func testGoalWheelBoundsAndLegacyMinutes() {
        XCTAssertEqual(GoalPeriod.daily.minuteChoices(hour: 0, preserving: 0), [10, 20, 30, 40, 50])
        XCTAssertEqual(GoalPeriod.daily.minuteChoices(hour: 10, preserving: 10), [0])
        XCTAssertEqual(GoalPeriod.weekly.minuteChoices(hour: 0, preserving: 0), [30])
        XCTAssertEqual(GoalPeriod.weekly.minuteChoices(hour: 70, preserving: 30), [0])
        XCTAssertEqual(GoalPeriod.weekly.minuteChoices(hour: 5, preserving: 15), [0, 15, 30])
    }

    func testOnboardingGoalStopsKeepAnExistingGoalAndStayInsideSettingsBounds() {
        let stops = OnboardingGoal.stops(including: 60)
        XCTAssertEqual(stops.first, 30)
        XCTAssertEqual(stops.last, GoalPeriod.daily.bounds.upperBound)
        XCTAssertEqual(stops.count, 20)
        // A goal set earlier in settings stays selectable instead of snapping to a half hour.
        XCTAssertEqual(Array(OnboardingGoal.stops(including: 50).prefix(3)), [30, 50, 60])
        XCTAssertTrue(OnboardingGoal.stops(including: 10).allSatisfy { GoalPeriod.daily.bounds.contains($0) })
        XCTAssertEqual(OnboardingGoal.spoken(30), "30分")
        XCTAssertEqual(OnboardingGoal.spoken(120), "2時間")
        XCTAssertEqual(OnboardingGoal.spoken(390), "6時間30分")
    }
    func testIntroductionPlayheadHoldsAndShowsABeatFinishedWhenNothingMoves() {
        var playhead = Playhead()
        let start = Date.now
        XCTAssertEqual(playhead.time(at: start.addingTimeInterval(3)), 0)
        playhead.run()
        XCTAssertGreaterThan(playhead.time(at: Date.now.addingTimeInterval(2)), 1.9)
        playhead.hold()
        let held = playhead.time()
        XCTAssertEqual(playhead.time(at: Date.now.addingTimeInterval(60)), held)
        playhead.restart(running: false)
        XCTAssertEqual(playhead.time(at: Date.now.addingTimeInterval(60)), IntroBeat.length)
        playhead.restart(running: true)
        XCTAssertLessThan(playhead.time(), 0.5)
        XCTAssertEqual(IntroBeat.friends.next, .shoot)
        XCTAssertEqual(IntroBeat.shoot.previous, .friends)
    }
    func testGroupEmojiChoicesFollowRecentSubjectsWithoutRepeats() {
        let values = GroupEmojiChoices.values(subjects: [.english, .math, .english, .unknown, .science])
        XCTAssertEqual(Array(values.prefix(3)), ["🔤", "📐", "🔬"])
        XCTAssertEqual(Set(values).count, values.count)
        XCTAssertEqual(Array(GroupEmojiChoices.values(subjects: [.unknown, .other]).prefix(4)), ["📚", "✏️", "🫶", "🎧"])
    }

    @MainActor func testCustomGroupEmojiCapabilityRequiresServerConfirmation() async throws {
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        var migrated = false
        let social = SocialService(config: config) { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.path, "/rest/v1/rpc/supports_custom_group_emoji")
            let response = HTTPURLResponse(url: url, statusCode: migrated ? 200 : 404, httpVersion: nil, headerFields: nil)!
            return (Data((migrated ? "true" : #"{"code":"PGRST202"}"#).utf8), response)
        }
        social.authenticateForTesting(userID: UUID())
        let legacySupport = await social.supportsCustomGroupEmoji()
        XCTAssertFalse(legacySupport)
        migrated = true
        let customSupport = await social.supportsCustomGroupEmoji()
        XCTAssertTrue(customSupport)
    }

    func testDurationGlassMovesBetweenStopsAndClampsAtEnds() {
        let width: CGFloat = 100
        XCTAssertEqual(DurationDragPosition.offset(start: 1, translation: 25, segmentWidth: width), 125)
        XCTAssertEqual(DurationDragPosition.offset(start: 1, translation: -25, segmentWidth: width), 75)
        XCTAssertEqual(DurationDragPosition.index(offset: 125, segmentWidth: width), 1)
        XCTAssertEqual(DurationDragPosition.index(offset: 175, segmentWidth: width), 2)
        XCTAssertEqual(DurationDragPosition.offset(start: 0, translation: -50, segmentWidth: width), 0)
        XCTAssertEqual(DurationDragPosition.offset(start: 2, translation: 50, segmentWidth: width), 200)
        XCTAssertEqual(DurationDragPosition.offset(start: 2, translation: 200, segmentWidth: width, count: 4), 300)
        XCTAssertEqual(DurationDragPosition.index(offset: 280, segmentWidth: width, count: 4), 3)
    }

    @MainActor func testMissingAIBlocksSessionBeforeCreatingRecord() async throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let focus = FocusCoordinator(modelIsReady: { false })
        await focus.attach(container.mainContext)
        await focus.start(minutes: 25, cameraEnabled: false)
        XCTAssertNil(focus.active)
        XCTAssertNotNil(focus.errorMessage)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<FocusSession>()), 0)
        XCTAssertEqual(focus.elapsed, 0)
    }

    @MainActor func testLaunchRecoversUnfinishedSessionsAndClipsWithoutChangingFinishedRecords() async throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let interrupted = FocusSession(targetMinutes: 25)
        interrupted.clipState = "recording"
        let creating = FocusSession(targetMinutes: 25)
        let finished = FocusSession(targetMinutes: 25)
        let endedAt = Date.now
        creating.endedAt = endedAt
        creating.state = "finished"
        creating.clipState = "creating"
        finished.endedAt = endedAt
        finished.state = "finished"
        for session in [interrupted, creating, finished] { context.insert(session) }
        try context.save()

        await FocusCoordinator().attach(context)

        XCTAssertEqual(interrupted.state, "interrupted")
        XCTAssertNotNil(interrupted.endedAt)
        XCTAssertEqual(interrupted.clipState, "failed")
        XCTAssertEqual(creating.state, "finished")
        XCTAssertEqual(creating.endedAt, endedAt)
        XCTAssertEqual(creating.clipState, "failed")
        XCTAssertEqual(finished.state, "finished")
        XCTAssertEqual(finished.endedAt, endedAt)
        XCTAssertNil(finished.clipState)
    }

    @MainActor func testPrepareIntentTransfersParametersAndRejectsInvalidDuration() async throws {
        let router = FoLogSystemRouter.shared
        router.pending = nil
        defer { router.pending = nil }
        let intent = PrepareFocusIntent()
        intent.minutes = 40; intent.subject = .math
        _ = try await intent.perform()
        XCTAssertEqual(router.pending, .prepare(minutes: 40, subject: .math))
        for invalid in [-1, 0, 4, 181, Int.max] {
            intent.minutes = invalid
            do {
                _ = try await intent.perform()
                XCTFail("Out-of-range duration was accepted")
            } catch {}
            XCTAssertEqual(router.pending, .prepare(minutes: 40, subject: .math))
        }
        _ = try await OpenFocusRecordsIntent().perform()
        XCTAssertEqual(router.pending, .records)
    }

    @MainActor func testTodayIntentTotalExcludesOtherDaysAndUnfinishedSessions() throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-18T03:00:00Z"))
        let start = calendar.startOfDay(for: now)
        let end = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: start))
        func add(_ date: Date, _ seconds: Double, ended: Bool = true) {
            let session = FocusSession(targetMinutes: 25)
            session.startedAt = date; session.activeSeconds = seconds
            session.endedAt = ended ? date.addingTimeInterval(seconds) : nil
            context.insert(session)
        }
        XCTAssertEqual(try TodayFocusTotal.read(in: context, now: now, calendar: calendar).count, 0)
        add(start, 61); add(now, 59) // Round only after summing: 2 minutes.
        add(start.addingTimeInterval(-1), 600)
        add(end, 900)
        add(now, 1200, ended: false)
        try context.save()
        let total = try TodayFocusTotal.read(in: context, now: now, calendar: calendar)
        XCTAssertEqual(total.count, 2)
        XCTAssertEqual(total.minutes, 2)
    }

    func testTokenChoicesRejectProseAndCannotMixCategories() {
        var grammar = TokenChoiceConstraint(choices: [[1, 2, 3], [1, 4, 5]], endToken: 7)
        XCTAssertEqual(grammar.allowedTokens, [1])
        grammar.accept(1); XCTAssertEqual(grammar.allowedTokens, [2, 4])
        grammar.accept(4); XCTAssertEqual(grammar.allowedTokens, [5])
        grammar.accept(5); XCTAssertEqual(grammar.allowedTokens, [7])
        grammar.accept(7); XCTAssertEqual(grammar.allowedTokens, [7])
        var invalid = TokenChoiceConstraint(choices: [[1, 2]], endToken: 7)
        invalid.accept(9); XCTAssertTrue(invalid.allowedTokens.isEmpty)
    }
    func testTokenizedDeskChoicesStartFreshForEachRequest() throws {
        var encoded = [String]()
        let template = TokenChoiceConstraint.deskChoices(endToken: 0) { json in
            encoded.append(json)
            return [1, encoded.count + 1]
        }
        let count = Activity.allCases.count * Subject.allCases.count * VisualCue.allCases.count
        XCTAssertEqual(Set(encoded).count, count)
        XCTAssertEqual(try DeskResult.parse(XCTUnwrap(encoded.first)), .init(activity: .study, subject: .math, cue: .engaged))
        XCTAssertEqual(try DeskResult.parse(XCTUnwrap(encoded.last)), .init(activity: .unknown, subject: .unknown, cue: .unclear))

        var first = template
        first.accept(1); first.accept(2)
        XCTAssertEqual(first.allowedTokens, [0])
        var second = template
        XCTAssertEqual(second.allowedTokens, [1])
        second.accept(1)
        XCTAssertEqual(second.allowedTokens, Set(2...(count + 1)))
        second.accept(count + 1)
        XCTAssertEqual(second.allowedTokens, [0])
        XCTAssertEqual(template.allowedTokens, [1])
        XCTAssertEqual(encoded.count, count)
    }
    @MainActor func testHuggingFaceInstall() async throws {
        guard ProcessInfo.processInfo.environment["FOLOG_MODEL_INTEGRATION"] == "1" else {
            throw XCTSkip("Opt-in model download and GPU inference integration test")
        }
        let installer = AIModelInstaller(choice: .current)
        installer.install()
        while installer.downloading { try await Task.sleep(for: .milliseconds(200)) }
        XCTAssertNil(installer.errorMessage)
        XCTAssertTrue(installer.installed)
    }
    @MainActor func testSyntheticInferenceOnDevice() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("MLX GPU inference requires a physical Apple device")
        #else
        guard ProcessInfo.processInfo.environment["FOLOG_MODEL_INTEGRATION"] == "1" else { throw XCTSkip("Opt-in GPU test") }
        let service = LFMService(choice: .current)
        try await service.prepare()
        let result = try await service.classify(Data(repeating: 128, count: CameraService.dimension * CameraService.dimension * 3))
        XCTAssertTrue(Activity.allCases.contains(result.activity))
        XCTAssertTrue(Subject.allCases.contains(result.subject))
        #endif
    }
    func testRAMModelSelectionIncludesMarketedMemoryTolerance() {
        let gb: UInt64 = 1_073_741_824
        XCTAssertEqual(AIModelChoice.select(ramBytes: 4 * gb), .small)
        XCTAssertEqual(AIModelChoice.select(ramBytes: 6 * gb - 100_000_000), .medium)
        XCTAssertEqual(AIModelChoice.select(ramBytes: 8 * gb - 100_000_000), .medium)
        XCTAssertEqual(AIModelChoice.select(ramBytes: 12 * gb), .medium)
    }
    func testObsoleteModelCleanupKeeps450MAndUnrelatedData() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let models = root.appending(path: "FoLog/MLX")
        for name in ["450M", "1.6B", "3B", "other"] {
            try FileManager.default.createDirectory(at: models.appending(path: name), withIntermediateDirectories: true)
        }
        try AIModelChoice.removeObsoleteModels(in: root)
        XCTAssertTrue(FileManager.default.fileExists(atPath: models.appending(path: "450M").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: models.appending(path: "other").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: models.appending(path: "1.6B").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: models.appending(path: "3B").path))
    }
    @MainActor func testGeneratedQRCodeCanBeDecodedAsInvite() throws {
        for kind in [SocialInvite.Kind.friend, .group] {
            let invite = SocialInvite(kind: kind, code: "ABCDEF123456")
            let cgImage = try XCTUnwrap(InviteQRCode.makeImage(invite)?.cgImage)
            let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: CIContext(options: [.useSoftwareRenderer: true]), options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
            let result = detector.features(in: CIImage(cgImage: cgImage)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
            XCTAssertEqual(result.first, invite.url.absoluteString)
        }
    }
    func testInviteRoundTripAndRejectForeignOrAmbiguousLinks() {
        for kind in [SocialInvite.Kind.friend, .group] {
            let invite = SocialInvite(kind: kind, code: "A123456789BC")
            XCTAssertEqual(SocialInvite.parse(invite.url.absoluteString), invite)
        }
        XCTAssertEqual(SocialInvite.parse(" a123456789bc ")?.code, "A123456789BC")
        for value in ["https://evil.test/invite/friend?code=A123456789BC", "folog://invite/group?code=A123456789BC&code=BAD", "folog://invite/other?code=A123456789BC", "folog://invite/group?code=ZZZZZZZZZZZZ", "folog://invite/group?code=A123456789BC#x", "folog://user@invite/group?code=A123456789BC"] {
            XCTAssertNil(SocialInvite.parse(value), value)
        }
    }
    func testExpiredPresenceDoesNotShowInferredActivity() {
        let expired = FriendProfile(id: UUID(), display_name: "A", avatar: 0, focusing: true, activity: .study, expires_at: .now.addingTimeInterval(-1))
        XCTAssertNil(expired.currentActivity)
        let active = FriendProfile(id: UUID(), display_name: "A", avatar: 0, focusing: true, activity: .reading, expires_at: .now.addingTimeInterval(60))
        XCTAssertEqual(active.currentActivity, .reading)
        XCTAssertEqual(SharedActivity(.unknown), .focusing)
        XCTAssertEqual(active.currentActivity?.countsAsFocusing, true)
        XCTAssertFalse(SharedActivity.resting.countsAsFocusing)
        XCTAssertFalse(SharedActivity.away.countsAsFocusing)
    }
    @MainActor func testPresenceTracksPauseBreakAndFinish() async throws {
        let focus = FocusCoordinator(modelIsReady: { true })
        XCTAssertNil(focus.sharedActivity)
        await focus.start(minutes: 25, cameraEnabled: false)
        XCTAssertEqual(focus.sharedActivity, .focusing)
        focus.pause(); XCTAssertNil(focus.sharedActivity)
        focus.takeBreak(); XCTAssertEqual(focus.sharedActivity, .resting)
        focus.finish(); XCTAssertNil(focus.sharedActivity)
    }
    func testPauseExcludesRestAndBackground() {
        var clock = FocusClock()
        clock.start(at: 100); XCTAssertEqual(clock.elapsed(at: 160), 60)
        clock.pause(at: 160); XCTAssertEqual(clock.elapsed(at: 800), 60)
        clock.start(at: 800); XCTAssertEqual(clock.elapsed(at: 830), 90)
        clock.start(at: 810); XCTAssertEqual(clock.elapsed(at: 830), 90)
    }
    func testOnlyObservedMinuteCounts() {
        let spans: [(Double,Double,Activity)] = [(0,60,.study),(60,120,.unknown),(240,330,.work)]
        XCTAssertEqual(ObservationCoverage.total(spans, elapsed: 330),120)
        XCTAssertEqual(ObservationCoverage.total(spans, elapsed: 270),90)
    }
    func testMalformedOrInventedCategoryRejected() throws {
        XCTAssertEqual(try DeskResult.parse(#"{"activity":"study","subject":"math"}"#), DeskResult(activity: .study, subject: .math))
        XCTAssertThrowsError(try DeskResult.parse(#"{"activity":"deep_focus","subject":"math"}"#))
        XCTAssertThrowsError(try DeskResult.parse(#"{"activity":"study"}"#))
        XCTAssertThrowsError(try DeskResult.parse("not JSON"))
    }
    func testSharedPayloadHasNoPrivateFields() throws {
        let card = SharedCard(id: UUID(),user_id: UUID(),duration_seconds: 1500,subject: "unknown",completed_at: .now)
        let data = try JSONEncoder().encode(card)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String:Any])
        XCTAssertEqual(Set(object.keys), ["id","user_id","duration_seconds","subject","completed_at"])
    }
    @MainActor func testSessionPersistenceAndCascadingObservation() throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let session = FocusSession(targetMinutes: 25)
        session.selfRating = 4; session.activeSeconds = 125
        let observation = DeskObservation(offset: 0, result: .init(activity: .study, subject: .english))
        observation.coveredUntil = 60; session.observations.append(observation)
        context.insert(session); try context.save()
        XCTAssertEqual(try context.fetch(FetchDescriptor<FocusSession>()).first?.selfRating,4)
        XCTAssertEqual(session.estimatedSeconds,60)
        context.delete(session); try context.save()
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<DeskObservation>()),0)
    }
    func testStillnessNeedsThirtySecondsAndResetsOnMotionAndGaps() {
        var evidence = FocusEvidence()
        let learning = DeskResult(activity: .study, subject: .math, cue: .engaged)
        XCTAssertEqual(evidence.evaluate(result: learning, motion: nil, interval: 0, usable: true).state, .unknown)
        for _ in 0..<2 { XCTAssertEqual(evidence.evaluate(result: learning, motion: 0.001, interval: 10, usable: true).state, .focused) }
        XCTAssertEqual(evidence.evaluate(result: learning, motion: 0.001, interval: 10, usable: true), .init(state: .still, reason: .lowMotion))
        XCTAssertEqual(evidence.evaluate(result: learning, motion: 0.05, interval: 10, usable: true).state, .focused)
        XCTAssertEqual(evidence.stillSeconds, 0)
        _ = evidence.evaluate(result: learning, motion: 0, interval: 20, usable: true)
        XCTAssertEqual(evidence.evaluate(result: learning, motion: 0, interval: 25, usable: true).state, .unknown)
        XCTAssertEqual(evidence.stillSeconds, 0)
        XCTAssertEqual(evidence.evaluate(result: learning, motion: 0.5, interval: 10, usable: true).state, .unknown)
        XCTAssertEqual(evidence.evaluate(result: learning, motion: 0, interval: 10, usable: false).state, .unknown)
        XCTAssertEqual(evidence.evaluate(result: .init(activity: .study, subject: .math, cue: .unclear), motion: 0, interval: 10, usable: true).state, .unknown)
        XCTAssertEqual(evidence.evaluate(result: .init(activity: .study, subject: .math, cue: .distracted), motion: 0, interval: 10, usable: true).state, .distracted)
        XCTAssertEqual(evidence.evaluate(result: .init(activity: .away, subject: .unknown, cue: .absent), motion: 0, interval: 10, usable: true).state, .away)
    }
    func testFocusPercentUsesWholeSessionButScoreExcludesUnknown() {
        let summary = FocusSummary(spans: [
            .init(start: 0, end: 60, state: .focused),
            .init(start: 60, end: 80, state: .still),
            .init(start: 100, end: 110, state: .away),
            .init(start: 110, end: 120, state: .distracted)
        ], elapsed: 120)
        XCTAssertEqual(summary.focusPercent, 50)
        XCTAssertEqual(summary.assessedPercent, 60)
        XCTAssertEqual(summary.unknown, 20)
        XCTAssertEqual(summary.coveragePercent, 83)
        XCTAssertEqual(summary.score(rating: 5), 72)
        XCTAssertEqual(summary.score(rating: 1), 42)
        XCTAssertNil(summary.score(rating: nil))
        XCTAssertNil(summary.score(rating: 6))
        let missing = FocusSummary(spans: [], elapsed: 120)
        XCTAssertNil(missing.focusPercent); XCTAssertNil(missing.score(rating: 5))
        let sparse = FocusSummary(spans: [.init(start: 0, end: 30, state: .focused)], elapsed: 100)
        XCTAssertEqual(sparse.focusPercent, 30); XCTAssertNil(sparse.score(rating: 5))
        let short = FocusSummary(spans: [.init(start: 0, end: 20, state: .focused)], elapsed: 20)
        XCTAssertNil(short.score(rating: 5))
    }
    func testCoverageClipsOverlapsAndOutOfBounds() {
        let summary = FocusSummary(spans: [
            .init(start: 20, end: 70, state: .still),
            .init(start: -10, end: 30, state: .focused),
            .init(start: 70, end: 200, state: .away)
        ], elapsed: 100)
        XCTAssertEqual(summary.focused, 30)
        XCTAssertEqual(summary.still, 40)
        XCTAssertEqual(summary.away, 30)
        XCTAssertEqual(summary.unknown, 0)
        XCTAssertEqual(summary.coveragePercent, 100)
    }
    func testMotionSignatureRejectsCoveredCameraAndIgnoresExposureShift() {
        XCTAssertFalse(MotionSignature(rgb: Data(repeating: 0, count: 32 * 32 * 3), dimension: 32).usable)
        XCTAssertFalse(MotionSignature(rgb: Data(repeating: 128, count: 32 * 32 * 3), dimension: 32).usable)
        var bytes = [UInt8](repeating: 0, count: 32 * 32 * 3)
        for i in bytes.indices { bytes[i] = (i / 3) % 2 == 0 ? 60 : 170 }
        let first = MotionSignature(rgb: Data(bytes), dimension: 32)
        let shifted = MotionSignature(rgb: Data(bytes.map { $0 + 20 }), dimension: 32)
        XCTAssertTrue(first.usable)
        XCTAssertEqual(first.difference(from: shifted) ?? 1, 0, accuracy: 0.00001)
        XCTAssertNil(first.difference(from: MotionSignature(rgb: Data(), dimension: 32)))
    }
    func testVisionCueParsingAndLegacyDataRemainUnknown() throws {
        let result = try DeskResult.parse(#"{"activity":"study","subject":"math","cue":"engaged"}"#)
        XCTAssertEqual(result.cue, .engaged)
        XCTAssertThrowsError(try DeskResult.parse(#"{"activity":"study","subject":"math","cue":"mind_reading"}"#))
        XCTAssertNil(try DeskResult.parse(#"{"activity":"study","subject":"math"}"#).cue)
        let old = DeskObservation(offset: 0, result: .init(activity: .study, subject: .math))
        old.coveredUntil = 60
        XCTAssertEqual(old.focusState, .unknown)
        let session = FocusSession(targetMinutes: 25)
        session.activeSeconds = 60; session.observations = [old]
        XCTAssertEqual(session.estimatedSeconds, 60)
        XCTAssertNil(session.focusSummary.score(rating: 5))
        old.focusStateRaw = FocusState.focused.rawValue
        old.focusReasonRaw = FocusReason.manual.rawValue
        XCTAssertEqual(session.focusSummary.score(rating: 5), 100)
    }
    @MainActor func testFocusFieldsSurviveSaveAndRefetch() throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let session = FocusSession(targetMinutes: 25)
        session.activeSeconds = 60; session.selfRating = 4
        let observation = DeskObservation(offset: 0, result: .init(activity: .study, subject: .math, cue: .engaged))
        observation.coveredUntil = 60; observation.focusStateRaw = FocusState.still.rawValue
        observation.focusReasonRaw = FocusReason.lowMotion.rawValue; observation.motionValue = 0.001; observation.inferenceDuration = 4
        session.observations = [observation]; container.mainContext.insert(session); try container.mainContext.save()
        let context = ModelContext(container)
        let saved = try XCTUnwrap(context.fetch(FetchDescriptor<FocusSession>()).first)
        XCTAssertEqual(saved.focusSummary.still, 60)
        XCTAssertEqual(saved.focusSummary.score(rating: saved.selfRating), 23)
        XCTAssertEqual(saved.observations.first?.focusReason, .lowMotion)
    }

    @MainActor func testSaveProfileUsesSubmittedSnapshotAndSkipsLocalSaveOnFailure() async throws {
        let suiteName = "FoLogTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let userID = UUID()
        var patchBodies: [[String: Any]] = []
        var shouldFail = false
        var continuation: CheckedContinuation<Void, Never>?
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            let url = try XCTUnwrap(request.url)
            if request.httpMethod == "PATCH" {
                if let body = request.httpBody, let json = try JSONSerialization.jsonObject(with: body) as? [String: Any] {
                    patchBodies.append(json)
                }
                await withCheckedContinuation { continuation = $0 }
                if shouldFail {
                    return (Data(), HTTPURLResponse(url: url, statusCode: 500, httpVersion: nil, headerFields: nil)!)
                }
                return (Data("[]".utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            return (Data("[]".utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        social.authenticateForTesting(userID: userID)

        var draftName = "  あお  "
        var draftAvatar = 1
        let submitted = LocalProfile(name: draftName, avatar: draftAvatar)
        let saveTask = Task { await social.saveProfile(submitted, defaults: defaults) }
        while continuation == nil { await Task.yield() }
        draftName = "あおい"
        draftAvatar = 3
        continuation?.resume(); continuation = nil
        let succeeded = await saveTask.value

        XCTAssertTrue(succeeded)
        XCTAssertEqual(patchBodies.first?["display_name"] as? String, "あお")
        XCTAssertEqual(patchBodies.first?["avatar"] as? Int, 1)
        XCTAssertEqual(LocalProfile.load(userID: userID, defaults: defaults), LocalProfile(name: "あお", avatar: 1))
        XCTAssertNotEqual(LocalProfile.load(userID: userID, defaults: defaults).name, draftName)

        shouldFail = true
        let failedTask = Task { await social.saveProfile(LocalProfile(name: "はる", avatar: 2), defaults: defaults) }
        while continuation == nil { await Task.yield() }
        continuation?.resume(); continuation = nil
        let failed = await failedTask.value

        XCTAssertFalse(failed)
        XCTAssertNotNil(social.errorMessage)
        XCTAssertEqual(LocalProfile.load(userID: userID, defaults: defaults), LocalProfile(name: "あお", avatar: 1))
    }

    @MainActor func testInitialProfileRetriesAndDoesNotOverwriteAnExistingRemoteName() async throws {
        let suite = "FoLogTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let local = LocalProfile(name: "あお", avatar: 2)
        local.save(userID: nil, defaults: defaults)
        let newAccount = UUID(), returningAccount = UUID()
        var writes: [LocalProfile] = []
        var online = false
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            guard online else { throw URLError(.notConnectedToInternet) }
            let url = try XCTUnwrap(request.url)
            var json = "null"
            if request.httpMethod == "GET" {
                if url.query?.contains(newAccount.uuidString) == true {
                    json = writes.isEmpty ? #"[{"display_name":"ともだち","avatar":0}]"# : #"[{"display_name":"あお","avatar":2}]"#
                } else {
                    json = #"[{"display_name":"はる","avatar":3}]"#
                }
            } else if request.httpMethod == "PATCH" {
                let filters = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                XCTAssertEqual(filters?.first(where: { $0.name == "display_name" })?.value, "eq.ともだち")
                XCTAssertEqual(filters?.first(where: { $0.name == "avatar" })?.value, "eq.0")
                let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
                writes.append(LocalProfile(name: try XCTUnwrap(body["display_name"] as? String), avatar: try XCTUnwrap(body["avatar"] as? Int)))
            }
            return (Data(json.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        social.authenticateForTesting(userID: newAccount)
        do {
            try await social.syncInitialProfile(defaults: defaults)
            XCTFail("An offline import must remain pending.")
        } catch let error as URLError { XCTAssertEqual(error.code, .notConnectedToInternet) }
        XCTAssertFalse(LocalProfile.hasSavedProfile(userID: newAccount, defaults: defaults))
        online = true
        try await social.syncInitialProfile(defaults: defaults)
        try await social.syncInitialProfile(defaults: defaults)
        XCTAssertEqual(LocalProfile.load(userID: newAccount, defaults: defaults), local)

        social.authenticateForTesting(userID: returningAccount)
        try await social.syncInitialProfile(defaults: defaults)
        XCTAssertEqual(LocalProfile.load(userID: returningAccount, defaults: defaults), LocalProfile(name: "はる", avatar: 3))
        XCTAssertEqual(writes, [local])
    }

    @MainActor func testReactionsLoadReplaceAndRemoveWhileOwnCardAndOfflineRefreshStayQuiet() async throws {
        let account = UUID()
        let card = FriendCard(id: UUID(), user_id: UUID(), display_name: "はる", avatar: 0, duration_seconds: 1500,
                              subject: "math", completed_at: .now, reactions: 3)
        let ownCard = FriendCard(id: UUID(), user_id: account, display_name: "あお", avatar: 0, duration_seconds: 1500,
                                 subject: "english", completed_at: .now, reactions: 0)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        var online = true
        var writes: [String] = []
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            guard online else { throw URLError(.notConnectedToInternet) }
            let url = try XCTUnwrap(request.url)
            var data = Data("[]".utf8)
            switch url.lastPathComponent {
            case "friend_cards": data = try encoder.encode([card, ownCard])
            case "reactions":
                if request.httpMethod == "POST" {
                    let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String])
                    XCTAssertEqual(body["card_id"], card.id.uuidString)
                    XCTAssertEqual(body["user_id"], account.uuidString)
                    writes.append(try XCTUnwrap(body["emoji"]))
                    XCTAssertEqual(request.value(forHTTPHeaderField: "Prefer"), "resolution=merge-duplicates")
                } else if request.httpMethod == "DELETE" {
                    let filters = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                    XCTAssertEqual(filters?.first(where: { $0.name == "user_id" })?.value, "eq.\(account)")
                    writes.append(try XCTUnwrap(filters?.first(where: { $0.name == "emoji" })?.value))
                } else {
                    data = try JSONSerialization.data(withJSONObject: [["card_id": card.id.uuidString, "emoji": "❤️"]])
                }
            default: break
            }
            return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        social.authenticateForTesting(userID: account)
        await social.refresh()
        XCTAssertEqual(social.ownReactions[card.id], .heart)
        let rotated = try await social.react(card, with: .applause)
        XCTAssertTrue(rotated)
        XCTAssertEqual(social.ownReactions[card.id], .applause)
        XCTAssertEqual(social.cards.first?.reactions, 3)
        try await social.react(card, with: .applause)
        let selfReaction = try await social.react(ownCard, with: .sprout)
        XCTAssertFalse(selfReaction)
        XCTAssertNil(social.ownReactions[card.id])
        XCTAssertEqual(social.cards.first?.reactions, 2)
        XCTAssertEqual(writes, ["👏", "eq.👏"])

        online = false
        await social.refresh()
        XCTAssertTrue(social.refreshFailed)
        XCTAssertNil(social.errorMessage)
        XCTAssertEqual(social.cards.first?.reactions, 2)
        online = true
        await social.refresh()
        XCTAssertFalse(social.refreshFailed)
    }

    @MainActor func testGroupInvitationIsListedAndAcceptedExplicitly() async throws {
        let group = UUID(), inviter = UUID()
        var accepted: Bool?
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            let url = try XCTUnwrap(request.url)
            var data = Data("[]".utf8)
            switch url.lastPathComponent {
            case "group_invitations" where accepted == nil:
                data = try JSONSerialization.data(withJSONObject: [["group_id": group.uuidString, "name": "朝活", "emoji": "☀️", "invited_by": inviter.uuidString, "inviter_name": "あお", "inviter_avatar": 0, "member_count": 1]])
            case "respond_group_invitation":
                let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
                XCTAssertEqual(body["target_group"] as? String, group.uuidString)
                accepted = try XCTUnwrap(body["accept"] as? Bool)
                data = Data("true".utf8)
            default: break
            }
            return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        social.authenticateForTesting(userID: UUID())
        await social.refresh()
        let invitation = try XCTUnwrap(social.groupInvitations.first)
        XCTAssertEqual(invitation.inviter_name, "あお")
        let joined = await social.respond(to: invitation, accept: true)
        XCTAssertTrue(joined)
        XCTAssertEqual(accepted, true)
        XCTAssertTrue(social.groupInvitations.isEmpty)
    }

    @MainActor func testShareStatusStaysPendingWhileOfflineAndBecomesSharedAfterFlush() async throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, FocusSchedule.self, ShareJob.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let userID = UUID()
        var online = false
        var uploadedIDs: [UUID] = []
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            guard online, let url = request.url else { throw URLError(.notConnectedToInternet) }
            let uploading = request.httpMethod == "POST" && url.path.hasSuffix("/shared_cards")
            if uploading {
                let card = try JSONDecoder.fixtureDecoder.decode(SharedCard.self, from: XCTUnwrap(request.httpBody))
                uploadedIDs.append(card.id)
            }
            let code = uploading ? 201 : 200
            return (Data("[]".utf8), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
        social.authenticateForTesting(userID: userID)

        let session = FocusSession(targetMinutes: 25, subject: .math)
        session.activeSeconds = 1500
        session.endedAt = .now
        context.insert(session)
        try context.save()

        let identity = ShareIdentity(sessionID: session.id, account: userID)
        func jobs() throws -> [ShareJob] {
            try context.fetch(FetchDescriptor<ShareJob>())
        }
        await social.checkShareStatus(identity)
        XCTAssertEqual(social.shareStatus(identity, jobs: try jobs()), .unavailable)

        social.enqueue(session, identity: identity, context: context)
        await social.flush(context)
        XCTAssertEqual(try jobs().map(\.sessionID), [identity.cardID])
        XCTAssertEqual(social.shareStatus(identity, jobs: try jobs()), .pending)
        XCTAssertNil(social.errorMessage)

        online = true
        await social.flush(context)
        XCTAssertTrue(try jobs().isEmpty)
        XCTAssertEqual(uploadedIDs, [identity.cardID])
        XCTAssertEqual(social.shareStatus(identity, jobs: try jobs()), .shared)
    }

    @MainActor func testAccountSwitchDoesNotAdoptAnotherAccountsLegacyShare() async throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, ShareJob.self,
            configurations: .init(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let session = FocusSession(targetMinutes: 25)
        session.endedAt = .now
        session.shared = true
        context.insert(session)
        try context.save()
        let first = ShareIdentity(sessionID: session.id, account: UUID())
        let second = ShareIdentity(sessionID: session.id, account: UUID())
        var cloud = [session.id: first.account]
        var allowDelete = true
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            let url = try XCTUnwrap(request.url)
            let ok = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            guard url.path == "/rest/v1/shared_cards" else { return (Data("[]".utf8), ok) }
            if request.httpMethod == "POST" {
                let card = try JSONDecoder.fixtureDecoder.decode(SharedCard.self, from: XCTUnwrap(request.httpBody))
                XCTAssertNil(cloud[card.id])
                cloud[card.id] = card.user_id
                return (Data("[]".utf8), ok)
            }
            let filters = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            let owner = try XCTUnwrap(filters.first { $0.name == "user_id" }?.value)
            let ids = try XCTUnwrap(filters.first { $0.name == "id" }?.value)
            let matching = cloud.keys.filter { id in
                cloud[id].map { owner == "eq.\($0)" } == true && ids.contains(id.uuidString)
            }
            if request.httpMethod == "DELETE", allowDelete { matching.forEach { cloud.removeValue(forKey: $0) } }
            return (try JSONSerialization.data(withJSONObject: matching.map { ["id": $0.uuidString] }), ok)
        }

        social.authenticateForTesting(userID: first.account)
        await social.checkShareStatus(first)
        XCTAssertEqual(social.shareStatus(first, jobs: []), .shared)

        let legacyPayload = SharedCard(id: session.id, user_id: first.account, duration_seconds: 60,
                                       subject: Subject.math.rawValue, completed_at: .now)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let legacyJob = ShareJob(sessionID: session.id, payload: try encoder.encode(legacyPayload))
        context.insert(legacyJob)
        try context.save()

        social.authenticateForTesting(userID: second.account)
        await social.checkShareStatus(second)
        XCTAssertEqual(social.shareStatus(second, jobs: [legacyJob]), .unshared)
        social.enqueue(session, identity: second, context: context)
        await social.flush(context)
        XCTAssertEqual(cloud, [session.id: first.account, second.cardID: second.account])

        allowDelete = false
        await social.unshare(second, context: context)
        XCTAssertEqual(social.shareStatus(second, jobs: []), .shared)
        XCTAssertNotNil(social.errorMessage)
        allowDelete = true
        await social.unshare(second, context: context)
        XCTAssertEqual(social.shareStatus(second, jobs: []), .unshared)
        XCTAssertEqual(cloud, [session.id: first.account])
        XCTAssertEqual(try context.fetch(FetchDescriptor<ShareJob>()).map(\.sessionID), [session.id])

        social.authenticateForTesting(userID: first.account)
        await social.checkShareStatus(first)
        XCTAssertEqual(social.shareStatus(first, jobs: [legacyJob]), .pending)
        await social.unshare(first, context: context)
        XCTAssertTrue(cloud.isEmpty)
        XCTAssertEqual(social.shareStatus(first, jobs: []), .unshared)
        XCTAssertTrue(try context.fetch(FetchDescriptor<ShareJob>()).isEmpty)
    }
}

private extension JSONDecoder {
    static var fixtureDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
