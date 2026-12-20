import XCTest
import UserNotifications
@testable import FoLog

@MainActor final class FocusSupportTests: XCTestCase {
    func testEarlierNotificationSettingCarriesOverOnce() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "FocusSupportTests.\(UUID().uuidString)"))
        FocusSupportLevel.migrate(defaults: defaults)
        XCTAssertNil(defaults.string(forKey: FocusSupportLevel.key))
        defaults.set("gentle", forKey: "focusReminderMode")
        FocusSupportLevel.migrate(defaults: defaults)
        XCTAssertEqual(defaults.string(forKey: FocusSupportLevel.key), "gentle")
        defaults.set("frequent", forKey: "focusReminderMode")
        FocusSupportLevel.migrate(defaults: defaults)
        XCTAssertEqual(defaults.string(forKey: FocusSupportLevel.key), "gentle")
        XCTAssertEqual(FocusSupportLevel.allCases.map(\.reminderMode), [.off, .gentle, .frequent])

        defaults.set("legacy-unknown", forKey: FocusSupportLevel.key)
        FocusSupportLevel.migrate(defaults: defaults)
        XCTAssertEqual(defaults.string(forKey: FocusSupportLevel.key), "firm")
    }

    func testScreenVerdictFeedsTheFocusStates() throws {
        XCTAssertEqual(try ScreenVerdict.parse(#"{"screen":"leisure"}"#), .leisure)
        XCTAssertThrowsError(try ScreenVerdict.parse(#"{"screen":"gaming"}"#))
        XCTAssertEqual(ScreenVerdict.allCases.map(\.focusState), [.focused, .distracted, .unknown, .unknown])
        let observation = DeskObservation(offset: 10, screen: .study)
        XCTAssertEqual(observation.source, "screen")
        XCTAssertEqual(observation.focusReason, .screenStudy)
        XCTAssertEqual(observation.activity, Activity.study.rawValue)
    }

    func testDriftNeedsContinuedLeisureAndEndsWithStudy() {
        var drift = DriftTracker()
        XCTAssertEqual(drift.record(.leisure, at: 100), 0)
        XCTAssertEqual(drift.record(.other, at: 110), 0)
        XCTAssertEqual(drift.record(.leisure, at: 130), 30)
        XCTAssertEqual(drift.record(.study, at: 140), 0)
        XCTAssertEqual(drift.record(.leisure, at: 150), 0)
        // A long gap starts a new episode instead of counting the time between.
        XCTAssertEqual(drift.record(.leisure, at: 150 + DriftTracker.gap + 1), 0)
    }

    func testEachLevelActsAtItsOwnPace() {
        func action(_ level: FocusSupportLevel, _ drift: Double, _ nudges: Int = 0) -> SupportAction {
            FocusSupportPolicy.action(level: level, drift: drift, nudges: nudges)
        }
        XCTAssertEqual(action(.off, 600), .none)
        XCTAssertEqual(action(.gentle, 29), .none)
        XCTAssertEqual(action(.gentle, 30), .nudge)
        XCTAssertEqual(action(.gentle, 100, 1), .none)
        XCTAssertEqual(action(.gentle, 180, 1), .nudge)
        XCTAssertEqual(action(.gentle, 3600, 2), .none)
        XCTAssertEqual(action(.firm, 20), .nudge)
        XCTAssertEqual(action(.firm, 60, 1), .nudge)
        XCTAssertEqual(action(.firm, 240, 3), .nudge)
        XCTAssertEqual(action(.firm, 9999, 10), .none)
        XCTAssertEqual(action(.firm, 0), .none)
    }

    func testUsingAnotherAppKeepsTheClockAndScoresTheScreen() async {
        let rig = await Rig(level: .firm, verdicts: [.study, .study, .study])
        defer { rig.focus.finish() }
        XCTAssertTrue(rig.focus.screenWatching)
        rig.focus.backgrounded()
        XCTAssertFalse(rig.focus.isPaused)
        XCTAssertNil(rig.focus.awaySince)
        for _ in 0..<3 { rig.uptime += 10; await rig.focus.sampleScreen() }
        rig.uptime += 5
        rig.focus.foregrounded()
        XCTAssertEqual(rig.focus.elapsed, 35)
        let session = rig.focus.active
        XCTAssertEqual(session?.observations.map(\.source), ["screen", "screen", "screen"])
        XCTAssertEqual(session?.focusSummary.focused, 20)
        XCTAssertEqual(session?.estimatedSeconds, 20)
        XCTAssertTrue(rig.client.requests.isEmpty)
    }

    func testFirmRechecksACachedLeisureFrameBeforeNotifying() async throws {
        let rig = await Rig(level: .firm, verdicts: [.leisure, .leisure, .study, .leisure])
        defer { rig.focus.finish() }
        let side = CameraService.dimension
        let pixels: [UInt8] = (0..<(side * side * 3)).map { ($0 / 3).isMultiple(of: 2) ? 50 : 210 }
        let leisure = Data(pixels)
        // This corner pixel falls outside the motion signature's sample region.
        var study = leisure
        study[0] = 200
        let signature = MotionSignature(rgb: leisure)
        XCTAssertTrue(signature.usable)
        XCTAssertEqual(try XCTUnwrap(MotionSignature(rgb: study).difference(from: signature)), 0)

        rig.screen.pixels = leisure
        rig.focus.backgrounded()
        rig.uptime += 10; await rig.focus.sampleScreen()
        rig.uptime += 40; await rig.focus.sampleScreen()
        await rig.reminders.waitForPendingWork()
        XCTAssertEqual(rig.focus.active?.observations.map(\.focusReason), [.screenLeisure, .screenLeisure])
        XCTAssertEqual(rig.client.requests.map(\.content.body), [FocusNudge.drift.body])

        rig.screen.pixels = study
        rig.uptime += 5; await rig.focus.sampleScreen()
        XCTAssertEqual(rig.focus.active?.observations.last?.focusReason, .screenStudy)

        // Returning to leisure starts a fresh drift episode instead of continuing the earlier one.
        rig.screen.pixels = leisure
        rig.uptime += 10; await rig.focus.sampleScreen()
        await rig.reminders.waitForPendingWork()
        XCTAssertEqual(rig.client.requests.count, 1)
    }

    func testThermalPauseLeavesTheGapOutOfTheFocusScore() async {
        let rig = await Rig(level: .firm, verdicts: [.study, .study, .study, .study])
        defer { rig.focus.finish() }
        rig.focus.backgrounded()
        rig.uptime += 50; await rig.focus.sampleScreen()
        rig.uptime += 10; await rig.focus.sampleScreen()
        XCTAssertEqual(rig.focus.active?.focusSummary.focused, 10)

        rig.thermalState = .serious
        rig.focus.tick()
        rig.uptime += 60
        await rig.focus.sampleScreen()
        XCTAssertEqual(rig.focus.active?.observations.count, 2)

        rig.thermalState = .nominal
        await rig.focus.sampleScreen()
        XCTAssertEqual(rig.focus.active?.observations.last?.offset, 120)
        XCTAssertEqual(rig.focus.active?.observations.last?.coveredUntil, 120)
        XCTAssertEqual(rig.focus.active?.focusSummary.focused, 10)
        rig.uptime += 10; await rig.focus.sampleScreen()
        XCTAssertEqual(rig.focus.active?.focusSummary.focused, 20)
    }

    func testLongUnknownGapStartsTheNotificationSequenceAgain() async {
        let rig = await Rig(level: .firm, verdicts: [.leisure, .leisure, .unclear, .leisure, .leisure])
        defer { rig.focus.finish() }
        rig.focus.backgrounded()
        for gap in [10.0, 20, 91, 5, 20] {
            rig.uptime += gap
            await rig.focus.sampleScreen()
        }
        await rig.reminders.waitForPendingWork()
        XCTAssertEqual(rig.client.requests.map(\.content.body), [FocusNudge.drift.body, FocusNudge.drift.body])
    }

    func testGentleOnlyNotifiesAtItsSchedule() async {
        let rig = await Rig(level: .gentle, verdicts: Array(repeating: .leisure, count: 4))
        defer { rig.focus.finish() }
        rig.focus.backgrounded()
        for _ in 0..<4 { rig.uptime += 20; await rig.focus.sampleScreen() }
        await rig.reminders.waitForPendingWork()
        XCTAssertEqual(rig.client.requests.map(\.content.body), [FocusNudge.drift.body])
        // Coming back clears what was sent.
        rig.focus.foregrounded()
        XCTAssertTrue(rig.client.pending.isEmpty)
    }

    func testDeclinedSharingFallsBackToPausingAndReminders() async {
        let rig = await Rig(level: .firm, verdicts: [], shares: false)
        defer { rig.focus.finish() }
        XCTAssertFalse(rig.focus.screenWatching)
        XCTAssertNotNil(rig.focus.supportNotice)
        rig.focus.backgrounded()
        await rig.reminders.waitForPendingWork()
        XCTAssertTrue(rig.focus.isPaused)
        XCTAssertNotNil(rig.focus.awaySince)
        XCTAssertEqual(rig.client.requests.count, 6)
    }

    func testMissingAISkipsScreenWatchAndFallsBackToReminders() async {
        let rig = await Rig(level: .firm, verdicts: [], modelIsReady: false)
        defer { rig.focus.finish() }
        XCTAssertEqual(rig.screen.starts, 0)
        XCTAssertFalse(rig.focus.screenWatching)
        XCTAssertNil(rig.focus.supportNotice)
        rig.focus.backgrounded()
        await rig.reminders.waitForPendingWork()
        XCTAssertTrue(rig.focus.isPaused)
        XCTAssertNotNil(rig.focus.awaySince)
        XCTAssertEqual(rig.client.requests.count, 6)
    }

    func testLockingOrEndedSharingCountsAsLeaving() async {
        let rig = await Rig(level: .firm, verdicts: [])
        defer { rig.focus.finish() }
        rig.focus.backgrounded()
        XCTAssertFalse(rig.focus.isPaused)
        rig.focus.deviceLocked()
        XCTAssertTrue(rig.focus.isPaused)
        XCTAssertNotNil(rig.focus.awaySince)
        XCTAssertFalse(rig.screen.running)
        rig.focus.foregrounded()
        await rig.focus.resume()
        XCTAssertFalse(rig.focus.isPaused)

        rig.focus.backgrounded()
        rig.screen.end()
        XCTAssertFalse(rig.focus.screenWatching)
        XCTAssertTrue(rig.focus.isPaused)
        XCTAssertNotNil(rig.focus.awaySince)
    }

    func testPauseAndBreakStopSharingAndResumeAsksAgain() async {
        let rig = await Rig(level: .firm, verdicts: [])
        defer { rig.focus.finish() }
        XCTAssertTrue(rig.screen.running)
        XCTAssertFalse(rig.screen.deliversFrames)
        rig.focus.backgrounded()
        XCTAssertTrue(rig.screen.deliversFrames)
        rig.focus.foregrounded()
        XCTAssertFalse(rig.screen.deliversFrames)

        rig.focus.pause()
        XCTAssertFalse(rig.screen.running)
        XCTAssertFalse(rig.focus.screenWatching)
        await rig.focus.resume()
        XCTAssertEqual(rig.screen.starts, 2)
        XCTAssertTrue(rig.focus.screenWatching)

        rig.focus.takeBreak()
        XCTAssertFalse(rig.screen.running)
        XCTAssertFalse(rig.focus.screenWatching)
        await rig.focus.resume()
        XCTAssertEqual(rig.screen.starts, 3)
        rig.focus.stopScreenSharing()
        rig.focus.pause()
        await rig.focus.resume()
        XCTAssertEqual(rig.screen.starts, 3)
        XCTAssertFalse(rig.focus.screenWatching)
    }

    func testOffNeverAsksToShareTheScreen() async {
        let rig = await Rig(level: .off, verdicts: [])
        defer { rig.focus.finish() }
        XCTAssertEqual(rig.screen.starts, 0)
        XCTAssertFalse(rig.focus.screenWatching)
    }

    func testScreenFrameGateCachesStaticStudyFramesAndSkipsLeisure() {
        let side = CameraService.dimension
        let base = screenImage(dimension: side, fill: 60, accentRect: (0..<side/2, 0..<side), accentColor: (180, 180, 180))
        // Tiny sub-threshold noise across the screen stays within ScreenSignature tolerance.
        var nearSame = base
        nearSame[0] = 61
        // Change only at the bottom-right corner outside MotionSignature's desk grid.
        let edgeChanged = screenImage(dimension: side, fill: 60, accentRect: (0..<side/2, 0..<side), accentColor: (180, 180, 180),
                                      extraRect: ((side - 32)..<side, (side - 32)..<side), extraColor: (250, 250, 250))

        let sigA = ScreenSignature(rgb: base, dimension: side)
        let sigNear = ScreenSignature(rgb: nearSame, dimension: side)
        let sigEdge = ScreenSignature(rgb: edgeChanged, dimension: side)
        XCTAssertTrue(sigA.usable)
        XCTAssertTrue(sigNear.usable)
        XCTAssertTrue(sigEdge.usable)

        var gate = ScreenFrameGate()
        XCTAssertNil(gate.cachedVerdict(signature: sigA))
        gate.record(.study, signature: sigA)
        for _ in 0..<ScreenFrameGate.maxConsecutiveSkips {
            XCTAssertEqual(gate.cachedVerdict(signature: sigNear), .study)
        }
        XCTAssertNil(gate.cachedVerdict(signature: sigNear))
        gate.record(.study, signature: sigA)
        XCTAssertNil(gate.cachedVerdict(signature: sigEdge))
        // `leisure` / `other` / `unclear` are never cached.
        gate.record(.leisure, signature: sigA)
        XCTAssertNil(gate.cachedVerdict(signature: sigNear))
        gate.record(.other, signature: sigA)
        XCTAssertNil(gate.cachedVerdict(signature: sigNear))
        // Unusable frames (e.g., blank or test fixtures) always bypass the gate.
        XCTAssertNil(gate.cachedVerdict(signature: ScreenSignature(rgb: Data(count: 12), dimension: side)))
    }

    func testScreenCheckDetectsEdgeChangeFromCachedStudyToLeisure() async {
        let side = CameraService.dimension
        let studyFrame = screenImage(dimension: side, fill: 40, accentRect: (0..<side/2, 0..<side), accentColor: (160, 160, 160))
        // Differs only in the right-bottom strip outside MotionSignature's sampling window.
        let leisureEdgeFrame = screenImage(dimension: side, fill: 40, accentRect: (0..<side/2, 0..<side), accentColor: (160, 160, 160),
                                           extraRect: ((side * 4 / 5)..<side, (side * 9 / 10)..<side), extraColor: (245, 245, 245))

        let rig = await Rig(level: .firm, verdicts: [.study, .leisure])
        defer { rig.focus.finish() }
        rig.focus.backgrounded()

        rig.screen.pixels = studyFrame
        rig.uptime += 10; await rig.focus.sampleScreen()
        // Same study frame uses cache without consuming the next queued verdict.
        rig.uptime += 10; await rig.focus.sampleScreen()
        // Edge-only change invalidates the study cache and runs fresh inference.
        rig.screen.pixels = leisureEdgeFrame
        rig.uptime += 10; await rig.focus.sampleScreen()

        XCTAssertEqual(rig.focus.active?.observations.map(\.focusReason), [.screenStudy, .screenStudy, .screenLeisure])
    }

    func testStaticLeisureFramesAreAlwaysReevaluatedAndNotifyOnTime() async {
        let side = CameraService.dimension
        let staticLeisure = screenImage(dimension: side, fill: 40, accentRect: (0..<side/2, 0..<side), accentColor: (190, 190, 190))
        let rig = await Rig(level: .firm, verdicts: [.leisure, .leisure, .leisure])
        defer { rig.focus.finish() }
        rig.screen.pixels = staticLeisure
        rig.focus.backgrounded()

        rig.uptime += 10; await rig.focus.sampleScreen()
        rig.uptime += 25; await rig.focus.sampleScreen()
        await rig.reminders.waitForPendingWork()
        XCTAssertEqual(rig.client.requests.map(\.content.body), [FocusNudge.drift.body])

        rig.uptime += 35; await rig.focus.sampleScreen()
        await rig.reminders.waitForPendingWork()
        XCTAssertEqual(rig.client.requests.map(\.content.body), [FocusNudge.drift.body, FocusNudge.drift.body])
    }
}

private func screenImage(dimension: Int, fill: UInt8,
                         accentRect: (Range<Int>, Range<Int>), accentColor: (UInt8, UInt8, UInt8),
                         extraRect: (Range<Int>, Range<Int>)? = nil, extraColor: (UInt8, UInt8, UInt8) = (0, 0, 0)) -> Data {
    var bytes = [UInt8](repeating: fill, count: dimension * dimension * 3)
    for y in accentRect.1 {
        for x in accentRect.0 {
            let idx = (y * dimension + x) * 3
            bytes[idx] = accentColor.0; bytes[idx + 1] = accentColor.1; bytes[idx + 2] = accentColor.2
        }
    }
    if let extraRect {
        for y in extraRect.1 {
            for x in extraRect.0 {
                let idx = (y * dimension + x) * 3
                bytes[idx] = extraColor.0; bytes[idx + 1] = extraColor.1; bytes[idx + 2] = extraColor.2
            }
        }
    }
    return Data(bytes)
}

// A session wired to stand-ins for the screen, the model and notifications.
@MainActor private final class Rig {
    var uptime: TimeInterval = 100
    var date = Date(timeIntervalSince1970: 2_000_000)
    var thermalState: ProcessInfo.ThermalState = .nominal
    let screen: ScreenStub
    let client = NotificationSpy()
    let reminders: FocusReminderService
    private(set) var focus: FocusCoordinator!

    init(level: FocusSupportLevel, verdicts: [ScreenVerdict], shares: Bool = true, modelIsReady: Bool = true) async {
        screen = ScreenStub(shares: shares)
        reminders = FocusReminderService(client: client)
        await reminders.prepare(mode: level.reminderMode)
        let queue = VerdictQueue(verdicts)
        focus = FocusCoordinator(reminders: reminders, modelIsReady: { modelIsReady }, uptime: { [unowned self] in self.uptime },
                                 wallClock: { [unowned self] in self.date }, thermalState: { [unowned self] in self.thermalState },
                                 screen: screen,
                                 canJudgeScreen: { true }, screenJudge: { _ in try queue.next() })
        focus.samplesAutomatically = false
        await focus.start(minutes: 25, cameraEnabled: false, reminderMode: level.reminderMode, support: level,
                          liveActivityEnabled: false)
    }
}

private final class VerdictQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var verdicts: [ScreenVerdict]
    init(_ verdicts: [ScreenVerdict]) { self.verdicts = verdicts }
    func next() throws -> ScreenVerdict {
        lock.lock(); defer { lock.unlock() }
        guard !verdicts.isEmpty else { throw CancellationError() }
        return verdicts.removeFirst()
    }
}

@MainActor private final class ScreenStub: ScreenSource {
    let shares: Bool
    var isAvailable = true
    var pixels = Data(count: 12)
    var onStopped: (() -> Void)?
    private(set) var running = false
    private(set) var deliversFrames = false
    private(set) var starts = 0
    init(shares: Bool) { self.shares = shares }
    func start() async -> Bool { starts += 1; running = shares; return shares }
    func stop() { running = false; deliversFrames = false }
    func setFrameDeliveryEnabled(_ enabled: Bool) { deliversFrames = enabled && running }
    func frame() async -> Data? { running && deliversFrames ? pixels : nil }
    func end() { running = false; onStopped?() }
}

@MainActor private final class NotificationSpy: FocusNotificationClient {
    var requests: [UNNotificationRequest] = []
    var pending: Set<String> = []
    func permission() async -> FocusNotificationPermission { .allowed }
    func requestPermission() async throws -> Bool { true }
    func add(_ request: UNNotificationRequest) async throws { requests.append(request); pending.insert(request.identifier) }
    func remove(_ identifiers: [String]) { pending.subtract(identifiers) }
    func identifiers() async -> [String] { Array(pending) }
}
