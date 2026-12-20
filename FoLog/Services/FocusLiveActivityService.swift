import ActivityKit
import Foundation
import Observation

@Observable @MainActor final class FocusLiveActivityService {
    private(set) var notice: String?
    private var activity: ActivityKit.Activity<FoLogFocusAttributes>?
    private var pendingWork: Task<Void, Never>?

    func clearStale() async {
        for old in ActivityKit.Activity<FoLogFocusAttributes>.activities {
            await old.end(nil, dismissalPolicy: .immediate)
        }
    }

    func start(sessionID: UUID, targetMinutes: Int, state: FoLogFocusAttributes.ContentState, enabled: Bool) {
        notice = nil
        guard enabled else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            notice = String(localized: "Live Activities are off. You can enable them in iPhone Settings."); return
        }
        do {
            activity = try ActivityKit.Activity.request(
                attributes: FoLogFocusAttributes(sessionID: sessionID, targetMinutes: targetMinutes),
                content: content(state), pushType: nil)
        } catch { notice = String(localized: "Couldn't show Live Activity.") }
    }

    func update(_ state: FoLogFocusAttributes.ContentState) {
        guard let activity else { return }
        let previous = pendingWork
        let content = content(state)
        // Preserve ordering across a quick leave / return / finish.
        pendingWork = Task { await previous?.value; await activity.update(content) }
    }

    func finish(_ state: FoLogFocusAttributes.ContentState) {
        guard let activity else { return }
        self.activity = nil
        let previous = pendingWork
        let content = content(state)
        pendingWork = Task { await previous?.value; await activity.end(content, dismissalPolicy: .immediate) }
    }

    func waitForPendingWork() async { await pendingWork?.value }

    private func content(_ state: FoLogFocusAttributes.ContentState) -> ActivityContent<FoLogFocusAttributes.ContentState> {
        // The widget changes expired countdowns to a neutral prompt even when the app is suspended.
        ActivityContent(state: state, staleDate: state.countdownEnd ?? Date.now.addingTimeInterval(3600), relevanceScore: state.phase == .away ? 100 : 50)
    }
}
