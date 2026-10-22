import SwiftUI

struct FocusGuardSetupView: View {
    @Binding var reminderMode: FocusReminderMode
    @Binding var liveActivityEnabled: Bool

    var body: some View {
        Card {
            Label("集中サポート", systemImage: "arrow.uturn.backward.circle.fill")
                .font(.headline).foregroundStyle(Palette.interactive)
            HStack {
                Text("離れたら通知")
                Spacer()
                Picker("戻る通知", selection: $reminderMode) {
                    ForEach(FocusReminderMode.allCases) { mode in Text(mode.label).tag(mode) }
                }.accessibilityIdentifier("returnReminderMode")
            }
            Text(reminderMode.explanation).font(.caption).foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider().padding(.vertical, 4)
            Toggle("Live Activity", isOn: $liveActivityEnabled).tint(Palette.interactive)
                .accessibilityIdentifier("focusLiveActivity")
            Text("ロック画面とDynamic Islandに残り時間を表示")
                .font(.caption).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
        }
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
