import XCTest
import UserNotifications
@testable import FoLog

@MainActor final class FocusGuardTests: XCTestCase {
    func testSamplingIntervalLengthensInWholeSecondsAndReturnsToTen() {
        let processingTimes: [TimeInterval] = [2, 9, 9.1, 10, 10.1, 10.9, 9.4, 4]
        let intervals = processingTimes.map { FocusCoordinator.samplingInterval(processingTime: $0) }
        XCTAssertEqual(intervals, [10, 10, 11, 11, 12, 12, 11, 10])
    }

    func testSamplingLeavesIdleTimeEvenAfterSlowProcessing() {
        let processingTime = 38.2
        let interval = FocusCoordinator.samplingInterval(processingTime: processingTime)
        XCTAssertEqual(interval, 40)
        XCTAssertGreaterThanOrEqual(interval - processingTime, 1)
    }

    func testTimerOnlySessionNeverInitializesCamera() async {
        var uptime: TimeInterval = 100
        let focus = FocusCoordinator(modelIsReady: { true }, uptime: { uptime })
        await focus.start(minutes: 25, cameraEnabled: false, liveActivityEnabled: false)
        uptime += 10
        focus.foregrounded()
        XCTAssertEqual(focus.elapsed, 10)
        XCTAssertNil(focus.camera)
        XCTAssertNil(focus.active?.clipState)
        focus.pause()
        await focus.resume()
        focus.finish()
        XCTAssertNil(focus.camera)
        XCTAssertNil(focus.completed?.clipState)
    }

    func testTargetDoesNotPauseTheActiveClock() async {
        var uptime: TimeInterval = 100
        let focus = FocusCoordinator(modelIsReady: { true }, uptime: { uptime })
        await focus.start(minutes: 25, cameraEnabled: false, liveActivityEnabled: false)
        defer { focus.finish() }
        uptime += 25 * 60
        focus.foregrounded()
        XCTAssertTrue(focus.targetReached)
        XCTAssertFalse(focus.isPaused)
        XCTAssertEqual(focus.remainingSeconds, 0)
        uptime += 32
        focus.foregrounded()
        XCTAssertEqual(focus.active?.activeSeconds, 1532)
    }

    func testHeatSuspendsCameraButNotTime() async {
        var uptime: TimeInterval = 100
        let focus = FocusCoordinator(modelIsReady: { true }, uptime: { uptime }, thermalState: { .serious })
        await focus.start(minutes: 25, cameraEnabled: true, liveActivityEnabled: false)
        defer { focus.finish() }
        XCTAssertTrue(focus.thermalPaused)
        XCTAssertFalse(focus.cameraReady)
        XCTAssertFalse(focus.isPaused)
        uptime += 11
        focus.foregrounded()
        XCTAssertEqual(focus.active?.activeSeconds, 11)
    }

    func testBreakEndsOnTheWallClockWhileUptimeStandsStill() async {
        var date = Date(timeIntervalSince1970: 1_000_000)
        let focus = FocusCoordinator(modelIsReady: { true }, uptime: { 100 }, wallClock: { date })
        await focus.start(minutes: 25, rest: 5, cameraEnabled: false, liveActivityEnabled: false)
        defer { focus.finish() }
        focus.takeBreak()
        date += 299
        focus.foregrounded()
        XCTAssertTrue(focus.isResting)
        XCTAssertEqual(focus.restRemaining, 1)
        date += 1
        focus.foregrounded()
        XCTAssertFalse(focus.isResting)
        XCTAssertTrue(focus.isPaused)
    }

    func testNotificationTapBeforeTheViewsAttachIsKeptAndDeliveredOnce() {
        let center = UNUserNotificationCenter.current()
        let previous = center.delegate
        defer { center.delegate = previous }
        let service = ScheduleService()
        let schedule = UUID(), session = UUID()
        service.open(schedule: schedule); service.open(focus: session)
        var opened: [UUID] = []
        service.onOpen = { opened.append($0) }
        XCTAssertEqual(opened, [schedule])
        service.onOpenFocus = { opened.append($0) }
        XCTAssertEqual(opened, [schedule, session])
        service.onOpen = { opened.append($0) }
        XCTAssertEqual(opened, [schedule, session])
        service.open(schedule: schedule)
        XCTAssertEqual(opened, [schedule, session, schedule])
    }

    func testScheduleUpdateOnThenOffWhileAuthorizationSuspendsLeavesNoPendingNotifications() async throws {
        let spy = ScheduleNotificationClientSpy()
        let keepContent = UNMutableNotificationContent()
        spy.pending["folog.return.keep"] = UNNotificationRequest(identifier: "folog.return.keep", content: keepContent, trigger: nil)
        spy.suspendAuth = true
        let service = ScheduleService(client: spy, registerDelegate: false)
        let schedule = FocusSchedule(title: "夜", hour: 19, minute: 0, weekdays: [2], durationMinutes: 25, subject: .math)

        let enableTask = Task { try await service.update([schedule]) }
        while spy.authGate == nil { await Task.yield() }

        schedule.enabled = false
        let disableTask = Task { try await service.update([schedule]) }
        await Task.yield()

        spy.authGate?.resume(returning: true)
        spy.authGate = nil
        try await enableTask.value
        try await disableTask.value

        XCTAssertFalse(spy.pending.keys.contains { $0.hasPrefix("focus.") })
        XCTAssertTrue(spy.addedIDs.isEmpty)
        XCTAssertNotNil(spy.pending["folog.return.keep"])
    }

    func testScheduleUpdateOffMidAddRemovesPartialNotifications() async throws {
        let spy = ScheduleNotificationClientSpy()
        spy.suspendFirstAdd = true
        let service = ScheduleService(client: spy, registerDelegate: false)
        let schedule = FocusSchedule(title: "英語", hour: 20, minute: 30, weekdays: [2, 4], durationMinutes: 25, subject: .english)

        let enableTask = Task { try await service.update([schedule]) }
        while spy.addGate == nil { await Task.yield() }

        schedule.enabled = false
        let disableTask = Task { try await service.update([schedule]) }
        await Task.yield()

        spy.addGate?.resume(returning: ())
        spy.addGate = nil
        try await enableTask.value
        try await disableTask.value

        XCTAssertFalse(spy.pending.keys.contains { $0.hasPrefix("focus.") })
        XCTAssertEqual(spy.addedIDs.count, 1)
    }

    func testScheduleUpdateDeniedAuthorizationOnlyThrowsForCurrentRequest() async throws {
        let spy = ScheduleNotificationClientSpy()
        spy.suspendAuth = true
        let service = ScheduleService(client: spy, registerDelegate: false)
        let schedule = FocusSchedule(title: "数学", hour: 18, minute: 0, weekdays: [3], durationMinutes: 25, subject: .math)

        let enableTask = Task { try await service.update([schedule]) }
        while spy.authGate == nil { await Task.yield() }

        schedule.enabled = false
        let disableTask = Task { try await service.update([schedule]) }
        await Task.yield()

        spy.authGate?.resume(returning: false)
        spy.authGate = nil
        try await enableTask.value
        try await disableTask.value
        XCTAssertFalse(spy.pending.keys.contains { $0.hasPrefix("focus.") })

        spy.suspendAuth = false
        spy.authResult = false
        schedule.enabled = true
        do {
            try await service.update([schedule])
            XCTFail("Expected authorization error")
        } catch let error as NSError {
            XCTAssertEqual(error.code, 2)
        }
    }

    func testLeavingSchedulesSixRemindersAndReturnKeepsStudyPaused() async throws {
        let client = ReminderClientSpy()
        let reminders = FocusReminderService(client: client)
        await reminders.prepare(mode: .frequent)
        let focus = FocusCoordinator(reminders: reminders, modelIsReady: { true })
        await focus.start(minutes: 25, cameraEnabled: false, reminderMode: .frequent, liveActivityEnabled: false)
        defer { focus.finish() }
        focus.backgrounded()
        let seconds = focus.elapsed
        await reminders.waitForPendingWork()
        XCTAssertTrue(focus.isPaused)
        XCTAssertNotNil(focus.awaySince)
        XCTAssertEqual(client.requests.count, 6)
        XCTAssertEqual(client.requests.compactMap { ($0.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval }.map { Int($0.rounded()) }, [10, 30, 60, 120, 180, 300])
        XCTAssertTrue(client.requests.allSatisfy { $0.content.userInfo["focusSessionID"] as? String == focus.active?.id.uuidString })
        focus.backgrounded() // A duplicate lifecycle event must not create a second batch.
        await reminders.waitForPendingWork()
        XCTAssertEqual(client.requests.count, 6)
        focus.foregrounded()
        XCTAssertTrue(client.pending.isEmpty)
        XCTAssertTrue(focus.isPaused) // Opening a notification must never start the camera.
        XCTAssertEqual(focus.elapsed, seconds)
        // Leaving again without pressing Resume is still an unfinished return, not an intentional pause.
        focus.backgrounded()
        await reminders.waitForPendingWork()
        XCTAssertEqual(client.requests.count, 12)
        XCTAssertEqual(client.pending.count, 6)
        focus.foregrounded()
        XCTAssertTrue(client.pending.isEmpty)
        await focus.resume()
        XCTAssertFalse(focus.isPaused)
        XCTAssertNil(focus.awaySince)
    }

    func testIntentionalPauseAndBreakNeverScheduleReturnReminders() async {
        let client = ReminderClientSpy()
        let reminders = FocusReminderService(client: client)
        await reminders.prepare(mode: .frequent)
        let focus = FocusCoordinator(reminders: reminders, modelIsReady: { true })
        await focus.start(minutes: 25, cameraEnabled: false, reminderMode: .frequent, liveActivityEnabled: false)
        defer { focus.finish() }
        focus.pause(); focus.backgrounded()
        await reminders.waitForPendingWork()
        XCTAssertTrue(client.requests.isEmpty)
        XCTAssertNil(focus.awaySince)
        focus.foregrounded(); await focus.resume(); focus.takeBreak()
        focus.backgrounded()
        await reminders.waitForPendingWork()
        XCTAssertTrue(focus.isResting)
        XCTAssertGreaterThan(focus.restRemaining, 0)
        XCTAssertTrue(client.requests.isEmpty)
        focus.foregrounded()
        XCTAssertTrue(focus.isResting)
    }

    func testDeniedPermissionAndOffNeverScheduleAndDoNotRepeatPrompt() async {
        let client = ReminderClientSpy()
        client.authorization = .denied
        let reminders = FocusReminderService(client: client)
        await reminders.prepare(mode: .frequent)
        XCTAssertFalse(reminders.permitted)
        XCTAssertNotNil(reminders.notice)
        XCTAssertEqual(client.permissionRequests, 0)
        reminders.schedule(sessionID: UUID(), remainingSeconds: 600, mode: .frequent)
        await reminders.waitForPendingWork()
        XCTAssertTrue(client.requests.isEmpty)
        client.authorization = .notDetermined
        await reminders.prepare(mode: .off)
        XCTAssertEqual(client.permissionRequests, 0)
        await reminders.prepare(mode: .gentle)
        XCTAssertTrue(reminders.permitted)
        XCTAssertEqual(client.permissionRequests, 1)
        reminders.schedule(sessionID: UUID(), remainingSeconds: 600, mode: .off)
        await reminders.waitForPendingWork()
        XCTAssertTrue(client.requests.isEmpty)
    }

    func testReturnDuringInFlightAddRemovesLateNotificationAndPreservesSchedules() async {
        let client = ReminderClientSpy()
        client.pending = ["focus.existing.weekday"]
        client.suspendNextAdd = true
        let reminders = FocusReminderService(client: client)
        await reminders.prepare(mode: .frequent)
        reminders.schedule(sessionID: UUID(), remainingSeconds: 600, mode: .frequent)
        while client.continuation == nil { await Task.yield() }
        reminders.cancel()
        client.continuation?.resume(); client.continuation = nil
        await reminders.waitForPendingWork()
        XCTAssertEqual(client.pending, ["focus.existing.weekday"])
        XCTAssertEqual(client.requests.count, 1)
    }

    func testFinishCancelsRemindersAndColdLaunchCleanupPreservesOtherNotifications() async {
        let client = ReminderClientSpy()
        let reminders = FocusReminderService(client: client)
        await reminders.prepare(mode: .gentle)
        let focus = FocusCoordinator(reminders: reminders, modelIsReady: { true })
        await focus.start(minutes: 25, cameraEnabled: false, reminderMode: .gentle, liveActivityEnabled: false)
        focus.backgrounded(); await reminders.waitForPendingWork()
        XCTAssertEqual(client.pending.count, 3)
        focus.finish()
        XCTAssertTrue(client.pending.isEmpty)
        client.pending = ["focus.schedule.2", "folog.return.old.0"]
        await reminders.clearStale()
        XCTAssertEqual(client.pending, ["focus.schedule.2"])
    }

    func testCleanupKeepsCurrentEpisodeAndRemovesOlderRequests() async {
        let client = ReminderClientSpy()
        let reminders = FocusReminderService(client: client)
        await reminders.prepare(mode: .gentle)
        reminders.schedule(sessionID: UUID(), remainingSeconds: 600, mode: .gentle)
        await reminders.waitForPendingWork()
        let current = client.pending
        client.pending.formUnion(["folog.return.previous.0", "focus.schedule.2"])
        await reminders.clearStale()
        XCTAssertEqual(client.pending, current.union(["focus.schedule.2"]))
        reminders.cancel()
    }

    func testFailedSchedulingCleansUpPartialBatch() async {
        let client = ReminderClientSpy()
        client.failAfter = 2
        let reminders = FocusReminderService(client: client)
        await reminders.prepare(mode: .frequent)
        reminders.schedule(sessionID: UUID(), remainingSeconds: 600, mode: .frequent)
        await reminders.waitForPendingWork()
        XCTAssertTrue(client.pending.isEmpty)
        XCTAssertNotNil(reminders.notice)
    }

    func testReturnLinksRejectForeignAndAmbiguousTargets() {
        let id = UUID()
        XCTAssertEqual(FocusReturnLink.sessionID(from: FocusReturnLink.url(sessionID: id)), id)
        for value in ["https://focus/\(id)", "folog://user@focus/\(id)", "folog://focus/\(id)?resume=true", "folog://focus/\(id)/extra", "folog://focus/\(id)#extra", "folog://focus/invalid"] {
            XCTAssertNil(FocusReturnLink.sessionID(from: URL(string: value)!))
        }
    }
}

@MainActor private final class ReminderClientSpy: FocusNotificationClient {
    var authorization = FocusNotificationPermission.allowed
    var requests: [UNNotificationRequest] = []
    var pending: Set<String> = []
    var permissionRequests = 0
    var suspendNextAdd = false
    var continuation: CheckedContinuation<Void, Never>?
    var failAfter: Int?
    func permission() async -> FocusNotificationPermission { authorization }
    func requestPermission() async throws -> Bool { permissionRequests += 1; return true }
    func add(_ request: UNNotificationRequest) async throws {
        if suspendNextAdd {
            suspendNextAdd = false
            await withCheckedContinuation { continuation = $0 }
        }
        if let failAfter, requests.count >= failAfter { throw NSError(domain: "ReminderTest", code: 1) }
        requests.append(request); pending.insert(request.identifier)
    }
    func remove(_ identifiers: [String]) { pending.subtract(identifiers) }
    func identifiers() async -> [String] { Array(pending) }
}

@MainActor private final class ScheduleNotificationClientSpy: ScheduleNotificationClient {
    var pending: [String: UNNotificationRequest] = [:]
    var addedIDs: [String] = []
    var authResult = true
    var suspendAuth = false
    var authGate: CheckedContinuation<Bool, Error>?
    var suspendFirstAdd = false
    var addGate: CheckedContinuation<Void, Error>?
    func requestAuthorization() async throws -> Bool {
        if suspendAuth {
            suspendAuth = false
            return try await withCheckedThrowingContinuation { authGate = $0 }
        }
        return authResult
    }
    func pendingIdentifiers() async -> [String] { Array(pending.keys) }
    func removePending(_ identifiers: [String]) {
        for id in identifiers { pending.removeValue(forKey: id) }
    }
    func add(_ request: UNNotificationRequest) async throws {
        pending[request.identifier] = request
        addedIDs.append(request.identifier)
        if suspendFirstAdd {
            suspendFirstAdd = false
            try await withCheckedThrowingContinuation { addGate = $0 }
        }
    }
}
