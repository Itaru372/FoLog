import XCTest
import SwiftData
import CoreImage
import Security
@testable import FoLog

final class FoLogTests: XCTestCase {
    func testMinuteDialMotion() {
        var dial = MinuteDialMotion()
        func move(_ degrees: Double, _ minutes: Int) -> Int {
            dial.move(to: degrees * .pi / 180, minutes: minutes)
        }
        XCTAssertEqual(move(178, 25), 25)
        XCTAssertEqual(move(-179, 25), 25)
        XCTAssertEqual(move(-175, 25), 26)
        XCTAssertEqual(move(171, 26), 24)
        XCTAssertEqual(move(140, 5), 5)
        XCTAssertEqual(move(147, 5), 6)
        XCTAssertEqual(move(170, 180), 180)
        XCTAssertEqual(move(163, 180), 179)
        XCTAssertEqual(dial.move(to: nil, minutes: 179), 179)
        XCTAssertEqual(move(0, 179), 179)
    }

    func testGoalDialBoundsAndLegacyMinutes() {
        XCTAssertEqual(GoalPeriod.daily.stops(including: 60), Array(stride(from: 10, through: 600, by: 10)))
        XCTAssertEqual(GoalPeriod.weekly.stops(including: 300), Array(stride(from: 30, through: 4200, by: 30)))
        XCTAssertEqual(Array(GoalPeriod.daily.stops(including: 15).prefix(3)), [10, 15, 20])
        XCTAssertEqual(Array(GoalPeriod.weekly.stops(including: 315)[9...11]), [300, 315, 330])

    }

    func testOnboardingGoalStopsKeepAnExistingGoalAndStayInsideSettingsBounds() {
        let stops = OnboardingGoal.stops(including: 60)
        XCTAssertEqual(stops.first, 30)
        XCTAssertEqual(stops.last, GoalPeriod.daily.bounds.upperBound)
        XCTAssertEqual(stops.count, 20)
        // A goal set earlier in settings stays selectable instead of snapping to a half hour.
        XCTAssertEqual(Array(OnboardingGoal.stops(including: 50).prefix(3)), [30, 50, 60])
        XCTAssertTrue(OnboardingGoal.stops(including: 10).allSatisfy { GoalPeriod.daily.bounds.contains($0) })
        XCTAssertEqual(OnboardingGoal.spoken(30), DurationCopy.minutes(30))
        XCTAssertEqual(OnboardingGoal.spoken(120), DurationCopy.hoursAndMinutes(120))
        XCTAssertEqual(OnboardingGoal.spoken(390), DurationCopy.hoursAndMinutes(390))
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
        XCTAssertFalse(GroupEmojiChoices.values(subjects: [.math, .english, .science, .social]).contains("🌏"))
        XCTAssertEqual(Array(GroupEmojiChoices.values(subjects: [.unknown, .other]).prefix(4)), ["🎧", "🪩", "🧃", "🌙"])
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

    @MainActor func testMissingAIAllowsSessionWithoutAIScoring() async throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let focus = FocusCoordinator(modelIsReady: { false })
        await focus.attach(container.mainContext)
        await focus.start(minutes: 25, cameraEnabled: false)
        let active = try XCTUnwrap(focus.active)
        XCTAssertNil(focus.errorMessage)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<FocusSession>()), 1)
        focus.finish()
        XCTAssertNil(focus.active)
        XCTAssertTrue(active.observations.isEmpty)
        XCTAssertEqual(active.focusSummary.scoreAvailability(rating: 4, modelInstalled: false), .needsModel)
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
        let count = Activity.allCases.count * Subject.aiCases.count * VisualCue.allCases.count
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
        XCTAssertEqual(evidence.evaluate(result: learning, motion: nil, sampleInterval: 0, coveredSeconds: 0, usable: true).state, .unknown)
        for _ in 0..<2 {
            XCTAssertEqual(evidence.evaluate(result: learning, motion: 0.001, sampleInterval: 10, coveredSeconds: 10, usable: true).state, .focused)
        }
        XCTAssertEqual(evidence.evaluate(result: learning, motion: 0.001, sampleInterval: 10, coveredSeconds: 10, usable: true), .init(state: .still, reason: .lowMotion))
        XCTAssertEqual(evidence.evaluate(result: learning, motion: 0.05, sampleInterval: 10, coveredSeconds: 10, usable: true).state, .focused)
        XCTAssertEqual(evidence.stillSeconds, 0)
        _ = evidence.evaluate(result: learning, motion: 0, sampleInterval: 20, coveredSeconds: 10, usable: true)
        XCTAssertEqual(evidence.evaluate(result: learning, motion: 0, sampleInterval: 25, coveredSeconds: 10, usable: true).state, .unknown)
        XCTAssertEqual(evidence.stillSeconds, 0)
        XCTAssertEqual(evidence.evaluate(result: learning, motion: 0.5, sampleInterval: 10, coveredSeconds: 10, usable: true).state, .unknown)
        XCTAssertEqual(evidence.evaluate(result: learning, motion: 0, sampleInterval: 10, coveredSeconds: 10, usable: false).state, .unknown)
        XCTAssertEqual(evidence.evaluate(result: .init(activity: .study, subject: .math, cue: .unclear), motion: 0, sampleInterval: 10, coveredSeconds: 10, usable: true).state, .unknown)
        XCTAssertEqual(evidence.evaluate(result: .init(activity: .study, subject: .math, cue: .distracted), motion: 0, sampleInterval: 10, coveredSeconds: 10, usable: true).state, .distracted)
        XCTAssertEqual(evidence.evaluate(result: .init(activity: .away, subject: .unknown, cue: .absent), motion: 0, sampleInterval: 10, coveredSeconds: 10, usable: true).state, .away)
    }

    func testStillnessCountsOnlyCoveredSecondsWhenSamplingSlows() {
        var evidence = FocusEvidence()
        let learning = DeskResult(activity: .study, subject: .math, cue: .engaged)
        for _ in 0..<2 {
            let decision = evidence.evaluate(result: learning, motion: 0.001, sampleInterval: 15, coveredSeconds: 10, usable: true)
            XCTAssertEqual(decision.state, .focused)
        }
        XCTAssertEqual(evidence.stillSeconds, 20)

        let decision = evidence.evaluate(result: learning, motion: 0.001, sampleInterval: 15, coveredSeconds: 10, usable: true)
        XCTAssertEqual(decision, .init(state: .still, reason: .lowMotion))
        XCTAssertEqual(evidence.stillSeconds, 30)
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
        XCTAssertEqual(summary.displayedFocusPercent, 60)
        XCTAssertEqual(summary.unknown, 20)
        XCTAssertEqual(summary.coveragePercent, 83)
        XCTAssertEqual(summary.score(rating: 5), 72)
        XCTAssertEqual(summary.score(rating: 1), 42)
        XCTAssertNil(summary.score(rating: nil))
        XCTAssertNil(summary.score(rating: 6))
        let missing = FocusSummary(spans: [], elapsed: 120)
        XCTAssertNil(missing.focusPercent); XCTAssertNil(missing.score(rating: 5))
        let sparse = FocusSummary(spans: [.init(start: 0, end: 30, state: .focused)], elapsed: 100)
        XCTAssertNil(sparse.displayedFocusPercent)
        XCTAssertEqual(sparse.focusPercent, 30); XCTAssertNil(sparse.score(rating: 5))
        let short = FocusSummary(spans: [.init(start: 0, end: 20, state: .focused)], elapsed: 20)
        XCTAssertNil(short.displayedFocusPercent)
        XCTAssertNil(short.score(rating: 5))
    }
    func testDisplayEstimateRoundsWithoutChangingTheUnderlyingScore() {
        XCTAssertEqual(FocusScoreAvailability.available(81).displayEstimate, 80)
        XCTAssertEqual(FocusScoreAvailability.available(83).displayEstimate, 85)
        XCTAssertEqual(FocusScoreAvailability.available(99).displayEstimate, 100)
        XCTAssertNil(FocusScoreAvailability.needsRating.displayEstimate)
    }

    func testFocusScoreAvailabilityDistinguishesMissingModelRatingAndInsufficientData() {
        let scorable = FocusSummary(spans: [
            .init(start: 0, end: 60, state: .focused),
            .init(start: 60, end: 80, state: .still),
            .init(start: 100, end: 110, state: .away),
            .init(start: 110, end: 120, state: .distracted)
        ], elapsed: 120)
        XCTAssertEqual(scorable.scoreAvailability(rating: 5, modelInstalled: true), .available(72))
        XCTAssertEqual(scorable.scoreAvailability(rating: 5, modelInstalled: false), .available(72))
        XCTAssertEqual(scorable.scoreAvailability(rating: nil, modelInstalled: true), .needsRating)
        XCTAssertEqual(scorable.scoreAvailability(rating: nil, modelInstalled: false), .needsRating)

        let noObservations = FocusSummary(spans: [], elapsed: 120)
        XCTAssertEqual(noObservations.scoreAvailability(rating: 4, modelInstalled: false), .needsModel)
        XCTAssertEqual(noObservations.scoreAvailability(rating: 4, modelInstalled: true), .insufficientData)

        let tooShort = FocusSummary(spans: [.init(start: 0, end: 20, state: .focused)], elapsed: 20)
        XCTAssertEqual(tooShort.scoreAvailability(rating: 4, modelInstalled: false), .insufficientData)
        XCTAssertEqual(tooShort.scoreAvailability(rating: 4, modelInstalled: true), .insufficientData)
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
    func testFocusTimelineMergesConsecutiveSpansAndKeepsLongUnknownGaps() {
        let merged = FocusTimelineLayout.segments(spans: [
            .init(start: 0, end: 100, state: .focused),
            .init(start: 100, end: 200, state: .focused),
            .init(start: 220, end: 400, state: .focused),
            .init(start: 400, end: 490, state: .still),
            .init(start: 510, end: 700, state: .focused),
            .init(start: 820, end: 1180, state: .focused)
        ], elapsed: 1200)
        XCTAssertEqual(merged, [
            .init(start: 0, end: 400, state: .focused),
            .init(start: 400, end: 510, state: .still),
            .init(start: 510, end: 700, state: .focused),
            .init(start: 820, end: 1200, state: .focused)
        ])
        XCTAssertEqual(FocusTimelineLayout.segments(spans: [.init(start: 0, end: 100, state: .unknown)], elapsed: 100), [])
        XCTAssertEqual(FocusTimelineLayout.segments(spans: [.init(start: 0, end: 10, state: .focused)], elapsed: 0), [])
    }
    func testFocusTimelinePreservesManualUnknownGapsWhileBridgingInferenceGaps() {
        let segments = FocusTimelineLayout.segments(spans: [
            .init(start: 0, end: 10, state: .unknown, manual: true),
            .init(start: 10, end: 100, state: .focused),
            .init(start: 100, end: 110, state: .unknown, manual: false),
            .init(start: 110, end: 200, state: .focused),
            .init(start: 200, end: 210, state: .unknown, manual: true),
            .init(start: 210, end: 300, state: .focused),
            .init(start: 300, end: 330, state: .still),
            .init(start: 330, end: 340, state: .unknown, manual: true),
            .init(start: 340, end: 590, state: .focused),
            .init(start: 590, end: 600, state: .unknown, manual: true)
        ], elapsed: 600)
        XCTAssertEqual(segments, [
            .init(start: 10, end: 200, state: .focused),
            .init(start: 210, end: 300, state: .focused),
            .init(start: 300, end: 330, state: .still),
            .init(start: 340, end: 590, state: .focused)
        ])

        let session = FocusSession(targetMinutes: 10, subject: .math)
        session.activeSeconds = 600
        let first = DeskObservation(offset: 0, result: .init(activity: .study, subject: .math, cue: .engaged))
        first.coveredUntil = 200; first.focusStateRaw = FocusState.focused.rawValue
        let edited = DeskObservation(offset: 200, result: .init(activity: .study, subject: .math, cue: .engaged))
        edited.coveredUntil = 210; edited.source = "manual"
        edited.focusStateRaw = FocusState.unknown.rawValue; edited.focusReasonRaw = FocusReason.manual.rawValue
        let second = DeskObservation(offset: 210, result: .init(activity: .study, subject: .math, cue: .engaged))
        second.coveredUntil = 600; second.focusStateRaw = FocusState.focused.rawValue
        session.observations = [first, edited, second]
        XCTAssertEqual(FocusTimelineLayout.segments(spans: session.focusSpans, elapsed: session.activeSeconds), [
            .init(start: 0, end: 200, state: .focused),
            .init(start: 210, end: 600, state: .focused)
        ])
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

    @MainActor func testProfilePhotoCanBeSavedAndRemovedOfflineWithoutANickname() async throws {
        let suite = "FoLogTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { _ in
            XCTFail("Changing a private photo must not contact the server.")
            throw URLError(.notConnectedToInternet)
        }
        let account = UUID()
        social.authenticateForTesting(userID: account)
        let withPhoto = LocalProfile(photo: Data([1, 2, 3]))

        let saved = await social.saveProfile(withPhoto, defaults: defaults)
        XCTAssertTrue(saved)
        XCTAssertEqual(LocalProfile.load(userID: account, defaults: defaults), withPhoto)
        XCTAssertNil(LocalProfile.load(userID: nil, defaults: defaults).photo)
        XCTAssertNil(LocalProfile.load(userID: UUID(), defaults: defaults).photo)
        XCTAssertFalse(LocalProfile.hasSavedProfile(userID: account, defaults: defaults))

        let removed = await social.saveProfile(LocalProfile(), defaults: defaults)
        XCTAssertTrue(removed)
        XCTAssertNil(LocalProfile.load(userID: account, defaults: defaults).photo)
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

    func testReactionOrderUsesFrequencyThenRecencyWithinSupportedChoices() {
        let history = ["🫶", "🔥", "👏", "🔥"]
        XCTAssertEqual(CardReaction.ranked(CardReaction.allCases, history: []), CardReaction.allCases)
        XCTAssertEqual(Array(CardReaction.ranked(CardReaction.allCases, history: history).prefix(4)),
                       [.fire, .hands, .applause, .heart])
        XCTAssertEqual(CardReaction.ranked(CardReaction.original, history: history),
                       [.applause, .heart, .sprout, .sparkle])
    }

    @MainActor func testReactionsLoadReplaceAndRemoveWhileOwnCardAndOfflineRefreshStayQuiet() async throws {
        let account = UUID()
        let card = FriendCard(id: UUID(), user_id: UUID(), display_name: "はる", avatar: 0, duration_seconds: 1500,
                              subject: "math", completed_at: .now, reactions: 3)
        let ownCard = FriendCard(id: UUID(), user_id: account, display_name: "あお", avatar: 0, duration_seconds: 1500,
                                 subject: "english", completed_at: .now, reactions: 0)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        var online = true
        var supportsV2 = false
        var writes: [String] = []
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            guard online else { throw URLError(.notConnectedToInternet) }
            let url = try XCTUnwrap(request.url)
            var data = Data("[]".utf8)
            switch url.lastPathComponent {
            case "supports_more_reactions_v2": data = Data((supportsV2 ? "true" : "false").utf8)
            case "friend_cards": data = try encoder.encode([card, ownCard])
            case "reactions":
                XCTAssertFalse(supportsV2)
                XCTAssertEqual(request.httpMethod, "GET")
                data = try JSONSerialization.data(withJSONObject: [["card_id": card.id.uuidString, "emoji": "❤️"]])
            case "own_reactions_v2":
                XCTAssertTrue(supportsV2)
                data = try JSONSerialization.data(withJSONObject: [["card_id": card.id.uuidString, "emoji": "🎉"]])
            case "set_card_reaction_v2":
                let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
                XCTAssertEqual(body["target_card"] as? String, card.id.uuidString)
                if let emoji = body["reaction"] as? String {
                    writes.append(emoji)
                } else {
                    XCTAssertTrue(body["reaction"] is NSNull)
                    writes.append(try XCTUnwrap(body["expected_reaction"] as? String))
                }
            default: break
            }
            return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        social.authenticateForTesting(userID: account)
        await social.refresh()
        XCTAssertEqual(social.ownReactions[card.id], .heart)
        XCTAssertEqual(social.reactionChoices, CardReaction.original)
        supportsV2 = true
        await social.refresh()
        XCTAssertEqual(social.ownReactions[card.id], .celebrate)
        XCTAssertEqual(Array(social.reactionChoices.prefix(5)), [.heart, .celebrate, .perfect, .surprised, .smile])
        let rotated = try await social.react(card, with: .applause)
        XCTAssertTrue(rotated)
        XCTAssertEqual(social.ownReactions[card.id], .applause)
        XCTAssertEqual(social.cards.first?.reactions, 3)
        try await social.react(card, with: .applause)
        let selfReaction = try await social.react(ownCard, with: .sprout)
        XCTAssertFalse(selfReaction)
        XCTAssertNil(social.ownReactions[card.id])
        XCTAssertEqual(social.cards.first?.reactions, 2)
        XCTAssertEqual(writes, ["👏", "👏"])
        XCTAssertEqual(social.reactionChoices.first, .applause)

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

    @MainActor func testReportIsAPlainInsertBecauseReportsCannotBeUpdated() async throws {
        let account = UUID(), target = UUID()
        var bodies: [[String: String]] = []
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.path, "/rest/v1/reports")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertNil(request.value(forHTTPHeaderField: "Prefer"))
            bodies.append(try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String]))
            return (Data(), HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)!)
        }
        social.authenticateForTesting(userID: account)
        await social.report(FriendProfile(id: target, display_name: "はる", avatar: 0))
        XCTAssertEqual(bodies.count, 1)
        XCTAssertEqual(bodies.first?["reporter_id"], account.uuidString)
        XCTAssertEqual(bodies.first?["target_id"], target.uuidString)
        XCTAssertEqual(social.errorMessage, String(localized: "Report sent."))
    }

    @MainActor func testRejectedShareDoesNotHoldBackTheOthers() async throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, FocusSchedule.self, ShareJob.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let userID = UUID()
        var online = false
        var uploaded: [UUID] = []
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            guard online, let url = request.url else { throw URLError(.notConnectedToInternet) }
            var code = 200
            if request.httpMethod == "POST", url.path.hasSuffix("/shared_cards") {
                let card = try JSONDecoder.fixtureDecoder.decode(SharedCard.self, from: XCTUnwrap(request.httpBody))
                code = card.duration_seconds > 86_400 ? 400 : 201
                if code == 201 { uploaded.append(card.id) }
            }
            return (Data("[]".utf8), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
        social.authenticateForTesting(userID: userID)
        var identities: [ShareIdentity] = []
        for seconds in [90_000.0, 1500, 90_000] {
            let session = FocusSession(targetMinutes: 25)
            session.activeSeconds = seconds; session.endedAt = .now
            context.insert(session)
            let identity = ShareIdentity(sessionID: session.id, account: userID)
            social.enqueue(session, identity: identity, context: context)
            identities.append(identity)
        }
        await social.flush(context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ShareJob>()), 3)

        online = true
        await social.flush(context)
        XCTAssertEqual(uploaded, [identities[1].cardID])
        XCTAssertEqual(Set(try context.fetch(FetchDescriptor<ShareJob>()).map(\.sessionID)), [identities[0].cardID, identities[2].cardID])
        XCTAssertEqual(social.shareStatus(identities[1], jobs: []), .shared)
    }

    @MainActor func testSessionRestorationRetriesAfterTemporaryKeychainFailure() throws {
        let suite = "FoLogTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let userID = UUID()
        let store = AuthSessionStoreStub(userID: userID)
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)

        store.unavailable = true
        XCTAssertNil(SocialService(config: config, defaults: defaults, sessionStore: store).userID)
        store.unavailable = false
        XCTAssertEqual(SocialService(config: config, defaults: defaults, sessionStore: store).userID, userID)

        store.data = nil
        XCTAssertNil(SocialService(config: config, defaults: defaults, sessionStore: store).userID)
        XCTAssertNil(SocialService(config: config, defaults: defaults, sessionStore: store).userID)
        XCTAssertEqual(store.readCount, 3)
    }

    @MainActor func testSignOutRetriesKeychainDeletionWithoutRestoringSession() async throws {
        let suite = "FoLogTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, ShareJob.self,
            configurations: .init(isStoredInMemoryOnly: true))
        let userID = UUID()
        let store = AuthSessionStoreStub(userID: userID)
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config, defaults: defaults, sessionStore: store) { request in
            (Data(), HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: 204, httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertEqual(social.userID, userID)

        store.unavailable = true
        await social.signOut(context: container.mainContext)
        XCTAssertNil(social.userID)
        XCTAssertNotNil(store.data)
        XCTAssertNil(SocialService(config: config, defaults: defaults, sessionStore: store).userID)
        XCTAssertNotNil(store.data)

        store.unavailable = false
        XCTAssertNil(SocialService(config: config, defaults: defaults, sessionStore: store).userID)
        XCTAssertNil(store.data)
        XCTAssertNil(SocialService(config: config, defaults: defaults, sessionStore: store).userID)
        XCTAssertEqual(store.deleteCount, 3)
        XCTAssertEqual(store.readCount, 1)
    }

    @MainActor func testActivitySharingIsRememberedForEachAccountUntilSignOut() async throws {
        let suite = "FoLogTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, ShareJob.self,
            configurations: .init(isStoredInMemoryOnly: true))
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        func service() -> SocialService {
            SocialService(config: config, defaults: defaults) { request in
                (Data("[]".utf8), HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
        }
        let first = UUID(), second = UUID()
        let social = service()
        social.authenticateForTesting(userID: first)
        XCTAssertFalse(social.sharePresence)
        social.sharePresence = true

        let relaunched = service()
        XCTAssertFalse(relaunched.sharePresence)
        relaunched.authenticateForTesting(userID: second)
        XCTAssertFalse(relaunched.sharePresence)
        relaunched.authenticateForTesting(userID: first)
        XCTAssertTrue(relaunched.sharePresence)

        await relaunched.signOut(context: container.mainContext)
        XCTAssertFalse(relaunched.sharePresence)
        let afterSignOut = service()
        afterSignOut.authenticateForTesting(userID: first)
        XCTAssertFalse(afterSignOut.sharePresence)
    }

    @MainActor func testBlockedPeopleAreListedAndUnblockedByID() async throws {
        let blocked = UUID()
        var calls: [String] = []
        var online = true
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            guard online else { throw URLError(.notConnectedToInternet) }
            let url = try XCTUnwrap(request.url)
            calls.append(url.lastPathComponent)
            var data = Data("[]".utf8)
            if url.lastPathComponent == "blocked_list" {
                data = try JSONSerialization.data(withJSONObject: [["id": blocked.uuidString, "display_name": "はる", "avatar": 2]])
            } else if url.lastPathComponent == "unblock_user" {
                let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String])
                XCTAssertEqual(body, ["target": blocked.uuidString])
                data = Data()
            }
            return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        social.authenticateForTesting(userID: UUID())
        let users = try await social.blockedUsers()
        XCTAssertEqual(users.map(\.id), [blocked])
        XCTAssertEqual(users.first?.display_name, "はる")
        let unblocked = await social.unblock(users[0])
        XCTAssertTrue(unblocked)
        XCTAssertTrue(calls.contains("unblock_user"))
        XCTAssertNil(social.errorMessage)
        online = false
        let offline = await social.unblock(users[0])
        XCTAssertFalse(offline)
        XCTAssertNotNil(social.errorMessage)
    }

    @MainActor func testDeletingALogWithdrawsItsShareFirstAndKeepsItWhenThatFails() async throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, FocusSchedule.self, ShareJob.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let userID = UUID()
        var online = false
        var cloud = Set<String>()
        var deletes = 0
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            guard online, let url = request.url else { throw URLError(.notConnectedToInternet) }
            let ok = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            guard url.path == "/rest/v1/shared_cards" else { return (Data("[]".utf8), ok) }
            if request.httpMethod == "POST" {
                cloud.insert(try JSONDecoder.fixtureDecoder.decode(SharedCard.self, from: XCTUnwrap(request.httpBody)).id.uuidString)
                return (Data("[]".utf8), ok)
            }
            let ids = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "id" }?.value)
            let matching = cloud.filter { ids.contains($0) }
            if request.httpMethod == "DELETE" { deletes += 1; cloud.subtract(matching) }
            return (try JSONSerialization.data(withJSONObject: matching.map { ["id": $0] }), ok)
        }
        social.authenticateForTesting(userID: userID)
        let session = FocusSession(targetMinutes: 25)
        session.activeSeconds = 1500; session.endedAt = .now
        context.insert(session); try context.save()
        let sessionID = session.id
        let identity = ShareIdentity(sessionID: sessionID, account: userID)
        online = true
        social.enqueue(session, identity: identity, context: context)
        await social.flush(context)
        XCTAssertEqual(cloud, [identity.cardID.uuidString])
        XCTAssertEqual(session.shareOwnerIDs, [userID])

        // Signing out clears the in-memory share status, but not the saved ownership.
        await social.signOut(context: context)
        let signedOut = await social.withdrawShare(of: session, context: context)
        XCTAssertFalse(signedOut)
        social.authenticateForTesting(userID: UUID())
        let otherAccount = await social.withdrawShare(of: session, context: context)
        XCTAssertFalse(otherAccount)
        XCTAssertEqual(deletes, 0)
        XCTAssertEqual(cloud, [identity.cardID.uuidString])
        social.authenticateForTesting(userID: userID)

        online = false
        let refused = await social.withdrawShare(of: session, context: context)
        XCTAssertFalse(refused)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FocusSession>()), 1)

        online = true
        let withdrawn = await social.withdrawShare(of: session, context: context)
        XCTAssertTrue(withdrawn)
        XCTAssertEqual(session.shareOwnerIDs, [])
        XCTAssertTrue(cloud.isEmpty)
        try FocusSession.delete(session, in: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FocusSession>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ShareJob>()), 0)

        // A log known to be unshared is deleted without asking the network again.
        let local = FocusSession(targetMinutes: 25)
        local.endedAt = .now
        context.insert(local); try context.save()
        await social.checkShareStatus(ShareIdentity(sessionID: local.id, account: userID))
        let before = deletes
        online = false
        let offline = await social.withdrawShare(of: local, context: context)
        XCTAssertTrue(offline)
        XCTAssertEqual(deletes, before)
    }

    @MainActor func testCanRemoveLegacyShareWithoutLocalLog() async throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, ShareJob.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let owner = UUID()
        let card = SharedCard(id: UUID(), user_id: owner, duration_seconds: 1500, subject: "math", completed_at: .now)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var remoteCards = [card]
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            let url = try XCTUnwrap(request.url)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            guard url.path == "/rest/v1/shared_cards" else { return (Data("[]".utf8), response) }
            let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            XCTAssertEqual(items.first { $0.name == "user_id" }?.value, "eq.\(owner)")
            if request.httpMethod == "DELETE" {
                XCTAssertEqual(items.first { $0.name == "id" }?.value, "eq.\(card.id)")
                remoteCards.removeAll()
            }
            return (try encoder.encode(remoteCards), response)
        }
        social.authenticateForTesting(userID: owner)
        let shares = try await social.ownSharedCards(account: owner, offset: 0, limit: 31)
        XCTAssertEqual(shares.map(\.id), [card.id])
        let removed = await social.removeSharedCard(try XCTUnwrap(shares.first), context: context)
        XCTAssertTrue(removed)
        XCTAssertTrue(remoteCards.isEmpty)
    }

    @MainActor func testLegacyLogDeletionRequiresConfirmationAcrossAccounts() async throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, ShareJob.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let log = FocusSession(targetMinutes: 25)
        log.endedAt = .now
        log.shareHistoryTracked = nil
        context.insert(log)
        try context.save()
        let owner = UUID()
        let otherAccount = UUID()
        let cardID = ShareIdentity(sessionID: log.id, account: owner).cardID
        var hasCard = true
        var canVerify = false
        var lookups = 0
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            let url = try XCTUnwrap(request.url)
            let ok = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            if url.path == "/rest/v1/rpc/has_shared_log" {
                lookups += 1
                XCTAssertEqual(request.httpMethod, "POST")
                let payload = try JSONDecoder().decode([String: UUID].self, from: XCTUnwrap(request.httpBody))
                XCTAssertEqual(payload, ["target_log": log.id])
                guard canVerify else { throw URLError(.notConnectedToInternet) }
                return (try JSONEncoder().encode(hasCard), ok)
            }
            let queryingOwner = url.path == "/rest/v1/shared_cards" && url.absoluteString.contains(owner.uuidString)
            if queryingOwner && request.httpMethod == "DELETE" { hasCard = false }
            if queryingOwner && hasCard { return (try JSONEncoder().encode([["id": cardID]]), ok) }
            return (Data("[]".utf8), ok)
        }

        let signedOut = await social.withdrawShare(of: log, context: context)
        XCTAssertFalse(signedOut)
        XCTAssertTrue(hasCard)
        XCTAssertEqual(lookups, 0)

        social.authenticateForTesting(userID: otherAccount)
        let verificationFailed = await social.withdrawShare(of: log, context: context)
        XCTAssertFalse(verificationFailed)
        canVerify = true
        let wrongAccount = await social.withdrawShare(of: log, context: context)
        XCTAssertFalse(wrongAccount)
        XCTAssertTrue(hasCard)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FocusSession>()), 1)

        social.authenticateForTesting(userID: owner)
        let ownerRemovedShare = await social.withdrawShare(of: log, context: context)
        XCTAssertTrue(ownerRemovedShare)
        XCTAssertFalse(hasCard)
        XCTAssertEqual(lookups, 3)
        try FocusSession.delete(log, in: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FocusSession>()), 0)
    }

    @MainActor func testDeletingTheDaysFirstLogHandsTheDayMemoToTheNextAndRemovesItsFiles() throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let morning = FocusSession(targetMinutes: 25), evening = FocusSession(targetMinutes: 25), tomorrow = FocusSession(targetMinutes: 25)
        let start = Calendar.current.startOfDay(for: .now)
        morning.startedAt = start.addingTimeInterval(3600); evening.startedAt = start.addingTimeInterval(7200)
        tomorrow.startedAt = start.addingTimeInterval(90_000)
        for session in [morning, evening, tomorrow] { session.endedAt = session.startedAt.addingTimeInterval(60); context.insert(session) }
        morning.observations = [DeskObservation(offset: 0, result: .init(activity: .study, subject: .math))]
        morning.dayCaption = "今日の2本"; morning.dayClipLiked = true; morning.dayMusicFile = "music-\(UUID().uuidString).m4a"
        morning.videoFile = "\(UUID().uuidString).mp4"; morning.thumbnailFile = "\(UUID().uuidString).jpg"
        let own = [morning.videoFile, morning.thumbnailFile].compactMap { ClipFiles.url($0) }
        let dayMusic = try XCTUnwrap(ClipFiles.url(morning.dayMusicFile))
        for url in own + [dayMusic] { try Data([1]).write(to: url) }
        defer { for url in own + [dayMusic] { try? FileManager.default.removeItem(at: url) } }
        try context.save()

        try FocusSession.delete(morning, in: context)
        XCTAssertEqual(Set(try context.fetch(FetchDescriptor<FocusSession>()).map(\.id)), [evening.id, tomorrow.id])
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<DeskObservation>()), 0)
        XCTAssertEqual(evening.dayCaption, "今日の2本")
        XCTAssertEqual(evening.dayClipLiked, true)
        XCTAssertNil(tomorrow.dayCaption)
        XCTAssertTrue(own.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
        XCTAssertTrue(FileManager.default.fileExists(atPath: dayMusic.path))

        try FocusSession.delete(evening, in: context)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dayMusic.path))
        XCTAssertNil(tomorrow.dayCaption)
    }

    @MainActor func testDeletingFirstLogAfterTimeZoneChangePreservesNextLogsDaySettings() throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let first = FocusSession(targetMinutes: 25), next = FocusSession(targetMinutes: 25)
        first.startedAt = try XCTUnwrap(calendar.date(from: .init(year: 2026, month: 11, day: 28, hour: 23, minute: 30)))
        next.startedAt = first.startedAt.addingTimeInterval(3600)
        XCTAssertFalse(calendar.isDate(first.startedAt, inSameDayAs: next.startedAt))
        for log in [first, next] {
            log.endedAt = log.startedAt.addingTimeInterval(60)
            context.insert(log)
        }
        first.dayClipLiked = true
        first.dayMusicFile = "music-\(UUID().uuidString).m4a"
        let oldMusic = try XCTUnwrap(ClipFiles.url(first.dayMusicFile))
        try Data([1]).write(to: oldMusic)
        defer { try? FileManager.default.removeItem(at: oldMusic) }
        next.dayCaption = "翌日のメモ"
        next.dayClipLiked = false
        next.dayMusicFile = "music-\(UUID().uuidString).m4a"
        let nextMusic = try XCTUnwrap(ClipFiles.url(next.dayMusicFile))
        try Data([2]).write(to: nextMusic)
        defer { try? FileManager.default.removeItem(at: nextMusic) }
        try context.save()

        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        XCTAssertTrue(calendar.isDate(first.startedAt, inSameDayAs: next.startedAt))
        try FocusSession.delete(first, in: context, calendar: calendar)
        XCTAssertEqual(next.dayCaption, "翌日のメモ")
        XCTAssertEqual(next.dayClipLiked, false)
        XCTAssertEqual(next.dayMusicFile, nextMusic.lastPathComponent)
        XCTAssertTrue(FileManager.default.fileExists(atPath: nextMusic.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldMusic.path))
    }

    @MainActor func testLogSummaryGroupsDaysOnceAndCountsOnlyFinishedLogs() throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-18T03:00:00Z"))
        let today = calendar.startOfDay(for: now)
        func add(_ offsetDays: Int, _ seconds: Double, ended: Bool = true, video: String? = nil) -> FocusSession {
            let session = FocusSession(targetMinutes: 25)
            session.startedAt = today.addingTimeInterval(Double(offsetDays) * 86_400 + 3600)
            session.activeSeconds = seconds; session.endedAt = ended ? session.startedAt : nil
            session.videoFile = video; session.thumbnailFile = video.map { $0.replacingOccurrences(of: ".mp4", with: ".jpg") }
            container.mainContext.insert(session)
            return session
        }
        let video = "\(UUID().uuidString).mp4"
        let files = [video, video.replacingOccurrences(of: ".mp4", with: ".jpg")].compactMap { ClipFiles.url($0) }
        for url in files { try Data([1]).write(to: url) }
        defer { for url in files { try? FileManager.default.removeItem(at: url) } }
        let sessions = [add(0, 600), add(0, 300, video: video), add(0, 900, ended: false), add(-6, 120), add(-7, 6000),
                        add(-1, 60, video: "\(UUID().uuidString).mp4")]
        sessions[0].plannedSubject = Subject.math.rawValue
        sessions[1].plannedSubject = Subject.english.rawValue
        sessions[4].plannedSubject = Subject.english.rawValue
        let summary = RecordsSummary(sessions: sessions.sorted { $0.startedAt > $1.startedAt }, now: now, calendar: calendar)
        XCTAssertEqual(summary.finished.count, 5)
        XCTAssertEqual(summary.week.map(\.minutes), [2, 0, 0, 0, 0, 1, 15])
        XCTAssertEqual(summary.week.last?.date, today)
        XCTAssertEqual(summary.clipDays.map(\.date), [today])
        XCTAssertEqual(summary.clipDays.first?.seconds, 900)
        XCTAssertEqual(summary.clipDays.first?.cover, files[1])
        XCTAssertEqual(summary.longestDay, today)
        XCTAssertEqual(summary.previousSeconds, 6000)
        XCTAssertEqual(summary.weekVideos, [files[0]])
        XCTAssertEqual(summary.topSubject, .math)
    }

    @MainActor func testRejectedRefreshTokenEndsTheSessionButAnOutageDoesNot() async {
        var status = 503
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)
        let social = SocialService(config: config) { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.path, "/auth/v1/token")
            return (Data("{}".utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        let account = UUID()
        social.authenticateForTesting(userID: account, expiration: .now)
        await social.createInvite()
        XCTAssertEqual(social.userID, account)
        XCTAssertEqual(social.errorMessage, SocialError.failed(503).localizedDescription)
        status = 400
        await social.createInvite()
        XCTAssertNil(social.userID)
        XCTAssertEqual(social.errorMessage, SocialError.expired.localizedDescription)
    }

    func testTokenChoiceConstraintResolvesAndConsumesDeterministicTail() {
        var constraint = TokenChoiceConstraint(choices: [[1, 2, 10, 11, 12], [1, 3, 20, 21, 22]], endToken: 99)
        XCTAssertFalse(constraint.isResolved)
        XCTAssertNil(constraint.resolvedTokens)
        let prefix = constraint.consumeDeterministicTokens()
        XCTAssertEqual(prefix, [1])
        XCTAssertEqual(constraint.allowedTokens, [2, 3])
        constraint.accept(2)
        XCTAssertTrue(constraint.isResolved)
        XCTAssertEqual(constraint.resolvedTokens, [1, 2, 10, 11, 12])
        XCTAssertEqual(constraint.consumeDeterministicTokens(), [10, 11, 12])
        XCTAssertEqual(constraint.allowedTokens, [99])
    }

    func testDeskFrameGateSkipsStaticClearFramesUpToMaxAndResetsOnMotionOrUnclear() {
        var gate = DeskFrameGate()
        let clear = DeskResult(activity: .study, subject: .math, cue: .engaged)
        XCTAssertNil(gate.cachedResult(usable: true, motion: 0.001))
        gate.record(clear)
        XCTAssertEqual(gate.cachedResult(usable: true, motion: 0.002), clear)
        XCTAssertEqual(gate.cachedResult(usable: true, motion: 0.002), clear)
        // Forces periodic refresh after maxConsecutiveSkips.
        XCTAssertNil(gate.cachedResult(usable: true, motion: 0.002))
        // Unusable or high-motion frames bypass cache.
        gate.record(clear)
        XCTAssertNil(gate.cachedResult(usable: false, motion: 0.001))
        XCTAssertNil(gate.cachedResult(usable: true, motion: 0.02))
        // Unclear results do not populate cache.
        gate.record(DeskResult(activity: .unknown, subject: .unknown, cue: .unclear))
        XCTAssertNil(gate.cachedResult(usable: true, motion: 0.001))
    }

    func testAsyncSingleFlightSharesConcurrentLoadAndRetriesAfterFailure() async throws {
        actor Counter {
            var count = 0
            func next() -> Int { count += 1; return count }
        }
        enum StubError: Error { case boom }

        let flight = AsyncSingleFlight<Int>()
        let counter = Counter()
        async let first = flight.load {
            try await Task.sleep(for: .milliseconds(40))
            return await counter.next()
        }
        async let second = flight.load {
            await counter.next()
        }
        let values = try await [first, second]
        let loadCount = await counter.count
        XCTAssertEqual(values, [1, 1])
        XCTAssertEqual(loadCount, 1)

        let failing = AsyncSingleFlight<Int>()
        let failCounter = Counter()
        do {
            _ = try await failing.load {
                _ = await failCounter.next()
                throw StubError.boom
            }
            XCTFail("Expected load to fail")
        } catch StubError.boom {}
        let recovered = try await failing.load { await failCounter.next() }
        XCTAssertEqual(recovered, 2)
    }

    func testScheduleWeekdaysSummaryFormatsWeekdaysWeekendsEveryDayAndCustomSets() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        XCTAssertEqual(ScheduleWeekdays.summary([2, 3, 4, 5, 6], calendar: calendar), String(localized: "Weekdays"))
        XCTAssertEqual(ScheduleWeekdays.summary([6, 4, 2, 5, 3, 2], calendar: calendar), String(localized: "Weekdays"))
        XCTAssertEqual(ScheduleWeekdays.accessibilitySummary([2, 3, 4, 5, 6], calendar: calendar), String(localized: "Weekdays"))
        XCTAssertEqual(ScheduleWeekdays.summary([1, 7], calendar: calendar), String(localized: "Weekends"))
        XCTAssertEqual(ScheduleWeekdays.accessibilitySummary([7, 1], calendar: calendar), String(localized: "Weekends"))
        XCTAssertEqual(ScheduleWeekdays.summary([1, 2, 3, 4, 5, 6, 7], calendar: calendar), String(localized: "Every day"))
        XCTAssertEqual(ScheduleWeekdays.accessibilitySummary([1, 2, 3, 4, 5, 6, 7], calendar: calendar), String(localized: "Every day"))
        XCTAssertEqual(
            ScheduleWeekdays.summary([4, 2], calendar: calendar),
            "\(ScheduleWeekdays.shortSymbol(2, calendar: calendar)) \(ScheduleWeekdays.shortSymbol(4, calendar: calendar))"
        )
        XCTAssertEqual(
            ScheduleWeekdays.accessibilitySummary([4, 2], calendar: calendar),
            "\(ScheduleWeekdays.fullSymbol(2, calendar: calendar)), \(ScheduleWeekdays.fullSymbol(4, calendar: calendar))"
        )
        XCTAssertEqual(ScheduleWeekdays.summary([], calendar: calendar), "")
        XCTAssertEqual(ScheduleWeekdays.accessibilitySummary([], calendar: calendar), "")
    }

    @MainActor func testSubjectMenuStartsWithCoreChoicesAndUnlocksDiscoveredSubjects() throws {
        XCTAssertEqual(Subject.menuChoices(discovered: [], including: .unknown), [.unknown, .study, .other])
        XCTAssertEqual(Subject.menuChoices(discovered: [.math], including: .unknown), [.unknown, .study, .math, .other])
        XCTAssertEqual(
            Subject.menuChoices(discovered: [.english, .math, .other, .study, .unknown], including: .study),
            [.unknown, .study, .math, .english, .other]
        )
        XCTAssertEqual(Subject.menuChoices(discovered: [], including: .science), [.unknown, .study, .science, .other])

        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        XCTAssertEqual(Subject.discovered(in: context), [])

        let observation = DeskObservation(offset: 0, result: .init(activity: .study, subject: .math, cue: .engaged))
        context.insert(observation)
        try context.save()
        XCTAssertEqual(Subject.discovered(in: context), [.math])

        let finishedEnglish = FocusSession(targetMinutes: 25, subject: .english)
        finishedEnglish.endedAt = .now
        finishedEnglish.state = "finished"
        context.insert(finishedEnglish)

        let unfinishedScience = FocusSession(targetMinutes: 25, subject: .science)
        context.insert(unfinishedScience)
        try context.save()

        XCTAssertEqual(Subject.discovered(in: context), [.math, .english])
    }

    func testStudySubjectSharesSafelyWithoutBackendConstraintViolation() {
        XCTAssertEqual(Subject.study.sharedRawValue, Subject.unknown.rawValue)
        for subject in Subject.aiCases {
            XCTAssertEqual(subject.sharedRawValue, subject.rawValue)
        }
    }
}

private final class AuthSessionStoreStub: AuthSessionStore {
    var data: Data?
    var unavailable = false
    private(set) var readCount = 0
    private(set) var deleteCount = 0

    init(userID: UUID) {
        data = Data(#"{"access_token":"test-token","refresh_token":"test-refresh","expires_at":4102444800,"user":{"id":"\#(userID)"}}"#.utf8)
    }

    func read() throws -> Data? {
        readCount += 1
        if unavailable { throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecInteractionNotAllowed)) }
        return data
    }

    func write(_ data: Data) throws { self.data = data }

    func delete() -> Bool {
        deleteCount += 1
        guard !unavailable else { return false }
        data = nil
        return true
    }
}

private extension JSONDecoder {
    static var fixtureDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
