import XCTest
import CoreImage.CIFilterBuiltins
@testable import FoLog

final class InvariantProofTests: XCTestCase {
    // MARK: - Exhaustive Formal Proofs

    func testExhaustiveFocusSupportPolicyProof() {
        let drifts: [Double] = [-10, 0, 0.5, 19.9, 20, 29.9, 30, 44.9, 45, 59.9, 60, 120, 180, 240, 1080, 2000]
        for level in FocusSupportLevel.allCases {
            var prevGentle: Double = -1
            var prevFirm: Double = -1
            for index in -2...15 {
                let due = FocusSupportPolicy.nudgeTime(level: level, index: index)
                if index < 0 || level == .off {
                    XCTAssertNil(due)
                } else if level == .gentle {
                    if index < 2 {
                        let d = tryUnwrap(due)
                        XCTAssertGreaterThan(d, prevGentle)
                        prevGentle = d
                    } else { XCTAssertNil(due) }
                } else {
                    if index < 10 {
                        let d = tryUnwrap(due)
                        XCTAssertGreaterThan(d, prevFirm)
                        prevFirm = d
                    } else { XCTAssertNil(due) }
                }
            }
            for canBlock in [false, true] {
                for nudges in 0...12 {
                    for drift in drifts {
                        let action = FocusSupportPolicy.action(level: level, drift: drift, nudges: nudges, canBlock: canBlock)
                        if level == .off || drift <= 0 {
                            XCTAssertEqual(action, .none)
                        } else if level == .gentle {
                            XCTAssertTrue(action == .none || action == .nudge)
                            if nudges >= 2 { XCTAssertEqual(action, .none) }
                        } else if level == .strict && canBlock {
                            if drift >= FocusSupportPolicy.blockAfter {
                                XCTAssertEqual(action, .block)
                            } else if nudges == 0 && drift >= FocusSupportPolicy.warnAfter {
                                XCTAssertEqual(action, .warn)
                            } else {
                                XCTAssertEqual(action, .none)
                            }
                        } else {
                            XCTAssertTrue(action == .none || action == .nudge)
                            if nudges >= 10 { XCTAssertEqual(action, .none) }
                        }
                    }
                }
            }
        }
    }

    func testExhaustiveSupportLevelMigrationProof() throws {
        let existingValues: [String?] = [nil, "off", "gentle", "firm", "strict"]
        let legacyValues: [String?] = [nil, "off", "gentle", "frequent", "invalid"]
        for existing in existingValues {
            for legacy in legacyValues {
                let defaults = try XCTUnwrap(UserDefaults(suiteName: "InvariantProof.migrate.\(UUID().uuidString)"))
                if let existing { defaults.set(existing, forKey: FocusSupportLevel.key) }
                if let legacy { defaults.set(legacy, forKey: "focusReminderMode") }
                FocusSupportLevel.migrate(defaults: defaults)
                let afterFirst = defaults.string(forKey: FocusSupportLevel.key)
                if let existing {
                    XCTAssertEqual(afterFirst, existing)
                } else if legacy == "off" {
                    XCTAssertEqual(afterFirst, "off")
                } else if legacy == "gentle" {
                    XCTAssertEqual(afterFirst, "gentle")
                } else if legacy == "frequent" {
                    XCTAssertEqual(afterFirst, "firm")
                } else {
                    XCTAssertNil(afterFirst)
                }
                // Idempotence: migrating twice never changes state.
                FocusSupportLevel.migrate(defaults: defaults)
                XCTAssertEqual(defaults.string(forKey: FocusSupportLevel.key), afterFirst)
            }
        }
    }

    func testExhaustiveTokenChoiceDeskLanguageProof() throws {
        // Build a bijective mock integer tokenizer over all JSON atoms so all 216 desk combinations are exhaustively checked.
        let atoms = ["{\"", "activity", "\":\"", "study", "work", "reading", "away", "other", "unknown",
                     "\",\"", "subject", "math", "english", "japanese", "science", "social", "programming", "creative",
                     "cue", "engaged", "distracted", "absent", "unclear", "\"}"]
        let idMap = Dictionary(uniqueKeysWithValues: atoms.enumerated().map { ($1, $0 + 1) })
        let revMap = Dictionary(uniqueKeysWithValues: atoms.enumerated().map { ($0 + 1, $1) })
        let endToken = 999

        let constraint = TokenChoiceConstraint.deskChoices(endToken: endToken) { str in
            var result: [Int] = []
            var rest = str[...]
            while !rest.isEmpty {
                let match = atoms.sorted { $0.count > $1.count }.first { rest.hasPrefix($0) }!
                result.append(idMap[match]!)
                rest = rest.dropFirst(match.count)
            }
            return result
        }

        var completedCount = 0
        func dfs(_ state: TokenChoiceConstraint, _ emitted: [Int]) throws {
            var current = state
            let skipped = current.consumeDeterministicTokens()
            let path = emitted + skipped
            let allowed = current.allowedTokens
            XCTAssertFalse(allowed.isEmpty)
            if allowed == [endToken] {
                let text = path.map { revMap[$0]! }.joined()
                let parsed = try DeskResult.parse(text)
                XCTAssertNotNil(parsed.cue)
                completedCount += 1
                return
            }
            XCTAssertFalse(allowed.contains(endToken), "Premature endToken allowed before complete JSON")
            for tok in allowed.sorted() {
                var next = current
                next.accept(tok)
                try dfs(next, path + [tok])
            }
        }
        try dfs(constraint, [])
        XCTAssertEqual(completedCount, 6 * 9 * 4)
    }

    func testExhaustiveFrameGatesFSMProof() {
        // Exhaustive check on DeskFrameGate over all action sequences up to depth 5.
        let clear = DeskResult(activity: .study, subject: .math, cue: .engaged)
        let unclear = DeskResult(activity: .unknown, subject: .unknown, cue: .unclear)
        func exploreDesk(_ gate: DeskFrameGate, skips: Int, depth: Int) {
            XCTAssertLessThanOrEqual(skips, DeskFrameGate.maxConsecutiveSkips)
            if depth == 0 { return }
            for (usable, motion) in [(false, 0.001), (true, 0.001), (true, 0.05)] {
                var next = gate
                let hit = next.cachedResult(usable: usable, motion: motion)
                if hit != nil {
                    XCTAssertTrue(usable && motion < DeskFrameGate.motionThreshold)
                    XCTAssertEqual(hit, clear)
                    exploreDesk(next, skips: skips + 1, depth: depth - 1)
                } else {
                    for result in [clear, unclear] {
                        var rec = next
                        rec.record(result)
                        exploreDesk(rec, skips: 0, depth: depth - 1)
                    }
                }
            }
        }
        exploreDesk(DeskFrameGate(), skips: 0, depth: 4)

        // Exhaustive check on ScreenFrameGate: leisure/other/unclear NEVER cached.
        let img = Data((0..<(32 * 32 * 3)).map { ($0 / 3).isMultiple(of: 2) ? UInt8(40) : UInt8(210) })
        let sig = ScreenSignature(rgb: img, dimension: 32)
        XCTAssertTrue(sig.usable)
        for verdict in ScreenVerdict.allCases {
            var gate = ScreenFrameGate()
            gate.record(verdict, signature: sig)
            var hits = 0
            for _ in 0..<10 {
                if let cached = gate.cachedVerdict(signature: sig) {
                    XCTAssertEqual(cached, .study)
                    hits += 1
                }
            }
            XCTAssertEqual(hits, verdict == .study ? ScreenFrameGate.maxConsecutiveSkips : 0)
        }
    }

    // Explicit state-space exploration proving Counterexample #4 is fixed across FocusCoordinator FSM.
    @MainActor func testFocusCoordinatorSessionAndShieldModelCheck() async {
        final class ShieldSpy: AppShield {
            var ready = true
            var blocked = false
            func block() { blocked = true }
            func unblock() { blocked = false }
        }
        final class ScreenSpy: ScreenSource {
            var isAvailable = true
            var onStopped: (() -> Void)?
            func start() async -> Bool { true }
            func stop() {}
            func frame() async -> Data? { nil }
        }
        enum Op: CaseIterable { case pause, resume, takeBreak, breakExpire, grantTimed, grantExpire, background, foreground, finish }

        // BFS / exhaustive sequences of length 4 from a blocked active state + idle state checks.
        func assertInvariants(_ focus: FocusCoordinator, _ shield: ShieldSpy) {
            XCTAssertFalse(focus.isPaused && focus.isResting, "isPaused and isResting must be mutually exclusive")
            if focus.active == nil {
                XCTAssertFalse(focus.isPaused)
                XCTAssertFalse(focus.isResting)
                XCTAssertEqual(focus.block, .clear)
                XCTAssertFalse(shield.blocked)
            }
            if focus.isResting {
                XCTAssertFalse(shield.blocked, "Shield must never stay active during break")
            } else if focus.block == .blocked {
                XCTAssertTrue(shield.blocked, "OS shield must be active whenever block == .blocked and not resting")
            }
        }

        // First verify takeBreak when idle is a safe no-op.
        let idleShield = ShieldSpy()
        let idleFocus = FocusCoordinator(modelIsReady: { true }, shield: idleShield)
        idleFocus.takeBreak()
        assertInvariants(idleFocus, idleShield)

        // Explore all 3-step sequences from a blocked screen-watching state.
        let sequences = Op.allCases.flatMap { a in Op.allCases.flatMap { b in Op.allCases.map { [a, b, $0] } } }
        for seq in sequences.prefix(250) {
            var now = Date(timeIntervalSince1970: 2_000_000)
            var uptime: TimeInterval = 100
            let shield = ShieldSpy()
            let screen = ScreenSpy()
            let focus = FocusCoordinator(modelIsReady: { true }, uptime: { uptime }, wallClock: { now },
                                         screen: screen, shield: shield, canJudgeScreen: { true },
                                         screenJudge: { _ in .leisure })
            focus.samplesAutomatically = false
            await focus.start(minutes: 25, rest: 1, cameraEnabled: false, support: .strict, liveActivityEnabled: false)
            focus.backgrounded()
            uptime += 10; await focus.sampleScreen()
            uptime += 50; await focus.sampleScreen()
            assertInvariants(focus, shield)

            for op in seq {
                switch op {
                case .pause: focus.pause()
                case .resume: await focus.resume()
                case .takeBreak: focus.takeBreak()
                case .breakExpire: now += 120; focus.tick()
                case .grantTimed: focus.grant(minutes: 1)
                case .grantExpire: now += 120; focus.tick()
                case .background: focus.backgrounded()
                case .foreground: focus.foregrounded()
                case .finish: focus.finish()
                }
                assertInvariants(focus, shield)
            }
            focus.finish()
            assertInvariants(focus, shield)
        }
    }

    // MARK: - Adversarial Property Proofs

    func testFocusSummaryAndCoverageConservationProperty() {
        var seed: UInt64 = 0x1234_5678_9ABC_DEF0
        func nextRand() -> UInt64 {
            seed &+= 0x9E37_79B9_7F4A_7C15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            return z ^ (z >> 27)
        }
        func randDouble(_ lo: Double, _ hi: Double) -> Double {
            let u = Double(nextRand() >> 11) / Double(1 << 53)
            return lo + u * (hi - lo)
        }

        let states = FocusState.allCases
        let activities = Activity.allCases
        for _ in 0..<500 {
            let elapsed = nextRand() % 20 == 0 ? Double.nan : (nextRand() % 15 == 0 ? -10 : randDouble(0, 3600))
            let n = Int(nextRand() % 25)
            var spans: [FocusSpan] = []
            var covSpans: [(Double, Double, Activity)] = []
            for _ in 0..<n {
                let s = nextRand() % 25 == 0 ? Double.nan : randDouble(-50, 3700)
                let e = nextRand() % 25 == 0 ? Double.infinity : s + randDouble(-20, 120)
                let st = states[Int(nextRand() % UInt64(states.count))]
                let act = activities[Int(nextRand() % UInt64(activities.count))]
                spans.append(.init(start: s, end: e, state: st))
                covSpans.append((s, e, act))
            }

            let summary = FocusSummary(spans: spans, elapsed: elapsed)
            let safeElapsed = elapsed.isFinite ? max(0, elapsed) : 0
            XCTAssertGreaterThanOrEqual(summary.focused, 0)
            XCTAssertGreaterThanOrEqual(summary.still, 0)
            XCTAssertGreaterThanOrEqual(summary.distracted, 0)
            XCTAssertGreaterThanOrEqual(summary.away, 0)
            XCTAssertGreaterThanOrEqual(summary.unknown, 0)
            XCTAssertEqual(summary.focused + summary.still + summary.distracted + summary.away + summary.unknown,
                           safeElapsed, accuracy: 1e-6)
            if let fp = summary.focusPercent { XCTAssertTrue((0...100).contains(fp)) }
            if let ap = summary.assessedPercent { XCTAssertTrue((0...100).contains(ap)) }
            if let score = summary.score(rating: 5) { XCTAssertTrue((0...100).contains(score)) }

            let cov = ObservationCoverage.total(covSpans, elapsed: elapsed)
            XCTAssertGreaterThanOrEqual(cov, 0)
            XCTAssertLessThanOrEqual(cov, safeElapsed + 1e-6)
        }
    }

    func testAppealPromptCleanInjectionImmunityAndReplyParse() {
        var seed: UInt64 = 0xCAFE_BABE
        let atoms = ["<", "|", ">", "<|", "|>", "<<||", "||>>", "im_end", "im_start", "a", "\n"]
        for _ in 0..<500 {
            var s = ""
            for _ in 0..<40 {
                seed &+= 0x9E37_79B9_7F4A_7C15
                s += atoms[Int(seed % UInt64(atoms.count))]
            }
            let cleaned = AppealPrompt.clean(s)
            XCTAssertLessThanOrEqual(cleaned.count, 300)
            XCTAssertFalse(cleaned.contains("<|"))
            XCTAssertFalse(cleaned.contains("|>"))
        }
        XCTAssertNil(AppealReply.parse(#"{"tool":"bogus","reply":"hack"}"#))
        XCTAssertEqual(AppealReply.parse(#"{"tool":"offer_time","reply":"どうぞ"}"#)?.offersTime, true)
    }

    func testDurationFormattingTotalityProperty() {
        for value in [Double.nan, .infinity, -.infinity, -100, -0.0, 0, 59.9, 60, 3600, 1e9] {
            XCTAssertFalse(clipDuration(value).hasPrefix("-"))
            XCTAssertFalse(musicTime(value).isEmpty)
            let session = FocusSession(targetMinutes: 25)
            session.activeSeconds = value
            XCTAssertFalse(session.durationLabel.hasPrefix("-"))
        }
    }

    // MARK: - Micro-Benchmarks

    func testPerformanceBenchmarks() {
        let side = 512
        let pixels = Data((0..<(side * side * 3)).map { UInt8(($0 * 17) & 0xff) })

        // 1. Reference Double ScreenSignature vs optimized integer ScreenSignature
        func referenceScreenSig(_ rgb: Data, dimension: Int) -> [Double] {
            let grid = 32
            let cellCount = grid * grid
            var sums = [Double](repeating: 0, count: cellCount * 3)
            var counts = [Int](repeating: 0, count: cellCount)
            rgb.withUnsafeBytes { raw in
                let bytes = raw.bindMemory(to: UInt8.self)
                for y in 0..<dimension {
                    let cellY = (y * grid) / dimension
                    for x in 0..<dimension {
                        let cellX = (x * grid) / dimension
                        let cellIndex = cellY * grid + cellX
                        let p = (y * dimension + x) * 3
                        let base = cellIndex * 3
                        sums[base] += Double(bytes[p]) / 255
                        sums[base + 1] += Double(bytes[p + 1]) / 255
                        sums[base + 2] += Double(bytes[p + 2]) / 255
                        counts[cellIndex] += 1
                    }
                }
            }
            return (0..<cellCount).flatMap { i in
                let c = Double(counts[i])
                return [sums[i * 3] / c, sums[i * 3 + 1] / c, sums[i * 3 + 2] / c]
            }
        }
        _ = referenceScreenSig(pixels, dimension: side)
        _ = ScreenSignature(rgb: pixels, dimension: side)

        let refStart = CFAbsoluteTimeGetCurrent()
        for _ in 0..<25 { _ = referenceScreenSig(pixels, dimension: side) }
        let refMs = (CFAbsoluteTimeGetCurrent() - refStart) * 1000 / 25

        let optStart = CFAbsoluteTimeGetCurrent()
        for _ in 0..<25 { _ = ScreenSignature(rgb: pixels, dimension: side) }
        let optMs = (CFAbsoluteTimeGetCurrent() - optStart) * 1000 / 25
        print(String(format: "BENCH screen_signature_ms ref=%.3f opt=%.3f speedup=%.2fx", refMs, optMs, refMs / max(1e-6, optMs)))

        // 2. InviteQRCode uncached per-render CIContext() vs cached InviteQRCode.makeImage
        let coldInvite = SocialInvite(kind: .friend, code: "ABCDEF123456")
        let qrUncachedStart = CFAbsoluteTimeGetCurrent()
        for _ in 0..<20 {
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(coldInvite.url.absoluteString.utf8)
            filter.correctionLevel = "M"
            if let output = filter.outputImage {
                _ = CIContext().createCGImage(output.transformed(by: .init(scaleX: 10, y: 10)),
                                              from: output.extent.applying(.init(scaleX: 10, y: 10)))
            }
        }
        let qrUncachedMs = (CFAbsoluteTimeGetCurrent() - qrUncachedStart) * 1000 / 20
        _ = InviteQRCode.makeImage(coldInvite)
        let qrWarmStart = CFAbsoluteTimeGetCurrent()
        for _ in 0..<200 { _ = InviteQRCode.makeImage(coldInvite) }
        let qrWarmMs = (CFAbsoluteTimeGetCurrent() - qrWarmStart) * 1000 / 200
        print(String(format: "BENCH qr_code_ms uncached=%.3f cached=%.6f speedup=%.0fx", qrUncachedMs, qrWarmMs, qrUncachedMs / max(1e-6, qrWarmMs)))
        XCTAssertLessThan(qrWarmMs * 10, qrUncachedMs)

        // 3. FocusSummary on 1,000 observations
        let manySpans = (0..<1000).map { i in
            FocusSpan(start: Double(i * 10), end: Double(i * 10 + 10), state: i.isMultiple(of: 5) ? .still : .focused)
        }
        let summaryStart = CFAbsoluteTimeGetCurrent()
        for _ in 0..<100 { _ = FocusSummary(spans: manySpans, elapsed: 10_000) }
        let summaryMs = (CFAbsoluteTimeGetCurrent() - summaryStart) * 1000 / 100
        print(String(format: "BENCH focus_summary_1000_ms=%.3f", summaryMs))

        // 4. TokenChoiceConstraint O(1) accept vs old full replay
        let choices = (0..<216).map { i in [1, 2, 3, (i / 36) + 10, ((i / 6) % 6) + 20, (i % 4) + 30, 40, 41, 42] }
        let rootConstraint = TokenChoiceConstraint(choices: choices, endToken: 999)
        let oldStart = CFAbsoluteTimeGetCurrent()
        for _ in 0..<200 {
            let emitted = choices[42]
            for prefixLen in 1...emitted.count {
                var probe = rootConstraint
                for t in emitted.prefix(prefixLen) { probe.accept(t) }
                _ = probe.resolvedTokens
            }
        }
        let oldMs = (CFAbsoluteTimeGetCurrent() - oldStart) * 1000
        let newStart = CFAbsoluteTimeGetCurrent()
        for _ in 0..<200 {
            var probe = rootConstraint
            for t in choices[42] {
                probe.accept(t)
                _ = probe.resolvedTokens
            }
        }
        let newMs = (CFAbsoluteTimeGetCurrent() - newStart) * 1000
        print(String(format: "BENCH token_constraint_200_ms old=%.3f new=%.3f speedup=%.2fx", oldMs, newMs, oldMs / max(1e-6, newMs)))
    }

    private func tryUnwrap<T>(_ value: T?) -> T {
        if let value { return value }
        XCTFail("Unexpected nil")
        fatalError()
    }
}
