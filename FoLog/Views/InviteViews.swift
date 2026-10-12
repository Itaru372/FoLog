import SwiftUI
import CoreImage.CIFilterBuiltins
import VisionKit
import AuthenticationServices
import AVFoundation

struct InviteQRCode: View {
    let invite: SocialInvite
    static func makeImage(_ invite: SocialInvite) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(invite.url.absoluteString.utf8); filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let cg = CIContext().createCGImage(output.transformed(by: .init(scaleX: 10, y: 10)), from: output.extent.applying(.init(scaleX: 10, y: 10))) else { return nil }
        return UIImage(cgImage: cg)
    }
    var body: some View {
        if let image = Self.makeImage(invite) {
            Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                .padding(20).frame(maxWidth: 250).background(.white, in: RoundedRectangle(cornerRadius: 24))
                .accessibilityLabel(invite.kind == .friend ? "友だち追加のQRコード" : "グループ参加のQRコード")
        }
    }
}
struct InviteAcceptView: View {
    let invite: SocialInvite
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text(invite.kind == .friend ? "🤝" : "🌱").font(.system(size: 72))
                Text(invite.kind == .friend ? "友だちになろう。" : "同じグループで、いっしょに。").font(.title.bold()).multilineTextAlignment(.center)
                Text(invite.kind == .friend ? "追加すると、お互いに共有したログと活動が見られます。" : "参加すると、グループのみんなと共有したログ・活動を見られます。友だちには自動で追加されません。")
                    .foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
                if social.userID == nil {
                    Text("Appleでサインインして、この招待を受け取ろう。").font(.headline)
                    SignInWithAppleButton(.signIn, onRequest: social.prepareApple, onCompletion: { result in
                        Task { await social.finishApple(result) }
                    }).signInWithAppleButtonStyle(.black).frame(height: 56).clipShape(Capsule()).disabled(social.busy)
                } else {
                    Button(working ? "確認しています…" : invite.kind == .friend ? "友だちを追加" : "グループに参加") {
                        working = true
                        Task { let accepted = await social.accept(invite); working = false; if accepted { dismiss() } }
                    }.buttonStyle(PrimaryButton()).disabled(working)
                }
            }.padding(28).frame(maxHeight: .infinity).background(Palette.background)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.alert("招待を確認してね", isPresented: Binding(get: { social.errorMessage != nil }, set: { if !$0 { social.errorMessage = nil } })) {
            Button("OK") { social.errorMessage = nil }
        } message: { Text(social.errorMessage ?? "") }
    }
}
struct QRScannerSheet: View {
    let onInvite: (SocialInvite) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var permission = AVCaptureDevice.authorizationStatus(for: .video)
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("QRを枠に入れてね").font(.title2.bold())
                Text("友だち追加も、グループへの参加も。").foregroundStyle(Palette.secondary)
                if DataScannerViewController.isSupported && permission == .notDetermined {
                    ProgressView("カメラを準備しています…").frame(maxHeight: .infinity)
                } else if permission == .authorized && DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    QRScanner { text in
                        if let invite = SocialInvite.parse(text) { dismiss(); onInvite(invite) }
                        else { error = "FoLogの招待QRを読み取ってね。" }
                    } onError: { error = $0 }
                    .clipShape(RoundedRectangle(cornerRadius: 30)).padding(.horizontal, 24)
                } else {
                    ContentUnavailableView("カメラを使えません", systemImage: "camera", description: Text("カメラのアクセスを設定で許可してね。招待リンクやコードでも追加できます。"))
                }
                if let error { Text(error).font(.subheadline).foregroundStyle(Palette.secondary).padding() }
            }.padding(.vertical, 24).background(Palette.background).navigationTitle("QRを読み取る")
                .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.task {
            if DataScannerViewController.isSupported && permission == .notDetermined {
                permission = await AVCaptureDevice.requestAccess(for: .video) ? .authorized : .denied
            }
        }
    }
}
private struct QRScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onError: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode, onError: onError) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isGuidanceEnabled: true, isHighlightingEnabled: true)
        controller.delegate = context.coordinator
        do { try controller.startScanning() } catch { Task { @MainActor in onError("カメラを開始できませんでした。招待リンクでも追加できます。") } }
        return controller
    }
    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ uiViewController: DataScannerViewController, coordinator: Coordinator) { uiViewController.stopScanning() }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        let onError: (String) -> Void
        var delivered = false
        init(onCode: @escaping (String) -> Void, onError: @escaping (String) -> Void) { self.onCode = onCode; self.onError = onError }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !delivered else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let value = code.payloadStringValue, SocialInvite.parse(value) != nil {
                    delivered = true; dataScanner.stopScanning(); onCode(value); return
                }
            }
        }
        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) { onError("カメラを使えません。コードでも追加できます。") }
    }
}
