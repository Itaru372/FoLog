import SwiftUI

struct AIModelView: View {
    @Environment(AIModelInstaller.self) private var installer
    var requiredForStart = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("AI自動分類").font(.largeTitle.bold()).tracking(-1)
                if requiredForStart && !installer.installed {
                    Text("開始するにはインストールが必要です")
                        .font(.subheadline).foregroundStyle(Palette.secondary)
                }
                Card(color: Palette.butter) {
                    HStack {
                        Image(systemName: "sparkles").font(.system(size: 36)); Spacer()
                        Text(installer.installed ? "インストール済み" : "未インストール")
                            .font(.caption.bold()).padding(10).background(.white.opacity(0.7), in: Capsule())
                    }
                    Text("教科や活動を、自動で記録。") .font(.title2.bold())
                    Text("約" + ByteCountFormatter.string(fromByteCount: installer.choice.bytes, countStyle: .file))
                        .font(.subheadline).foregroundStyle(.black.opacity(0.6))
                }.foregroundStyle(.black)
                if installer.downloading {
                    ProgressView(value: installer.progress).tint(Palette.interactive)
                    Text(installer.status).font(.subheadline)
                    Text("アプリを開いたままお待ちください").font(.footnote).foregroundStyle(Palette.secondary)
                    Button("中断する") { installer.cancel() }.buttonStyle(SecondaryButton())
                } else if installer.installed {
                    Label("準備完了", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Palette.interactive)
                } else {
                    Button(installer.errorMessage == nil ? "インストール" : "もう一度試す") { installer.install() }
                        .buttonStyle(PrimaryButton()).accessibilityIdentifier("installAI")
                    Text("Wi-Fiでのダウンロードがおすすめです") .font(.footnote).foregroundStyle(Palette.secondary)
                    if let error = installer.errorMessage { Text(error).font(.subheadline).foregroundStyle(Palette.secondary) }
                }
            }.padding(24).readableContent()
        }.background(Palette.background).navigationTitle(requiredForStart ? "はじめる準備" : "AI自動分類").navigationBarTitleDisplayMode(.inline)
    }
}

struct AIInstallRequiredView: View {
    @Environment(AIModelInstaller.self) private var installer
    let onReady: () -> Void
    var body: some View {
        NavigationStack {
            AIModelView(requiredForStart: true)
                .safeAreaInset(edge: .bottom) {
                    if installer.installed {
                        Button("開始") { onReady() }.buttonStyle(PrimaryButton())
                            .accessibilityIdentifier("startAfterAIInstall")
                            .padding(24).readableContent().background(Palette.background)
                    }
                }
                .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.fologSheet()
    }
}
