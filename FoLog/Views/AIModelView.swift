import SwiftUI

struct AIModelView: View {
    @Environment(AIModelInstaller.self) private var installer
    var requiredForStart = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                if requiredForStart && !installer.installed {
                    Text("始めるにはダウンロードが必要です")
                        .font(.subheadline).foregroundStyle(Palette.secondary)
                }
                StageCard {
                    HStack {
                        Image(systemName: "sparkles").font(.system(size: 34, weight: .semibold)).foregroundStyle(Palette.yellow)
                            .accessibilityHidden(true)
                        Spacer()
                        Text(installer.installed ? "ダウンロード済み" : "未ダウンロード")
                            .font(.caption.bold()).padding(.horizontal, Space.sm).padding(.vertical, Space.xs)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                    Text("教科や作業を自動で記録します").font(.title2.bold()).padding(.top, Space.xs)
                    Text("約" + ByteCountFormatter.string(fromByteCount: installer.choice.bytes, countStyle: .file))
                        .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                }
                if installer.downloading {
                    ProgressView(value: installer.progress).tint(Palette.interactive)
                    Text(installer.status).font(.subheadline)
                    Text("アプリを開いたままにしてください").font(.footnote).foregroundStyle(Palette.secondary)
                    Button("中断する") { installer.cancel() }.buttonStyle(SecondaryButton())
                } else if installer.installed {
                    Label("準備OK", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Palette.interactive)
                } else {
                    Button(installer.errorMessage == nil ? "ダウンロード" : "もう一度") { installer.install() }
                        .buttonStyle(PrimaryButton()).accessibilityIdentifier("installAI")
                    Text("Wi-Fiがおすすめです").font(.footnote).foregroundStyle(Palette.secondary)
                    if let error = installer.errorMessage { Text(error).font(.subheadline).foregroundStyle(Palette.secondary) }
                }
            }.padding(Space.xl).readableContent()
        }.background(Palette.background).navigationTitle(requiredForStart ? "はじめる準備" : "AI自動分類").navigationBarTitleDisplayMode(.inline)
    }
}

struct AIInstallRequiredView: View {
    @Environment(AIModelInstaller.self) private var installer
    let onReady: () -> Void
    var body: some View {
        NavigationStack {
            AIModelView(requiredForStart: true)
                .safeAreaBar(edge: .bottom) {
                    if installer.installed {
                        Button("開始") { onReady() }.buttonStyle(ShutterButton())
                            .accessibilityIdentifier("startAfterAIInstall")
                            .padding(.horizontal, Space.xl).padding(.vertical, Space.sm).readableContent()
                    }
                }
                .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.fologSheet()
    }
}
