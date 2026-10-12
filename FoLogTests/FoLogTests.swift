import XCTest
import SwiftData
import CoreImage
@testable import FoLog

final class FoLogTests: XCTestCase {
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
    @MainActor func testHuggingFaceInstall() async throws {
        guard ProcessInfo.processInfo.environment["FOLOG_MODEL_INTEGRATION"] == "1" else {
            throw XCTSkip("Opt-in model download and GPU inference integration test")
        }
        let installer = AIModelInstaller(choice: .small)
        installer.install()
        while installer.downloading { try await Task.sleep(for: .milliseconds(200)) }
        XCTAssertNil(installer.errorMessage)
        XCTAssertTrue(installer.installed)
    }
    @MainActor func testMLXSyntheticInferenceOnDevice() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("MLX GPU inference requires a physical Apple device")
        #else
        guard ProcessInfo.processInfo.environment["FOLOG_MODEL_INTEGRATION"] == "1" else { throw XCTSkip("Opt-in GPU test") }
        let service = LFMService(choice: .small)
        try await service.prepare()
        let result = try await service.classify(Data(repeating: 128, count: CameraService.dimension * CameraService.dimension * 3))
        XCTAssertTrue(Activity.allCases.contains(result.activity))
        XCTAssertTrue(Subject.allCases.contains(result.subject))
        #endif
    }
    func testRAMModelSelectionIncludesMarketedMemoryTolerance() {
        let gb: UInt64 = 1_073_741_824
        XCTAssertEqual(AIModelChoice.select(ramBytes: 2 * gb), .small)
        XCTAssertEqual(AIModelChoice.select(ramBytes: 4 * gb), .small)
        XCTAssertEqual(AIModelChoice.select(ramBytes: 6 * gb - 100_000_000), .medium)
        XCTAssertEqual(AIModelChoice.select(ramBytes: 8 * gb - 100_000_000), .large)
        XCTAssertEqual(AIModelChoice.select(ramBytes: 12 * gb), .large)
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
    }
    @MainActor func testPresenceTracksPauseBreakAndFinish() async throws {
        let focus = FocusCoordinator()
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
}
