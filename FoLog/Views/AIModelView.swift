import SwiftUI

struct AIModelView: View {
    @Environment(AIModelInstaller.self) private var installer

    var body: some View {
        ScrollView {
            StageCard {
                Label(installer.installed ? "ダウンロード済み" : installer.downloading ? "ダウンロード中" : "未ダウンロード",
                      systemImage: "viewfinder")
                    .font(.subheadline.bold()).foregroundStyle(.white.opacity(0.86))
                Text("集中スコアと教科を自動で記録")
                    .font(.system(.title2, design: .rounded, weight: .black))
                ModelDownloadControl().padding(.top, Space.md)
            }.padding(Space.lg).readableContent()
        }.background(Palette.background)
            .navigationTitle("AI自動分類").navigationBarTitleDisplayMode(.inline)
    }
}

// One piece of glass: the download button splits into progress and stop, then settles as a check.
struct ModelDownloadControl: View {
    var identifier = "installAI"
    var idleNote = "Wi-Fiがおすすめです"
    var readyNote = "オフラインでも使えます"
    @Environment(AIModelInstaller.self) private var installer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass

    private enum Phase { case idle, loading, ready }
    private var phase: Phase { installer.installed ? .ready : installer.downloading ? .loading : .idle }
    private var percent: Int { installer.progressPercent }
    private var note: String {
        switch phase {
        case .ready: readyNote
        case .loading: installer.progress >= 0.999 ? "仕上げ中…" : "アプリを開いたままにしてください"
        case .idle: installer.errorMessage ?? (installer.progress > 0 ? "中断したところから再開できます" : idleNote)
        }
    }

    var body: some View {
        VStack(spacing: Space.sm) {
            GlassEffectContainer(spacing: Space.sm) {
                HStack(spacing: Space.sm) {
                    switch phase {
                    case .idle:
                        Button { installer.install() } label: {
                            let title = Label(installer.errorMessage != nil ? "もう一度" : installer.progress > 0 ? "つづきから" : "ダウンロード", systemImage: "arrow.down")
                            let size = Text(installer.formattedSize)
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.deepCobalt)
                            // One row; at large text sizes the size drops under the label instead of wrapping.
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: Space.xs) { title; Spacer(minLength: Space.md); size }
                                VStack(spacing: 2) { title; size }.minimumScaleFactor(0.6).padding(.vertical, Space.xs)
                            }
                            .lineLimit(1)
                            .font(.headline).foregroundStyle(Palette.cobalt)
                            .padding(.horizontal, Space.lg).frame(maxWidth: .infinity, minHeight: 56)
                            .contentShape(.capsule)
                            .glass(tint: .white, interactive: true).glassEffectID("model", in: glass)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(identifier)
                    case .loading:
                        HStack(spacing: Space.sm) {
                            FocusMeter(progress: installer.progress, count: 24)
                            Text("\(percent)%").font(.headline).monospacedDigit()
                                .contentTransition(.numericText(value: Double(percent)))
                                .frame(minWidth: 48, alignment: .trailing)
                        }
                        .padding(.horizontal, Space.lg).frame(maxWidth: .infinity, minHeight: 56)
                        .glass().glassEffectID("model", in: glass)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("AIをダウンロード中").accessibilityValue("\(percent)パーセント")
                        Button { installer.cancel() } label: {
                            Image(systemName: "xmark").font(.body.bold())
                                .frame(width: 56, height: 56).contentShape(.circle)
                                .glass(interactive: true, in: Circle()).glassEffectID("stop", in: glass)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("ダウンロードを中断")
                    case .ready:
                        Label("準備OK", systemImage: "checkmark").font(.headline).foregroundStyle(Palette.onYellow)
                            .padding(.horizontal, Space.lg).frame(minHeight: 56)
                            .glass(tint: Palette.yellow).glassEffectID("model", in: glass)
                    }
                }
            }
            Text(note).font(.footnote).foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: phase)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: percent)
        .sensoryFeedback(trigger: phase) { _, phase in
            phase == .ready ? .success : phase == .loading ? .impact(weight: .light) : nil
        }
        .sensoryFeedback(.error, trigger: installer.errorMessage) { _, message in message != nil }
    }
}
