#if DEBUG
import AVFoundation
import CoreImage
import Foundation
import SwiftData
import SwiftUI
import UIKit

@Observable @MainActor final class DemoMode {
    static let shared = DemoMode()

    static let enabledKey = "folog.debugDemoEnabled"
    private static let savedDailyGoalKey = "folog.debugDemo.savedDailyGoal"
    private static let savedWeeklyGoalKey = "folog.debugDemo.savedWeeklyGoal"
    private static let savedOnboardedKey = "folog.debugDemo.savedOnboarded"
    private static let savedHasBackupKey = "folog.debugDemo.hasBackup"
    private static let seedVersionKey = "folog.debugDemo.seedVersion"
    private static let currentSeedVersion = 1

    static let demoAccountID = UUID(uuidString: "DE000000-0000-4000-8000-000000000001")!
    static let demoProfileName = "Itaru"

    var enabled: Bool
    var revision = UUID()
    var preparing = false
    private(set) var containerResult: Result<ModelContainer, Error>

    var isActive: Bool {
        guard !LaunchFlags.isUITesting, !LaunchFlags.isDesignPreview else { return false }
        return enabled
    }

    static var isDefaultEnabledAtBoot: Bool {
        guard !LaunchFlags.isUITesting, !LaunchFlags.isDesignPreview else { return false }
        if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: enabledKey)
    }

    static var storeDirectory: URL {
        let url = URL.applicationSupportDirectory.appending(path: "FoLogDemo", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var storeURL: URL {
        storeDirectory.appending(path: "demo.store")
    }

    static var clipsDirectory: URL {
        let url = storeDirectory.appending(path: "Clips", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private init() {
        let bootEnabled = Self.isDefaultEnabledAtBoot
        enabled = bootEnabled
        if bootEnabled {
            Self.applyDemoDefaultsIfNeeded()
        }
        containerResult = Self.makeContainer(demo: bootEnabled)
    }

    private static func makeContainer(demo: Bool) -> Result<ModelContainer, Error> {
        if demo {
            return Result {
                let config = ModelConfiguration(url: storeURL)
                return try ModelContainer(for: FocusSession.self, DeskObservation.self, FocusSchedule.self, ShareJob.self, configurations: config)
            }
        }
        return FoLogStore.productionContainer
    }

    private static func applyDemoDefaultsIfNeeded() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: enabledKey) == nil {
            defaults.set(true, forKey: enabledKey)
        }
        if !defaults.bool(forKey: savedHasBackupKey) {
            defaults.set(defaults.integer(forKey: "dailyGoal"), forKey: savedDailyGoalKey)
            defaults.set(defaults.integer(forKey: "weeklyGoal"), forKey: savedWeeklyGoalKey)
            defaults.set(defaults.bool(forKey: "onboarded"), forKey: savedOnboardedKey)
            defaults.set(true, forKey: savedHasBackupKey)
        }
        defaults.set(60, forKey: "dailyGoal")
        defaults.set(600, forKey: "weeklyGoal")
        defaults.set(true, forKey: "onboarded")
    }

    private static func restoreProductionDefaults() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: savedHasBackupKey) else { return }
        let savedDaily = defaults.integer(forKey: savedDailyGoalKey)
        let savedWeekly = defaults.integer(forKey: savedWeeklyGoalKey)
        defaults.set(savedDaily > 0 ? savedDaily : 60, forKey: "dailyGoal")
        defaults.set(savedWeekly > 0 ? savedWeekly : 300, forKey: "weeklyGoal")
        defaults.set(defaults.bool(forKey: savedOnboardedKey), forKey: "onboarded")
        defaults.removeObject(forKey: savedHasBackupKey)
    }

    func setEnabled(_ next: Bool, social: SocialService) {
        guard !LaunchFlags.isUITesting, !LaunchFlags.isDesignPreview, next != enabled else { return }
        enabled = next
        UserDefaults.standard.set(next, forKey: Self.enabledKey)
        if next {
            Self.applyDemoDefaultsIfNeeded()
            containerResult = Self.makeContainer(demo: true)
            social.activateDemoMode()
            Task { await ensureSeededIfNeeded() }
        } else {
            Self.restoreProductionDefaults()
            social.deactivateDemoMode()
            containerResult = Self.makeContainer(demo: false)
        }
        revision = UUID()
    }

    func ensureSeededIfNeeded() async {
        guard isActive, case .success(let container) = containerResult else { return }
        let context = container.mainContext
        let count = (try? context.fetchCount(FetchDescriptor<FocusSession>())) ?? 0
        let seededVersion = UserDefaults.standard.integer(forKey: Self.seedVersionKey)
        guard count == 0 || seededVersion != Self.currentSeedVersion else { return }
        await seed(in: context)
    }

    func resetData(social: SocialService) async {
        guard isActive else { return }
        preparing = true
        defer { preparing = false }
        if case .success(let container) = containerResult {
            let context = container.mainContext
            await seed(in: context, wipeExisting: true)
        }
        social.resetDemoSocial()
        revision = UUID()
    }

    private func seed(in context: ModelContext, wipeExisting: Bool = false) async {
        preparing = true
        defer { preparing = false }
        if wipeExisting {
            if let existing = try? context.fetch(FetchDescriptor<FocusSession>()) {
                existing.forEach { context.delete($0) }
            }
            if let existing = try? context.fetch(FetchDescriptor<FocusSchedule>()) {
                existing.forEach { context.delete($0) }
            }
            if let existing = try? context.fetch(FetchDescriptor<ShareJob>()) {
                existing.forEach { context.delete($0) }
            }
            try? context.save()
        } else {
            let existingCount = (try? context.fetchCount(FetchDescriptor<FocusSession>())) ?? 0
            if existingCount > 0 {
                UserDefaults.standard.set(Self.currentSeedVersion, forKey: Self.seedVersionKey)
                return
            }
        }

        let clipAssets = await DemoClipLibrary.ensureAssets()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)

        struct SessionPlan {
            let dayOffset: Int
            let hour: Int
            let minute: Int
            let minutes: Int
            let subject: Subject
            let rating: Int
            let focusRatio: Double
            let stillRatio: Double
            let awayRatio: Double
            let clipKey: String?
            let liked: Bool
            let shared: Bool
            let dayLiked: Bool
        }

        // 21 days of rich usage: 90 min today (goal 60 met), 620 min last 7 days (goal 600 met), ~18.5 hours total.
        let plans: [SessionPlan] = [
            // Today (90 min total, 3 clips)
            .init(dayOffset: 0, hour: 7, minute: 35, minutes: 25, subject: .english, rating: 5, focusRatio: 0.88, stillRatio: 0.06, awayRatio: 0.02, clipKey: "desk-warm", liked: true, shared: true, dayLiked: true),
            .init(dayOffset: 0, hour: 16, minute: 20, minutes: 40, subject: .math, rating: 4, focusRatio: 0.80, stillRatio: 0.10, awayRatio: 0.04, clipKey: "desk-cool", liked: false, shared: true, dayLiked: false),
            .init(dayOffset: 0, hour: 19, minute: 45, minutes: 25, subject: .programming, rating: 5, focusRatio: 0.90, stillRatio: 0.05, awayRatio: 0.01, clipKey: "desk-night", liked: true, shared: false, dayLiked: false),

            // Yesterday (120 min total)
            .init(dayOffset: -1, hour: 8, minute: 10, minutes: 25, subject: .english, rating: 4, focusRatio: 0.82, stillRatio: 0.08, awayRatio: 0.04, clipKey: "desk-mint", liked: false, shared: true, dayLiked: true),
            .init(dayOffset: -1, hour: 17, minute: 0, minutes: 45, subject: .math, rating: 5, focusRatio: 0.86, stillRatio: 0.07, awayRatio: 0.03, clipKey: "desk-sunset", liked: true, shared: true, dayLiked: false),
            .init(dayOffset: -1, hour: 21, minute: 15, minutes: 50, subject: .programming, rating: 5, focusRatio: 0.91, stillRatio: 0.04, awayRatio: 0.02, clipKey: "desk-night", liked: true, shared: false, dayLiked: false),

            // 2 days ago (95 min)
            .init(dayOffset: -2, hour: 10, minute: 30, minutes: 45, subject: .science, rating: 4, focusRatio: 0.78, stillRatio: 0.12, awayRatio: 0.05, clipKey: "desk-mint", liked: false, shared: false, dayLiked: false),
            .init(dayOffset: -2, hour: 15, minute: 0, minutes: 50, subject: .creative, rating: 5, focusRatio: 0.85, stillRatio: 0.08, awayRatio: 0.03, clipKey: "desk-sunset", liked: true, shared: false, dayLiked: false),

            // 3 days ago (65 min)
            .init(dayOffset: -3, hour: 18, minute: 15, minutes: 40, subject: .math, rating: 3, focusRatio: 0.69, stillRatio: 0.15, awayRatio: 0.09, clipKey: "desk-cool", liked: false, shared: false, dayLiked: false),
            .init(dayOffset: -3, hour: 20, minute: 30, minutes: 25, subject: .english, rating: 4, focusRatio: 0.80, stillRatio: 0.10, awayRatio: 0.04, clipKey: "desk-warm", liked: false, shared: false, dayLiked: false),

            // 4 days ago (110 min)
            .init(dayOffset: -4, hour: 16, minute: 45, minutes: 50, subject: .math, rating: 5, focusRatio: 0.87, stillRatio: 0.07, awayRatio: 0.02, clipKey: "desk-cool", liked: true, shared: false, dayLiked: true),
            .init(dayOffset: -4, hour: 19, minute: 30, minutes: 25, subject: .japanese, rating: 4, focusRatio: 0.76, stillRatio: 0.13, awayRatio: 0.05, clipKey: "desk-warm", liked: false, shared: false, dayLiked: false),
            .init(dayOffset: -4, hour: 21, minute: 0, minutes: 35, subject: .programming, rating: 4, focusRatio: 0.84, stillRatio: 0.09, awayRatio: 0.03, clipKey: "desk-night", liked: false, shared: false, dayLiked: false),

            // 5 days ago (55 min)
            .init(dayOffset: -5, hour: 17, minute: 30, minutes: 30, subject: .social, rating: 4, focusRatio: 0.75, stillRatio: 0.14, awayRatio: 0.05, clipKey: "desk-sunset", liked: false, shared: false, dayLiked: false),
            .init(dayOffset: -5, hour: 20, minute: 10, minutes: 25, subject: .english, rating: 3, focusRatio: 0.72, stillRatio: 0.14, awayRatio: 0.07, clipKey: nil, liked: false, shared: false, dayLiked: false),

            // 6 days ago (85 min)
            .init(dayOffset: -6, hour: 16, minute: 10, minutes: 35, subject: .science, rating: 4, focusRatio: 0.81, stillRatio: 0.09, awayRatio: 0.04, clipKey: "desk-mint", liked: false, shared: false, dayLiked: false),
            .init(dayOffset: -6, hour: 19, minute: 20, minutes: 50, subject: .math, rating: 5, focusRatio: 0.89, stillRatio: 0.06, awayRatio: 0.02, clipKey: "desk-cool", liked: true, shared: false, dayLiked: false),

            // Older history (days -8 to -20)
            .init(dayOffset: -8, hour: 18, minute: 0, minutes: 50, subject: .programming, rating: 5, focusRatio: 0.90, stillRatio: 0.05, awayRatio: 0.02, clipKey: "desk-night", liked: true, shared: false, dayLiked: false),
            .init(dayOffset: -9, hour: 17, minute: 15, minutes: 40, subject: .english, rating: 4, focusRatio: 0.80, stillRatio: 0.11, awayRatio: 0.04, clipKey: "desk-warm", liked: false, shared: false, dayLiked: false),
            .init(dayOffset: -10, hour: 19, minute: 0, minutes: 45, subject: .math, rating: 4, focusRatio: 0.83, stillRatio: 0.09, awayRatio: 0.03, clipKey: nil, liked: false, shared: false, dayLiked: false),
            .init(dayOffset: -11, hour: 16, minute: 30, minutes: 50, subject: .science, rating: 5, focusRatio: 0.86, stillRatio: 0.08, awayRatio: 0.03, clipKey: "desk-mint", liked: false, shared: false, dayLiked: false),
            .init(dayOffset: -12, hour: 20, minute: 0, minutes: 35, subject: .japanese, rating: 4, focusRatio: 0.77, stillRatio: 0.12, awayRatio: 0.05, clipKey: nil, liked: false, shared: false, dayLiked: false),
            .init(dayOffset: -14, hour: 11, minute: 0, minutes: 60, subject: .creative, rating: 5, focusRatio: 0.88, stillRatio: 0.06, awayRatio: 0.02, clipKey: "desk-sunset", liked: true, shared: false, dayLiked: true),
            .init(dayOffset: -16, hour: 17, minute: 45, minutes: 45, subject: .math, rating: 4, focusRatio: 0.79, stillRatio: 0.11, awayRatio: 0.04, clipKey: nil, liked: false, shared: false, dayLiked: false),
            .init(dayOffset: -18, hour: 19, minute: 30, minutes: 50, subject: .programming, rating: 5, focusRatio: 0.88, stillRatio: 0.07, awayRatio: 0.02, clipKey: nil, liked: false, shared: false, dayLiked: false),
            .init(dayOffset: -20, hour: 15, minute: 20, minutes: 40, subject: .english, rating: 4, focusRatio: 0.81, stillRatio: 0.10, awayRatio: 0.04, clipKey: nil, liked: false, shared: false, dayLiked: false),
        ]

        let now = Date.now
        for plan in plans {
            guard let baseDay = calendar.date(byAdding: .day, value: plan.dayOffset, to: today),
                  var start = calendar.date(bySettingHour: plan.hour, minute: plan.minute, second: 0, of: baseDay) else { continue }
            if plan.dayOffset == 0 && start.addingTimeInterval(Double(plan.minutes * 60)) > now {
                start = max(today.addingTimeInterval(1800), now.addingTimeInterval(-Double(plan.minutes * 60 + 600)))
            }
            let session = FocusSession(targetMinutes: plan.minutes, breakMinutes: 5, subject: plan.subject)
            session.startedAt = start
            session.activeSeconds = Double(plan.minutes * 60)
            session.endedAt = start.addingTimeInterval(session.activeSeconds)
            session.state = "finished"
            session.selfRating = plan.rating
            session.clipLiked = plan.liked
            session.dayClipLiked = plan.dayLiked
            session.shared = plan.shared
            if plan.shared {
                session.shareOwnerIDs = [Self.demoAccountID]
            }
            if let key = plan.clipKey, let asset = clipAssets[key] {
                let uniqueVideo = "\(session.id.uuidString).mp4"
                let uniqueThumb = "\(session.id.uuidString).jpg"
                let dir = DemoMode.clipsDirectory
                let srcVideo = dir.appending(path: asset.video)
                let srcThumb = dir.appending(path: asset.thumbnail)
                let dstVideo = dir.appending(path: uniqueVideo)
                let dstThumb = dir.appending(path: uniqueThumb)
                let linkedVideo = (try? FileManager.default.linkItem(at: srcVideo, to: dstVideo)) != nil
                let linkedThumb = (try? FileManager.default.linkItem(at: srcThumb, to: dstThumb)) != nil
                if linkedVideo && linkedThumb {
                    session.videoFile = uniqueVideo
                    session.thumbnailFile = uniqueThumb
                } else {
                    session.videoFile = asset.video
                    session.thumbnailFile = asset.thumbnail
                }
                session.videoSeconds = asset.duration
                session.clipState = "ready"
            }

            let intervals = max(6, plan.minutes * 3) // 20-second spans keeps DB light while preserving rich timelines.
            let stepSeconds = session.activeSeconds / Double(intervals)
            let focusedEnd = Int((Double(intervals) * plan.focusRatio).rounded())
            let stillCount = max(1, Int((Double(intervals) * plan.stillRatio).rounded()))
            let awayCount = max(0, Int((Double(intervals) * plan.awayRatio).rounded()))

            let firstBreak = intervals / 3
            let secondBreak = (intervals * 2) / 3
            let awaySlot = intervals / 2

            var remainingStill = stillCount
            var remainingAway = awayCount
            var remainingUnknown = max(0, intervals - focusedEnd - stillCount - awayCount)

            for index in 0..<intervals {
                let offset = Double(index) * stepSeconds
                let state: FocusState
                let reason: FocusReason
                let activity: Activity

                if remainingAway > 0, (index >= awaySlot && index < awaySlot + max(1, awayCount)) {
                    state = index % 2 == 0 ? .away : .distracted
                    reason = state == .away ? .absent : .distraction
                    activity = state == .away ? .away : .other
                    remainingAway -= 1
                } else if remainingStill > 0, (index >= firstBreak && index < firstBreak + max(1, (stillCount + 1) / 2)) || (index >= secondBreak && index < secondBreak + max(1, stillCount / 2)) {
                    state = .still
                    reason = .lowMotion
                    activity = plan.subject == .programming ? .work : .study
                    remainingStill -= 1
                } else if remainingUnknown > 0, index % max(4, intervals / max(1, remainingUnknown)) == 0 {
                    state = .unknown
                    reason = .unclear
                    activity = .unknown
                    remainingUnknown -= 1
                } else {
                    state = .focused
                    reason = .engaged
                    activity = plan.subject == .programming ? .work : (plan.subject == .japanese ? .reading : .study)
                }

                let observation = DeskObservation(offset: offset, result: .init(activity: activity, subject: plan.subject, cue: state == .focused ? .engaged : state == .away ? .absent : state == .distracted ? .distracted : .unclear))
                observation.takenAt = start.addingTimeInterval(offset)
                observation.coveredUntil = offset + stepSeconds
                observation.focusStateRaw = state.rawValue
                observation.focusReasonRaw = reason.rawValue
                session.observations.append(observation)
            }
            context.insert(session)
        }

        let scheduleSpecs: [(String, Int, Int, [Int], Int, Subject, Bool)] = [
            (String(localized: "Morning study"), 7, 30, [2, 4, 6], 25, .english, true),
            (String(localized: "After school"), 17, 0, [2, 3, 4, 5, 6], 40, .math, true),
            (String(localized: "Night coding"), 20, 30, [3, 5, 7], 50, .programming, true),
            (String(localized: "Weekend review"), 10, 0, [1, 7], 45, .unknown, false),
        ]
        for (title, hour, minute, days, duration, subject, enabled) in scheduleSpecs {
            let schedule = FocusSchedule(title: title, hour: hour, minute: minute, weekdays: days, durationMinutes: duration, subject: subject)
            schedule.enabled = enabled
            context.insert(schedule)
        }

        try? context.save()
        UserDefaults.standard.set(Self.currentSeedVersion, forKey: Self.seedVersionKey)
    }
}

struct DemoSocialState {
    struct FriendSlot {
        let profile: FriendProfile
        let cycle: [SharedActivity?]
    }

    let friends: [FriendSlot]
    let groups: [FriendGroup]
    let groupMemberIDs: [UUID: [UUID]]
    let groupInvitations: [GroupInvitation]
    let cards: [FriendCard]
    let ownReactions: [UUID: CardReaction]
    let ownSharedCards: [SharedCard]

    static func makeInitial() -> DemoSocialState {
        let aoID = UUID(uuidString: "DE100000-0000-4000-8000-000000000001")!
        let haruID = UUID(uuidString: "DE100000-0000-4000-8000-000000000002")!
        let rikuID = UUID(uuidString: "DE100000-0000-4000-8000-000000000003")!
        let meiID = UUID(uuidString: "DE100000-0000-4000-8000-000000000004")!
        let soraID = UUID(uuidString: "DE100000-0000-4000-8000-000000000005")!
        let yuiID = UUID(uuidString: "DE100000-0000-4000-8000-000000000006")!
        let renID = UUID(uuidString: "DE100000-0000-4000-8000-000000000007")!

        let friends: [FriendSlot] = [
            .init(profile: FriendProfile(id: aoID, display_name: String(localized: "Ao"), avatar: 0, focusing: true, activity: .study),
                  cycle: [.study, .reading, .study, .resting, .study]),
            .init(profile: FriendProfile(id: haruID, display_name: String(localized: "Haru"), avatar: 3, focusing: true, activity: .reading),
                  cycle: [.reading, .study, .resting, .study, .reading]),
            .init(profile: FriendProfile(id: meiID, display_name: String(localized: "Mei"), avatar: 1, focusing: true, activity: .work),
                  cycle: [.work, .work, .resting, .other, .work]),
            .init(profile: FriendProfile(id: soraID, display_name: String(localized: "Sora"), avatar: 0, focusing: true, activity: .focusing),
                  cycle: [.focusing, .study, .study, nil, .focusing]),
            .init(profile: FriendProfile(id: rikuID, display_name: String(localized: "Riku"), avatar: 2, focusing: true, activity: .resting),
                  cycle: [.resting, .study, .away, .study, nil]),
            .init(profile: FriendProfile(id: yuiID, display_name: String(localized: "Yui"), avatar: 1, focusing: false, activity: nil),
                  cycle: [nil, .reading, .study, .reading, nil]),
            .init(profile: FriendProfile(id: renID, display_name: String(localized: "Ren"), avatar: 2, focusing: false, activity: nil),
                  cycle: [nil, nil, .work, .focusing, .study]),
        ]

        let crewID = UUID(uuidString: "DE200000-0000-4000-8000-000000000001")!
        let sprintID = UUID(uuidString: "DE200000-0000-4000-8000-000000000002")!
        let codersID = UUID(uuidString: "DE200000-0000-4000-8000-000000000003")!
        let inviteGroupID = UUID(uuidString: "DE200000-0000-4000-8000-000000000004")!

        let groups = [
            FriendGroup(id: crewID, name: String(localized: "After-School Crew"), emoji: "🌱", owner_id: aoID, member_count: 5),
            FriendGroup(id: sprintID, name: String(localized: "Exam Sprint"), emoji: "📚", owner_id: DemoMode.demoAccountID, member_count: 6),
            FriendGroup(id: codersID, name: String(localized: "Night Coders"), emoji: "💻", owner_id: meiID, member_count: 4),
        ]
        let groupMemberIDs: [UUID: [UUID]] = [
            crewID: [DemoMode.demoAccountID, aoID, haruID, rikuID, yuiID],
            sprintID: [DemoMode.demoAccountID, aoID, haruID, soraID, meiID, renID],
            codersID: [DemoMode.demoAccountID, meiID, soraID, renID],
            inviteGroupID: [aoID, haruID, DemoMode.demoAccountID],
        ]

        let groupInvitations = [
            GroupInvitation(group_id: inviteGroupID, name: String(localized: "Morning Club"), emoji: "☀️",
                            invited_by: aoID, inviter_name: String(localized: "Ao"), inviter_avatar: 0, member_count: 2)
        ]

        let now = Date.now
        let c1 = UUID(uuidString: "DE300000-0000-4000-8000-000000000001")!
        let c2 = UUID(uuidString: "DE300000-0000-4000-8000-000000000002")!
        let c3 = UUID(uuidString: "DE300000-0000-4000-8000-000000000003")!
        let c4 = UUID(uuidString: "DE300000-0000-4000-8000-000000000004")!
        let c5 = UUID(uuidString: "DE300000-0000-4000-8000-000000000005")!
        let c6 = UUID(uuidString: "DE300000-0000-4000-8000-000000000006")!
        let c7 = UUID(uuidString: "DE300000-0000-4000-8000-000000000007")!
        let c8 = UUID(uuidString: "DE300000-0000-4000-8000-000000000008")!

        let cards: [FriendCard] = [
            FriendCard(id: c1, user_id: aoID, display_name: String(localized: "Ao"), avatar: 0, duration_seconds: 1500, subject: "english", completed_at: now.addingTimeInterval(-720), reactions: 5),
            FriendCard(id: c2, user_id: haruID, display_name: String(localized: "Haru"), avatar: 3, duration_seconds: 3000, subject: "math", completed_at: now.addingTimeInterval(-2880), reactions: 7),
            FriendCard(id: c3, user_id: meiID, display_name: String(localized: "Mei"), avatar: 1, duration_seconds: 2700, subject: "programming", completed_at: now.addingTimeInterval(-6400), reactions: 4),
            FriendCard(id: c4, user_id: soraID, display_name: String(localized: "Sora"), avatar: 0, duration_seconds: 2400, subject: "science", completed_at: now.addingTimeInterval(-14400), reactions: 3),
            FriendCard(id: c5, user_id: rikuID, display_name: String(localized: "Riku"), avatar: 2, duration_seconds: 1800, subject: "japanese", completed_at: now.addingTimeInterval(-28800), reactions: 2),
            FriendCard(id: c6, user_id: yuiID, display_name: String(localized: "Yui"), avatar: 1, duration_seconds: 3600, subject: "creative", completed_at: now.addingTimeInterval(-82000), reactions: 8),
            FriendCard(id: c7, user_id: renID, display_name: String(localized: "Ren"), avatar: 2, duration_seconds: 1500, subject: "social", completed_at: now.addingTimeInterval(-118000), reactions: 1),
            FriendCard(id: c8, user_id: aoID, display_name: String(localized: "Ao"), avatar: 0, duration_seconds: 2400, subject: "math", completed_at: now.addingTimeInterval(-172000), reactions: 6),
        ]

        let ownReactions: [UUID: CardReaction] = [
            c1: .heart,
            c2: .applause,
            c6: .sparkle,
        ]

        let ownSharedCards: [SharedCard] = [
            SharedCard(id: UUID(uuidString: "DE400000-0000-4000-8000-000000000001")!, user_id: DemoMode.demoAccountID, duration_seconds: 1500, subject: "english", completed_at: now.addingTimeInterval(-3600 * 5)),
            SharedCard(id: UUID(uuidString: "DE400000-0000-4000-8000-000000000002")!, user_id: DemoMode.demoAccountID, duration_seconds: 2400, subject: "math", completed_at: now.addingTimeInterval(-3600 * 2)),
            SharedCard(id: UUID(uuidString: "DE400000-0000-4000-8000-000000000003")!, user_id: DemoMode.demoAccountID, duration_seconds: 1500, subject: "english", completed_at: now.addingTimeInterval(-86400 - 3600 * 6)),
            SharedCard(id: UUID(uuidString: "DE400000-0000-4000-8000-000000000004")!, user_id: DemoMode.demoAccountID, duration_seconds: 2700, subject: "math", completed_at: now.addingTimeInterval(-86400 - 3600 * 2)),
        ]

        return DemoSocialState(friends: friends, groups: groups, groupMemberIDs: groupMemberIDs,
                               groupInvitations: groupInvitations, cards: cards,
                               ownReactions: ownReactions, ownSharedCards: ownSharedCards)
    }

    func friends(at tick: Int) -> [FriendProfile] {
        friends.enumerated().map { index, slot in
            var profile = slot.profile
            let step = (tick + index) % slot.cycle.count
            let nextActivity = slot.cycle[step]
            profile.activity = nextActivity
            profile.focusing = nextActivity != nil
            return profile
        }
    }
}

private struct DemoClipAsset {
    let video: String
    let thumbnail: String
    let duration: Double
}

@MainActor private enum DemoClipLibrary {
    private struct Variant {
        let key: String
        let temperature: CGFloat
        let saturation: CGFloat
        let exposure: CGFloat
        let hue: CGFloat
    }

    private static let variants: [Variant] = [
        .init(key: "desk-warm", temperature: 7200, saturation: 1.08, exposure: 0.08, hue: 0.0),
        .init(key: "desk-cool", temperature: 5200, saturation: 0.96, exposure: 0.02, hue: -0.05),
        .init(key: "desk-night", temperature: 4400, saturation: 1.12, exposure: -0.35, hue: 0.06),
        .init(key: "desk-mint", temperature: 5900, saturation: 1.04, exposure: 0.14, hue: 0.18),
        .init(key: "desk-sunset", temperature: 8400, saturation: 1.18, exposure: 0.04, hue: -0.10),
    ]

    static func ensureAssets() async -> [String: DemoClipAsset] {
        let dir = DemoMode.clipsDirectory
        let baseCG = UIImage(named: "ClipPreview")?.cgImage
        let ciContext = CIContext(options: [.cacheIntermediates: false])
        var assets: [String: DemoClipAsset] = [:]

        for variant in variants {
            let videoName = "demo-\(variant.key).mp4"
            let thumbName = "demo-\(variant.key).jpg"
            let videoURL = dir.appending(path: videoName)
            let thumbURL = dir.appending(path: thumbName)

            if FileManager.default.fileExists(atPath: videoURL.path),
               FileManager.default.fileExists(atPath: thumbURL.path) {
                assets[variant.key] = .init(video: videoName, thumbnail: thumbName, duration: 4.0)
                continue
            }

            guard let baseCG else { continue }
            let styled = styleImage(CIImage(cgImage: baseCG), variant: variant)
            if await writeClip(styled, to: videoURL, thumbURL: thumbURL, context: ciContext) {
                assets[variant.key] = .init(video: videoName, thumbnail: thumbName, duration: 4.0)
            }
        }
        return assets
    }

    private static func styleImage(_ image: CIImage, variant: Variant) -> CIImage {
        var result = image
        if let temp = CIFilter(name: "CITemperatureAndTint") {
            temp.setValue(result, forKey: kCIInputImageKey)
            temp.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
            temp.setValue(CIVector(x: variant.temperature, y: 0), forKey: "inputTargetNeutral")
            if let output = temp.outputImage { result = output }
        }
        if let color = CIFilter(name: "CIColorControls") {
            color.setValue(result, forKey: kCIInputImageKey)
            color.setValue(variant.saturation, forKey: kCIInputSaturationKey)
            color.setValue(1.04, forKey: kCIInputContrastKey)
            if let output = color.outputImage { result = output }
        }
        if let exposure = CIFilter(name: "CIExposureAdjust") {
            exposure.setValue(result, forKey: kCIInputImageKey)
            exposure.setValue(variant.exposure, forKey: kCIInputEVKey)
            if let output = exposure.outputImage { result = output }
        }
        if abs(variant.hue) > 0.001, let hue = CIFilter(name: "CIHueAdjust") {
            hue.setValue(result, forKey: kCIInputImageKey)
            hue.setValue(variant.hue, forKey: kCIInputAngleKey)
            if let output = hue.outputImage { result = output }
        }
        return result.cropped(to: image.extent)
    }

    private static func writeClip(_ image: CIImage, to videoURL: URL, thumbURL: URL, context: CIContext) async -> Bool {
        try? FileManager.default.removeItem(at: videoURL)
        try? FileManager.default.removeItem(at: thumbURL)
        let width = 720, height = 1280
        guard let writer = try? AVAssetWriter(outputURL: videoURL, fileType: .mp4) else { return false }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_200_000]
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ])
        guard writer.canAdd(input) else { return false }
        writer.add(input)
        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)

        let extent = image.extent
        let baseScale = max(CGFloat(width) / max(1, extent.width), CGFloat(height) / max(1, extent.height))
        let totalFrames = 24
        var wroteThumb = false

        for frame in 0..<totalFrames {
            let progress = CGFloat(frame) / CGFloat(max(1, totalFrames - 1))
            let zoom = 1.0 + 0.06 * progress
            let driftX = (progress - 0.5) * 18.0
            let driftY = (0.5 - progress) * 12.0
            let scale = baseScale * zoom
            let transformed = image
                .transformed(by: .init(scaleX: scale, y: scale))
                .transformed(by: .init(translationX: CGFloat(width) / 2 - extent.midX * scale + driftX,
                                       y: CGFloat(height) / 2 - extent.midY * scale + driftY))
                .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))

            while !input.isReadyForMoreMediaData {
                try? await Task.sleep(for: .milliseconds(5))
            }
            var buffer: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let pixel = buffer else { break }
            context.render(transformed, to: pixel)
            if !wroteThumb, let cg = context.createCGImage(transformed, from: CGRect(x: 0, y: 0, width: width, height: height)),
               let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.78) {
                try? jpeg.write(to: thumbURL, options: .atomic)
                wroteThumb = true
            }
            let pts = CMTime(value: CMTimeValue(frame), timescale: 6) // 4.0 seconds total
            adaptor.append(pixel, withPresentationTime: pts)
        }

        writer.endSession(atSourceTime: CMTime(value: 4, timescale: 1))
        input.markAsFinished()
        return await withCheckedContinuation { continuation in
            writer.finishWriting {
                continuation.resume(returning: writer.status == .completed && wroteThumb)
            }
        }
    }
}
#endif
