import XCTest
import CryptoKit
import SwiftData
import UserNotifications
@testable import FoLog

private struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64 = 0x9E37_79B9_7F4A_7C15) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
        let unit = Double(next() >> 11) / Double(1 << 53)
        return range.lowerBound + unit * (range.upperBound - range.lowerBound)
    }
}

final class BugHistoryPropertyTests: XCTestCase {
    // Commits: 346e361, 28a8255
    func testDurationDragPositionBoundsMonotonicityAndZeroIdentity() {
        var rng = SeededRNG(seed: 101)
        for _ in 0..<400 {
            let count = Int.random(in: 1...8, using: &rng)
            let start = Int.random(in: 0..<count, using: &rng)
            let width = CGFloat(rng.nextDouble(in: 10...200))
            let t1 = CGFloat(rng.nextDouble(in: -600...600))
            let t2 = t1 + CGFloat(rng.nextDouble(in: 0...400))

            let off1 = DurationDragPosition.offset(start: start, translation: t1, segmentWidth: width, count: count)
            let off2 = DurationDragPosition.offset(start: start, translation: t2, segmentWidth: width, count: count)
            XCTAssertGreaterThanOrEqual(off1, 0)
            XCTAssertLessThanOrEqual(off1, width * CGFloat(count - 1) + 1e-6)
            XCTAssertGreaterThanOrEqual(off2, off1 - 1e-6)

            let idx1 = DurationDragPosition.index(offset: off1, segmentWidth: width, count: count)
            let idx2 = DurationDragPosition.index(offset: off2, segmentWidth: width, count: count)
            XCTAssertTrue((0..<count).contains(idx1))
            XCTAssertTrue((0..<count).contains(idx2))
            XCTAssertGreaterThanOrEqual(idx2, idx1)

            let zeroOff = DurationDragPosition.offset(start: start, translation: 0, segmentWidth: width, count: count)
            XCTAssertEqual(DurationDragPosition.index(offset: zeroOff, segmentWidth: width, count: count), start)
        }
    }

    // Commits: c553c69, 28a8255
    func testLocalProfileSanitizationIdempotenceAndAtomicFallback() throws {
        var rng = SeededRNG(seed: 202)
        let pool = [" ", "\n", "\t", "あ", "A", "1", "🌱", "名"]
        for _ in 0..<250 {
            let len = Int.random(in: 0...60, using: &rng)
            let rawName = (0..<len).map { _ in pool.randomElement(using: &rng)! }.joined()
            let rawAvatar = Int.random(in: -50...50, using: &rng)
            let clean = LocalProfile.sanitized(name: rawName, avatar: rawAvatar)
            XCTAssertLessThanOrEqual(clean.name.count, 30)
            XCTAssertTrue((0...3).contains(clean.avatar))
            XCTAssertEqual(clean.name, clean.name.trimmingCharacters(in: .whitespacesAndNewlines))
            XCTAssertEqual(LocalProfile.sanitized(name: clean.name, avatar: clean.avatar), clean)
        }

        // Atomic fallback: having local name + userID avatar must NEVER mix local.name with userID.avatar.
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "BugHistoryPropertyTests.profile.\(UUID().uuidString)"))
        let account = UUID()
        LocalProfile(name: "ローカル名", avatar: 2).save(userID: nil, defaults: defaults)
        defaults.set(3, forKey: LocalProfile.key(account) + ".avatar")
        let loaded = LocalProfile.load(userID: account, defaults: defaults)
        XCTAssertEqual(loaded, LocalProfile(name: "ローカル名", avatar: 2))
        LocalProfile(name: "アカウント名", avatar: 1).save(userID: account, defaults: defaults)
        XCTAssertEqual(LocalProfile.load(userID: account, defaults: defaults), LocalProfile(name: "アカウント名", avatar: 1))
    }

    // Commit: 28a8255
    func testCameraRotationPeriodicityAndExactQuarterTurns() {
        var rng = SeededRNG(seed: 303)
        for _ in 0..<300 {
            let angle = CGFloat(rng.nextDouble(in: -1080...1080))
            let r1 = CameraRotation(nearestTo: angle)
            let r2 = CameraRotation(nearestTo: angle + 360)
            let r3 = CameraRotation(nearestTo: angle - 720)
            XCTAssertTrue([0, 90, 180, 270].contains(r1.rawValue))
            XCTAssertEqual(r1, r2)
            XCTAssertEqual(r1, r3)
        }
    }

    // Commit: 28a8255
    func testSharedActivityCountsAsFocusingExhaustive() {
        for activity in SharedActivity.allCases {
            XCTAssertEqual(activity.countsAsFocusing, activity != .away && activity != .resting)
        }
    }

    // Commit: 360cc77
    func testShareIdentityDeterminismV8BitsAndInjectivity() {
        var seen: Set<UUID> = []
        for _ in 0..<200 {
            let session = UUID()
            let account = UUID()
            let a = ShareIdentity(sessionID: session, account: account)
            let b = ShareIdentity(sessionID: session, account: account)
            XCTAssertEqual(a.cardID, b.cardID)
            let bytes = withUnsafeBytes(of: a.cardID.uuid) { Array($0) }
            XCTAssertEqual(bytes[6] & 0xf0, 0x80)
            XCTAssertEqual(bytes[8] & 0xc0, 0x80)
            XCTAssertTrue(seen.insert(a.cardID).inserted)
        }
    }

    // Commit: 31d0125 (including equal-startedAt heir determinism)
    @MainActor func testFocusSessionDeletePreservesDayMetadataAndSharedMusic() throws {
        var rng = SeededRNG(seed: 404)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let baseDay = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))

        for trial in 0..<25 {
            let container = try ModelContainer(for: FocusSession.self, DeskObservation.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            let context = container.mainContext
            let sharedMusic = "shared-\(UUID().uuidString).m4a"
            let musicURL = try XCTUnwrap(ClipFiles.url(sharedMusic))
            try Data([UInt8(trial & 0xff)]).write(to: musicURL)
            defer { try? FileManager.default.removeItem(at: musicURL) }

            let sameStart = Bool.random(using: &rng)
            var logs: [FocusSession] = []
            for idx in 0..<3 {
                let s = FocusSession(targetMinutes: 25)
                s.startedAt = baseDay.addingTimeInterval(sameStart ? 3600 : Double(idx + 1) * 1800)
                s.endedAt = s.startedAt.addingTimeInterval(600)
                s.dayMusicFile = sharedMusic
                context.insert(s)
                logs.append(s)
            }
            let sorted = logs.sorted { ($0.startedAt, $0.id.uuidString) < ($1.startedAt, $1.id.uuidString) }
            let first = sorted[0]
            let second = sorted[1]
            first.dayCaption = "メモ\(trial)"
            first.dayClipLiked = true
            second.dayCaption = Bool.random(using: &rng) ? "既存\(trial)" : nil
            try context.save()

            let secondBeforeCaption = second.dayCaption
            try FocusSession.delete(first, in: context, calendar: calendar)

            XCTAssertEqual(second.dayCaption, secondBeforeCaption ?? "メモ\(trial)")
            XCTAssertEqual(second.dayClipLiked, true)
            XCTAssertTrue(FileManager.default.fileExists(atPath: musicURL.path))
        }
    }

    // Commit: a273e16
    @MainActor func testSamplingIntervalAndFocusEvidenceProperties() {
        var rng = SeededRNG(seed: 505)
        for _ in 0..<300 {
            let processing = rng.nextDouble(in: 0...120)
            let minimum = Double(Int.random(in: 1...30, using: &rng))
            let interval = FocusCoordinator.samplingInterval(processingTime: processing, minimum: minimum)
            XCTAssertGreaterThanOrEqual(interval, minimum)
            XCTAssertGreaterThanOrEqual(interval - processing, 1.0 - 1e-9)
            XCTAssertEqual(interval, interval.rounded())
        }

        // Evidence stillSeconds >= 0 and decouples coveredSeconds from sampleInterval.
        var evidence = FocusEvidence()
        let learning = DeskResult(activity: .study, subject: .math, cue: .engaged)
        for _ in 0..<250 {
            let motion: Double? = Int.random(in: 0...10, using: &rng) == 0 ? nil : (Int.random(in: 0...25, using: &rng) == 0 ? .nan : rng.nextDouble(in: 0...0.3))
            let sampleInterval = Int.random(in: 0...15, using: &rng) == 0 ? Double.nan : rng.nextDouble(in: -5...30)
            let covered = Int.random(in: 0...15, using: &rng) == 0 ? Double.nan : rng.nextDouble(in: -5...10)
            let usable = Bool.random(using: &rng)
            let decision = evidence.evaluate(result: learning, motion: motion, sampleInterval: sampleInterval, coveredSeconds: covered, usable: usable)
            XCTAssertGreaterThanOrEqual(evidence.stillSeconds, 0)
            if decision.state == .still {
                XCTAssertGreaterThanOrEqual(evidence.stillSeconds, 30)
            }
        }
    }

    // Commit: 31d0125
    @MainActor func testScheduleServiceColdLaunchDeliveryExactlyOnceAcrossInterleavings() {
        let center = UNUserNotificationCenter.current()
        let prev = center.delegate
        defer { center.delegate = prev }
        var rng = SeededRNG(seed: 606)
        for _ in 0..<50 {
            let service = ScheduleService()
            var received: [UUID] = []
            var pendingSchedule: UUID?
            var pendingFocus: UUID?
            for _ in 0..<10 {
                switch Int.random(in: 0..<4, using: &rng) {
                case 0:
                    let id = UUID()
                    if service.onOpen == nil { pendingSchedule = id } else { received.append(id) }
                    service.open(schedule: id)
                case 1:
                    let id = UUID()
                    if service.onOpenFocus == nil { pendingFocus = id } else { received.append(id) }
                    service.open(focus: id)
                case 2:
                    if let s = pendingSchedule { received.append(s); pendingSchedule = nil }
                    service.onOpen = { received.append($0) }
                default:
                    if let f = pendingFocus { received.append(f); pendingFocus = nil }
                    service.onOpenFocus = { received.append($0) }
                }
            }
            var delivered: [UUID] = []
            let service2 = ScheduleService()
            let s1 = UUID(); let f1 = UUID()
            service2.open(schedule: s1); service2.open(focus: f1)
            service2.onOpen = { delivered.append($0) }
            service2.onOpenFocus = { delivered.append($0) }
            service2.onOpen = { delivered.append($0) }
            XCTAssertEqual(delivered, [s1, f1])
        }
    }

    // Commits: fc347b8, 3bb7bd2, ddc1b25, 23d64de (all 4 previously untested invitation paths)
    @MainActor func testSocialRespondInvitationErrorClassificationAndOptimisticRemoval() async {
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "key", webAuthURL: nil)
        let inv1 = GroupInvitation(group_id: UUID(), name: "A", emoji: "📚", invited_by: UUID(), inviter_name: "U", inviter_avatar: 0, member_count: 2)
        let inv2 = GroupInvitation(group_id: UUID(), name: "B", emoji: "✏️", invited_by: UUID(), inviter_name: "V", inviter_avatar: 1, member_count: 3)

        enum Scenario { case acceptWithRefreshFail, falseStillListedQuota, falseGoneExpired, falseFetchFailed }
        for scenario in [Scenario.acceptWithRefreshFail, .falseStillListedQuota, .falseGoneExpired, .falseFetchFailed] {
            let social = SocialService(config: config) { request in
                let url = request.url!
                let path = url.path
                func ok(_ body: String) -> (Data, URLResponse) {
                    (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
                }
                func fail(_ code: Int) -> (Data, URLResponse) {
                    (Data("{}".utf8), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!)
                }
                if path.contains("respond_group_invitation") {
                    return ok(scenario == .acceptWithRefreshFail ? "true" : "false")
                }
                if path.contains("group_invitations") {
                    switch scenario {
                    case .acceptWithRefreshFail, .falseFetchFailed: return fail(500)
                    case .falseStillListedQuota:
                        let json = try JSONEncoder().encode([inv1, inv2])
                        return (json, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
                    case .falseGoneExpired:
                        let json = try JSONEncoder().encode([inv2])
                        return (json, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
                    }
                }
                if path.contains("friend_cards") || path.contains("friend_list") || path.contains("group_list") || path.contains("reactions") {
                    return scenario == .acceptWithRefreshFail ? fail(500) : ok("[]")
                }
                return ok("[]")
            }
            social.authenticateForTesting(userID: UUID())
            social.groupInvitations = [inv1, inv2]
            let result = await social.respond(to: inv1, accept: true)
            switch scenario {
            case .acceptWithRefreshFail:
                XCTAssertTrue(result)
                XCTAssertFalse(social.groupInvitations.contains(where: { $0.group_id == inv1.group_id }))
            case .falseStillListedQuota:
                XCTAssertFalse(result)
                XCTAssertEqual(social.errorMessage, "グループの人数か参加できる数が上限です。")
            case .falseGoneExpired:
                XCTAssertFalse(result)
                XCTAssertEqual(social.errorMessage, "この招待は使えなくなりました。")
            case .falseFetchFailed:
                XCTAssertFalse(result)
                XCTAssertEqual(social.errorMessage, SocialError.failed(0).localizedDescription)
                XCTAssertEqual(social.groupInvitations, [inv1, inv2])
            }
        }
    }

    // Commits: c553c69, 31d0125 + Counterexample #3 (presence/flush lost wakeup & 4xx non-blocking)
    @MainActor func testPresenceCoalescingAndFlushAccountSwitchAndNonBlocking4xx() async throws {
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "key", webAuthURL: nil)
        final class Spy: @unchecked Sendable {
            var presences: [(String, String?)] = []
            var gate: CheckedContinuation<Void, Never>?
            var suspendFirstPresence = true
        }
        let spy = Spy()
        let social = SocialService(config: config) { request in
            let url = request.url!
            if url.path.contains("set_activity_presence") {
                if spy.suspendFirstPresence {
                    spy.suspendFirstPresence = false
                    await withCheckedContinuation { spy.gate = $0 }
                }
                let obj = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]) ?? [:]
                spy.presences.append((request.value(forHTTPHeaderField: "Authorization") ?? "", obj["activity_code"] as? String))
                return (Data("{}".utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            return (Data("[]".utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let accA = UUID()
        social.authenticateForTesting(userID: accA)
        social.sharePresence = true
        let t1 = Task { await social.presence(activity: .study) }
        while spy.gate == nil { await Task.yield() }
        // Caller 2 arrives with .resting while Caller 1's request is suspended.
        let t2 = Task { await social.presence(activity: .resting) }
        await Task.yield()
        spy.gate?.resume(); spy.gate = nil
        await t1.value; await t2.value
        XCTAssertTrue(spy.presences.contains(where: { $0.1 == SharedActivity.resting.rawValue }))

        // 4xx job must not block valid subsequent jobs in ShareJob queue.
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, ShareJob.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let badID = UUID(), goodID = UUID(), accB = UUID()
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let badCard = SharedCard(id: badID, user_id: accB, duration_seconds: 999_999, subject: "math", completed_at: .now)
        let goodCard = SharedCard(id: goodID, user_id: accB, duration_seconds: 1200, subject: "math", completed_at: .now)
        let badIdentity = ShareIdentity(sessionID: badID, account: accB)
        let goodIdentity = ShareIdentity(sessionID: goodID, account: accB)
        for (id, card) in [(badIdentity.cardID, badCard), (goodIdentity.cardID, goodCard)] {
            let s = FocusSession(targetMinutes: 25)
            s.id = card.id; s.endedAt = .now
            ctx.insert(s)
            ctx.insert(ShareJob(sessionID: id, payload: try enc.encode(card)))
        }
        try ctx.save()
        var uploaded: [UUID] = []
        let flushSocial = SocialService(config: config) { request in
            let url = request.url!
            if url.path.contains("shared_cards"), request.httpMethod == "POST" {
                let card = try JSONDecoder.iso.decode(SharedCard.self, from: request.httpBody ?? Data())
                if card.id == badIdentity.cardID {
                    return (Data("{}".utf8), HTTPURLResponse(url: url, statusCode: 400, httpVersion: nil, headerFields: nil)!)
                }
                uploaded.append(card.id)
                return (Data("[]".utf8), HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)!)
            }
            return (Data("[]".utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        flushSocial.authenticateForTesting(userID: accB)
        await flushSocial.flush(ctx)
        XCTAssertEqual(uploaded, [goodIdentity.cardID])
    }

    // Commit: 285aaa7
    @MainActor func testKeychainSessionStoreStateMachineNeverRestoresSignedOutUser() async throws {
        final class FlakyStore: AuthSessionStore {
            var stored: Data?
            var failRead = false
            var failDelete = false
            func read() throws -> Data? {
                if failRead { throw SocialError.expired }
                return stored
            }
            func write(_ data: Data) throws { stored = data }
            func delete() -> Bool {
                if failDelete { return false }
                stored = nil
                return true
            }
        }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "BugHistoryPropertyTests.keychain.\(UUID().uuidString)"))
        let store = FlakyStore()
        let user = UUID()
        store.stored = Data(#"{"access_token":"a","refresh_token":"r","expires_at":4102444800,"user":{"id":"\#(user)"}}"#.utf8)
        let config = BackendConfig(url: "https://example.supabase.co", publishableKey: "key", webAuthURL: nil)

        // Transient Keychain read failure must not mark emptySessionKey = true.
        store.failRead = true
        let s1 = SocialService(config: config, defaults: defaults, sessionStore: store)
        XCTAssertNil(s1.userID)
        store.failRead = false
        let s2 = SocialService(config: config, defaults: defaults, sessionStore: store)
        XCTAssertEqual(s2.userID, user)

        // Failed delete during signOut must NEVER restore the session on relaunch.
        store.failDelete = true
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, ShareJob.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        await s2.signOut(context: container.mainContext)
        XCTAssertNil(s2.userID)
        let s3 = SocialService(config: config, defaults: defaults, sessionStore: store)
        XCTAssertNil(s3.userID)
        store.failDelete = false
        let s4 = SocialService(config: config, defaults: defaults, sessionStore: store)
        XCTAssertNil(s4.userID)
        XCTAssertNil(store.stored)
    }

    // Commits: 228c9b5, 285aaa7
    func testTokenChoiceConstraintMatchesBruteForcePrefixOracle() {
        var rng = SeededRNG(seed: 707)
        let end = 999
        for _ in 0..<150 {
            let count = Int.random(in: 2...16, using: &rng)
            var set: [[Int]] = []
            for _ in 0..<count {
                let len = Int.random(in: 2...6, using: &rng)
                let seq = (0..<len).map { _ in Int.random(in: 1...5, using: &rng) }
                if !set.contains(seq) { set.append(seq) }
            }
            guard !set.isEmpty else { continue }
            var constraint = TokenChoiceConstraint(choices: set, endToken: end)
            var oracle = set
            var pos = 0
            while !oracle.isEmpty {
                let expectedAllowed = Set(oracle.map { pos < $0.count ? $0[pos] : end })
                XCTAssertEqual(constraint.allowedTokens, expectedAllowed)
                if Bool.random(using: &rng) {
                    let skipped = constraint.consumeDeterministicTokens()
                    for tok in skipped {
                        oracle = oracle.filter { pos < $0.count ? $0[pos] == tok : tok == end }
                        pos += 1
                    }
                    XCTAssertEqual(constraint.allowedTokens, Set(oracle.map { pos < $0.count ? $0[pos] : end }))
                }
                guard let pick = constraint.allowedTokens.sorted().randomElement(using: &rng) else { break }
                constraint.accept(pick)
                oracle = oracle.filter { pos < $0.count ? $0[pos] == pick : pick == end }
                pos += 1
                if pick == end || pos > 10 { break }
            }
        }
    }

    // Commit: 285aaa7
    func testScreenSignatureSymmetryReflexivityAndEdgeSensitivity() {
        let dim = 64
        var rng = SeededRNG(seed: 808)
        for _ in 0..<40 {
            var rawA = [UInt8](repeating: 0, count: dim * dim * 3)
            for i in rawA.indices { rawA[i] = UInt8.random(in: 20...235, using: &rng) }
            let sigA = ScreenSignature(rgb: Data(rawA), dimension: dim)
            XCTAssertTrue(sigA.usable)
            XCTAssertTrue(sigA.matches(sigA))

            var rawEdge = rawA
            // Modify bottom-right 4x4 corner drastically.
            for y in (dim - 4)..<dim {
                for x in (dim - 4)..<dim {
                    let idx = (y * dim + x) * 3
                    rawEdge[idx] = 255; rawEdge[idx + 1] = 255; rawEdge[idx + 2] = 255
                }
            }
            let sigEdge = ScreenSignature(rgb: Data(rawEdge), dimension: dim)
            XCTAssertEqual(sigA.matches(sigEdge), sigEdge.matches(sigA))
            XCTAssertFalse(sigA.matches(sigEdge))
        }
    }

    // Commit: 285aaa7
    func testAsyncSingleFlightRandomizedConcurrency() async throws {
        actor Counter {
            var runs = 0
            func bump() -> Int { runs += 1; return runs }
        }
        let flight = AsyncSingleFlight<Int>()
        let counter = Counter()
        let results = try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<24 {
                group.addTask {
                    try await flight.load {
                        try await Task.sleep(for: .milliseconds(15))
                        return await counter.bump()
                    }
                }
            }
            var values: [Int] = []
            for try await v in group { values.append(v) }
            return values
        }
        let totalRuns = await counter.runs
        XCTAssertEqual(totalRuns, 1)
        XCTAssertEqual(Set(results), [1])
    }

    // Commit: 360cc77 + empty host guard
    func testWebAuthenticationRandomizedRoundTripAndTamperRejection() throws {
        var rng = SeededRNG(seed: 909)
        for _ in 0..<25 {
            let challenge = WebAuthenticationChallenge()
            let authURL = try challenge.url(base: URL(string: "https://auth.folog.jp")!, reauthenticating: Bool.random(using: &rng))
            XCTAssertNotNil(authURL.query)
            XCTAssertThrowsError(try WebAuthenticationChallenge().url(base: URL(string: "https:///foo")!, reauthenticating: false))

            let peer = P256.KeyAgreement.PrivateKey()
            let secret = try peer.sharedSecretFromKeyAgreement(with: challenge.privateKey.publicKey)
            let key = secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(challenge.state.utf8),
                                                     sharedInfo: WebAuthenticationChallenge.info, outputByteCount: 32)
            let payload = Data((0..<128).map { _ in UInt8.random(in: 32...126, using: &rng) })
            let sealed = try AES.GCM.seal(payload, using: key, authenticating: Data(challenge.state.utf8))
            var boxBytes = Data(sealed.combined!)
            let envelope = #"{"key":"\#(peer.publicKey.x963Representation.base64URL)","box":"\#(boxBytes.base64URL)"}"#
            let callback = URL(string: "folog://auth/callback?state=\(challenge.state)#\(Data(envelope.utf8).base64URL)")!
            XCTAssertEqual(try challenge.decrypt(callback, now: challenge.createdAt.addingTimeInterval(300)), payload)

            // Random bit flip must always fail.
            let flipIndex = Int.random(in: 0..<boxBytes.count, using: &rng)
            boxBytes[flipIndex] ^= 1
            let badEnv = #"{"key":"\#(peer.publicKey.x963Representation.base64URL)","box":"\#(boxBytes.base64URL)"}"#
            let badURL = URL(string: "folog://auth/callback?state=\(challenge.state)#\(Data(badEnv.utf8).base64URL)")!
            XCTAssertThrowsError(try challenge.decrypt(badURL, now: challenge.createdAt.addingTimeInterval(10)))
        }
    }

    func testClipMusicSelectionRangeContainmentProperty() {
        var rng = SeededRNG(seed: 1010)
        for _ in 0..<300 {
            let dur = rng.nextDouble(in: 10...600)
            let start = rng.nextDouble(in: 0...(dur - 2))
            let end = rng.nextDouble(in: (start + 1)...dur)
            let sel = ClipMusicSelection(track: AppleMusicTrack(id: "t", title: "T", artist: "A", duration: dur), start: start, end: end)
            XCTAssertTrue(sel.isValid)
            for t in [rng.nextDouble(in: -50...2000), .nan, .infinity, -.infinity] {
                let pos = sel.songTime(at: t)
                XCTAssertTrue(pos >= start - 1e-9 && pos <= end + 1e-9)
            }
        }
    }

    // Adversarial URL / path containment fuzzing (including Counterexample #2: ClipFiles.url("/"))
    func testAdversarialURLAndClipPathContainment() {
        for bad in ["/", ".", "..", "../foo.mp4", "a/b.mp4", "/etc/passwd", "foo\0.mp4", ""] {
            XCTAssertNil(ClipFiles.url(bad), "Expected nil for \(bad.debugDescription)")
        }
        XCTAssertEqual(ClipFiles.url("valid.mp4")?.lastPathComponent, "valid.mp4")

        for badInvite in ["", "nothex123456", "folog://user@invite/friend?code=ABCDEF012345",
                          "folog://invite/friend?code=ABCDEF012345#frag", "folog://invite/other?code=ABCDEF012345"] {
            XCTAssertNil(SocialInvite.parse(badInvite))
        }
        let goodInvite = SocialInvite(kind: .group, code: "ABCDEF012345")
        XCTAssertEqual(SocialInvite.parse(goodInvite.url.absoluteString), goodInvite)
    }

    // Counterexample #9 & #7
    @MainActor func testReminderPrepareRaceAndAttachCrashRecovery() async throws {
        final class SlowClient: FocusNotificationClient {
            var permGate: CheckedContinuation<Void, Never>?
            func permission() async -> FocusNotificationPermission {
                await withCheckedContinuation { permGate = $0 }
                return .allowed
            }
            func requestPermission() async throws -> Bool { true }
            func add(_ request: UNNotificationRequest) async throws {}
            func remove(_ identifiers: [String]) {}
            func identifiers() async -> [String] { [] }
        }
        let client = SlowClient()
        let reminders = FocusReminderService(client: client)
        let gentleTask = Task { await reminders.prepare(mode: .gentle) }
        while client.permGate == nil { await Task.yield() }
        await reminders.prepare(mode: .off)
        client.permGate?.resume()
        await gentleTask.value
        XCTAssertFalse(reminders.permitted)

        // Crash recovery must transition finished sessions still marked clipState == "recording" to "failed".
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let stuck = FocusSession(targetMinutes: 25)
        stuck.endedAt = .now
        stuck.state = "finished"
        stuck.clipState = "recording"
        ctx.insert(stuck)
        try ctx.save()
        let coordinator = FocusCoordinator(modelIsReady: { true })
        await coordinator.attach(ctx)
        XCTAssertEqual(stuck.clipState, "failed")
    }
}

private extension JSONDecoder {
    static let iso: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
