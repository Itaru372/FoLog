import SwiftUI

struct RecordingPreferencesView: View {
    @AppStorage("preferredFocusMinutes") private var minutes = 25
    @AppStorage("preferredBreakMinutes") private var breakMinutes = 5
    @AppStorage("preferredCameraEnabled") private var cameraEnabled = true
    var body: some View {
        ScrollView {
            VStack(spacing: Space.lg) {
                Card {
                    MinuteSlider(title: "集中する時間", minutes: $minutes, identifier: "focusMinutesSlider", symbol: "timer")
                    Divider().padding(.vertical, 4)
                    MinuteSlider(title: "休憩", minutes: $breakMinutes, bounds: 5...30, identifier: "breakMinutesSlider", symbol: "cup.and.saucer.fill")
                }
                Card {
                    Toggle(isOn: $cameraEnabled) {
                        HStack(spacing: Space.sm) {
                            SettingsBadge(symbol: "video.fill")
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text("動画を残す").font(.headline)
                                Text("オフにすると時間だけを記録します").font(.caption).foregroundStyle(Palette.supportingText)
                            }
                        }
                    }.tint(Palette.interactive).accessibilityLabel("動画を残す")
                }
            }.padding(Space.xl).readableContent()
        }.background(Palette.background).navigationTitle("撮影の設定").navigationBarTitleDisplayMode(.inline)
    }
}

// Floats over the camera in the focus room after coming back to the app.
struct FocusReturnCard: View {
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "arrow.uturn.backward").font(.title3.bold()).foregroundStyle(Palette.onYellow)
                .frame(width: 44, height: 44).background(Palette.yellow, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("つづきから始めよう").font(.headline)
                Text("離れていた時間は記録に含めません")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75))
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.padding(Space.md).frame(maxWidth: .infinity, alignment: .leading)
            .glass(in: RoundedRectangle(cornerRadius: Radius.lg))
            .accessibilityElement(children: .combine).accessibilityIdentifier("focusReturnCard")
    }
}
