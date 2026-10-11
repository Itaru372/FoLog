import XCTest
import SwiftData
@testable import FoLog

final class FoLogTests: XCTestCase {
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
