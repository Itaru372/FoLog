import SwiftUI

struct NotificationPreferencesView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("focusReminderMode") private var reminderMode = FocusReminderMode.frequent
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Card {
                    HStack {
                        Text("離れたら通知").font(.headline)
                        Spacer()
                        Picker("戻る通知", selection: $reminderMode) {
                            ForEach(FocusReminderMode.allCases) { mode in Text(mode.label).tag(mode) }
                        }.accessibilityIdentifier("returnReminderMode")
                    }
                    Text(reminderMode.explanation).font(.caption).foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("iPhoneの通知設定を開く") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }.buttonStyle(SecondaryButton())
                if let notice = focus.reminders.notice {
                    Text(notice).font(.footnote).foregroundStyle(Palette.secondary)
                }
            }.padding(24).readableContent()
        }.background(Palette.background).navigationTitle("通知").navigationBarTitleDisplayMode(.inline)
        .onChange(of: reminderMode) { Task { await focus.updateReminderPreference(reminderMode) } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await focus.updateReminderPreference(reminderMode) } }
        }
    }
}

struct RecordingPreferencesView: View {
    @AppStorage("preferredFocusMinutes") private var minutes = 25
    @AppStorage("preferredBreakMinutes") private var breakMinutes = 5
    @AppStorage("preferredCameraEnabled") private var cameraEnabled = true
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Card {
                    MinuteSlider(title: "集中する時間", minutes: $minutes, identifier: "focusMinutesSlider")
                    Divider().padding(.vertical, 4)
                    MinuteSlider(title: "休憩", minutes: $breakMinutes, bounds: 5...30, identifier: "breakMinutesSlider")
                }
                Card { Toggle("動画を残す", isOn: $cameraEnabled).font(.headline).tint(Palette.interactive) }
            }.padding(24).readableContent()
        }.background(Palette.background).navigationTitle("撮影の設定").navigationBarTitleDisplayMode(.inline)
    }
}

struct FocusReturnCard: View {
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "arrow.uturn.backward").font(.title2.bold())
                .frame(width: 44, height: 44).background(Palette.background, in: Circle())
            VStack(alignment: .leading, spacing: 6) {
                Text("続きから始めよう").font(.headline)
                Text("離れていた時間は記録に含めません")
                    .font(.subheadline).foregroundStyle(Palette.secondary)
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.butter, in: RoundedRectangle(cornerRadius: 24))
            .accessibilityElement(children: .combine).accessibilityIdentifier("focusReturnCard")
    }
}
