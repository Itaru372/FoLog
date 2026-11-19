import ActivityKit
import SwiftUI
import WidgetKit

@main struct FoLogWidgetBundle: WidgetBundle {
    var body: some Widget { FoLogFocusWidget() }
}

struct FoLogFocusWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FoLogFocusAttributes.self) { context in
            FocusLockScreenView(state: context.state, expired: context.isStale,
                url: FocusReturnLink.url(sessionID: context.attributes.sessionID))
                .activityBackgroundTint(islandStage)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.symbol).font(.headline.bold()).foregroundStyle(.black)
                        .frame(width: 36, height: 36).background(islandAccent, in: Circle())
                        .padding(.leading, 4).padding(.top, 2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FocusActivityTime(state: context.state, expired: context.isStale)
                        .font(.system(.title, design: .rounded, weight: .black)).foregroundStyle(.white)
                        .frame(maxWidth: 110, alignment: .trailing).padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(activityLabel(context.state, expired: context.isStale)).font(.headline)
                            Text(context.state.phase == .away ? "記録は一時停止中" : "目標 \(context.attributes.targetMinutes)分")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Link(destination: FocusReturnLink.url(sessionID: context.attributes.sessionID)) {
                            Label("開く", systemImage: "arrow.up.right").font(.subheadline.bold())
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .background(islandAccent, in: Capsule()).foregroundStyle(.black)
                        }.accessibilityLabel(context.state.phase == .away ? "記録に戻る" : "FoLogを開く")
                    }.padding(.horizontal, 6).padding(.top, 8).padding(.bottom, 4).foregroundStyle(.white)
                }
            } compactLeading: {
                Image(systemName: context.state.symbol).font(.body.bold()).foregroundStyle(islandAccent)
                    .accessibilityLabel(activityLabel(context.state, expired: context.isStale))
            } compactTrailing: {
                FocusActivityTime(state: context.state, expired: context.isStale)
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(context.state.phase == .away ? islandAccent : .white)
                    .frame(width: 52)
            } minimal: {
                ZStack {
                    Circle().stroke(islandAccent.opacity(0.25), lineWidth: 2)
                    Circle().trim(from: 0, to: min(1, max(0, 1 - Double(context.state.remainingSeconds) / Double(max(1, context.state.targetSeconds)))))
                        .stroke(islandAccent, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90))
                    Image(systemName: context.state.symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(islandAccent)
                }.frame(width: 22, height: 22)
                    .accessibilityLabel(activityLabel(context.state, expired: context.isStale))
            }
            .widgetURL(FocusReturnLink.url(sessionID: context.attributes.sessionID))
            .keylineTint(islandAccent)
        }
    }
}

// The same yellow and cobalt as the app: yellow marks the recording, cobalt is the stage.
private let islandAccent = Color(red: 1, green: 0.9, blue: 0.30)
private let islandStage = Color(red: 0.02, green: 0.05, blue: 0.27)

private func activityLabel(_ state: FoLogFocusAttributes.ContentState, expired: Bool) -> String {
    if expired, state.countdownEnd != nil { return state.phase == .resting ? "休憩終了" : "FoLogで確認" }
    if expired { return "FoLogで確認" }
    return state.label
}

private struct FocusActivityTime: View {
    let state: FoLogFocusAttributes.ContentState
    let expired: Bool
    var body: some View {
        Group {
            if expired, state.countdownEnd != nil { Text("0:00") }
            else if let end = state.countdownEnd {
                Text(timerInterval: end.addingTimeInterval(-Double(max(1, state.remainingSeconds)))...end, countsDown: true)
            } else { Text(state.timeLabel) }
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
    }
}

private struct FocusLockScreenView: View {
    let state: FoLogFocusAttributes.ContentState
    let expired: Bool
    let url: URL
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: state.symbol).font(.headline.bold()).foregroundStyle(.black)
                    .frame(width: 40, height: 40).background(islandAccent, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text("FoLog").font(.caption.weight(.black)).foregroundStyle(islandAccent)
                    Text(activityLabel(state, expired: expired)).font(.headline)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    FocusActivityTime(state: state, expired: expired)
                        .font(.system(.largeTitle, design: .rounded, weight: .black)).frame(maxWidth: 140, alignment: .trailing)
                    Text(state.phase == .resting ? "休憩" : "残り").font(.caption).foregroundStyle(.white.opacity(0.7))
                }
            }
            if state.phase == .away || expired {
                Link(destination: url) {
                    HStack { Text("記録に戻る"); Spacer(); Image(systemName: "arrow.up.right") }
                        .font(.subheadline.bold()).padding(.horizontal, 16).padding(.vertical, 12)
                        .foregroundStyle(.black).background(islandAccent, in: Capsule())
                }
            }
        }.padding(18).foregroundStyle(.white).fontDesign(.rounded)
            .widgetURL(url)
    }
}

#Preview("集中中", as: .dynamicIsland(.compact), using: FoLogFocusAttributes(sessionID: UUID(), targetMinutes: 25)) {
    FoLogFocusWidget()
} contentStates: {
    FoLogFocusAttributes.ContentState(phase: .focusing, remainingSeconds: 1450, targetSeconds: 1500, countdownEnd: .now.addingTimeInterval(1450))
}

#Preview("記録に戻る", as: .dynamicIsland(.expanded), using: FoLogFocusAttributes(sessionID: UUID(), targetMinutes: 25)) {
    FoLogFocusWidget()
} contentStates: {
    FoLogFocusAttributes.ContentState(phase: .away, remainingSeconds: 745, targetSeconds: 1500, awaySince: .now)
}

#Preview("小さい表示", as: .dynamicIsland(.minimal), using: FoLogFocusAttributes(sessionID: UUID(), targetMinutes: 25)) {
    FoLogFocusWidget()
} contentStates: {
    FoLogFocusAttributes.ContentState(phase: .away, remainingSeconds: 745, targetSeconds: 1500, awaySince: .now)
}

#Preview("ロック画面", as: .content, using: FoLogFocusAttributes(sessionID: UUID(), targetMinutes: 25)) {
    FoLogFocusWidget()
} contentStates: {
    FoLogFocusAttributes.ContentState(phase: .away, remainingSeconds: 745, targetSeconds: 1500, awaySince: .now)
}
