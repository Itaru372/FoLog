import SwiftUI
import CoreImage.CIFilterBuiltins
import VisionKit
import AuthenticationServices
import AVFoundation

// Keep presentation at the center; suppress the system's full-screen slide.
@MainActor func setSocialDialog(_ binding: Binding<Bool>, _ value: Bool) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction) { binding.wrappedValue = value }
}

// One message from the social service, shown only by the screen that is in front.
private struct SocialAlert: ViewModifier {
    let title: LocalizedStringKey
    let active: Bool
    let duringInvite: Bool
    @Environment(SocialService.self) private var social
    @State private var visible = false
    func body(content: Content) -> some View {
        content.onAppear { visible = true }.onDisappear { visible = false }
            .alert(title, isPresented: Binding(get: { social.errorMessage != nil && visible && active && (social.incomingInvite != nil) == duringInvite },
                                               set: { if !$0 { social.errorMessage = nil } })) {
                Button("OK") { social.errorMessage = nil }
            } message: { Text(social.errorMessage ?? "") }
    }
}
extension View {
    func socialAlert(_ title: LocalizedStringKey = "Notice", when active: Bool = true, duringInvite: Bool = false) -> some View {
        modifier(SocialAlert(title: title, active: active, duringInvite: duringInvite))
    }
}

enum SocialDialogMotion {
    static let page = Animation.spring(response: 0.30, dampingFraction: 0.86)
    static let selection = Animation.snappy(duration: 0.24)

    static func pageTransition(back: Bool, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .move(edge: back ? .leading : .trailing).combined(with: .opacity),
            removal: .move(edge: back ? .trailing : .leading).combined(with: .opacity)
        )
    }
}

struct SocialDialogFrame<Content: View>: View {
    let title: String
    var back: (() -> Void)? = nil
    var closingRequested = false
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false
    @State private var closing = false

    var body: some View {
        ZStack {
            Color.black.opacity(visible ? 0.22 : 0).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    if let back {
                        Button(action: back) { Image(systemName: "chevron.left").font(.body.bold()).frame(width: 44, height: 44).contentShape(.rect) }
                            .accessibilityLabel("Back")
                            .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                    }
                    Text(title).font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading)
                        .contentTransition(.opacity)
                    Button { closeDialog() } label: { Image(systemName: "xmark").font(.body.bold()).frame(width: 44, height: 44).contentShape(.rect) }
                        .accessibilityLabel("Close")
                }
                content
            }
            .buttonStyle(.plain)
            .padding(22)
            .frame(maxWidth: horizontalSizeClass == .regular ? 420 : 390)
            .clipShape(RoundedRectangle(cornerRadius: Radius.xl))
            .glass(in: RoundedRectangle(cornerRadius: Radius.xl))
            .padding(20)
            .opacity(visible ? 1 : 0)
            .scaleEffect(visible || reduceMotion ? 1 : 0.94)
            .allowsHitTesting(!closing)
        }
        .foregroundStyle(Palette.ink).tint(Palette.interactive)
        .presentationBackground(.clear)
        .interactiveDismissDisabled()
        .onAppear { withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.8)) { visible = true } }
        .onChange(of: closingRequested) { _, requested in
            if requested { closeDialog() }
        }
    }

    private func closeDialog() {
        guard !closing else { return }
        closing = true
        if reduceMotion {
            dismissWithoutSystemSlide()
        } else {
            withAnimation(.easeIn(duration: 0.16)) { visible = false } completion: {
                dismissWithoutSystemSlide()
            }
        }
    }

    private func dismissWithoutSystemSlide() {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { dismiss() }
    }
}

struct SocialDialogRow: View {
    let title: LocalizedStringKey
    let symbol: String
    var value: String? = nil
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 24).foregroundStyle(Palette.interactive)
            Text(title).font(.body.weight(.semibold))
            Spacer(minLength: 4)
            if let value { Text(value).foregroundStyle(Palette.secondary) }
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.secondary)
        }.padding(16).frame(minHeight: 54).background(Palette.surface.opacity(0.7), in: .rect(cornerRadius: Radius.md))
            .contentShape(.rect(cornerRadius: Radius.md))
    }
}

// A large choice: the symbol says what happens, the label confirms it.
struct SocialDialogTile: View {
    let title: LocalizedStringKey
    let symbol: String
    var body: some View {
        VStack(spacing: Space.sm) {
            Image(systemName: symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(Palette.onYellow)
                .frame(width: 68, height: 68).background(Palette.yellow, in: Circle())
            Text(title).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, Space.md)
        .background(Palette.surface.opacity(0.7), in: .rect(cornerRadius: Radius.lg))
        .contentShape(.rect(cornerRadius: Radius.lg))
    }
}

// A solid action stays legible inside the single glass dialog surface.
typealias SocialDialogAction = SolidButton

struct SocialPageControls: View {
    @Binding var page: Int
    let count: Int
    var onChange: ((Int) -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        if count > 1 {
            HStack {
                Button { select(max(0, page - 1)) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    .buttonStyle(TactileSelection()).disabled(page == 0).accessibilityLabel("Previous page")
                Spacer()
                Text("\(min(page + 1, count)) / \(count)").font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
                    .contentTransition(.numericText())
                Spacer()
                Button { select(min(count - 1, page + 1)) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                    .buttonStyle(TactileSelection()).disabled(page >= count - 1).accessibilityLabel("Next page")
            }
        }
    }

    private func select(_ next: Int) {
        guard next != page else { return }
        if let onChange {
            onChange(next)
        } else {
            withAnimation(reduceMotion ? nil : SocialDialogMotion.page) { page = next }
        }
    }
}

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
                .accessibilityLabel(invite.kind == .friend ? String(localized: "Friend invite QR code") : String(localized: "Group invite QR code"))
        }
    }
}
// Opened from an invite link: who it is from stays unknown until accepted, so say what accepting does.
struct InviteAcceptView: View {
    let invite: SocialInvite
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    private var friend: Bool { invite.kind == .friend }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    StageCard(padding: Space.lg) {
                        Image(systemName: friend ? "person.2.fill" : "person.3.fill").font(.title.bold())
                            .foregroundStyle(Palette.onYellow).frame(width: 72, height: 72).background(Palette.yellow, in: Circle())
                            .accessibilityHidden(true)
                        Text(friend ? String(localized: "Become friends?") : String(localized: "Join group?")).font(.title.bold()).padding(.top, Space.xs)
                        Text(friend ? String(localized: "You'll see each other's shared logs and activity.")
                                    : String(localized: "Share logs and activity with everyone in the group. Members aren't added as friends automatically."))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if social.userID == nil {
                        Text("Sign in to continue").font(.headline)
                        Button { Task { await social.signInWithPasskey() } } label: {
                            Label(social.busy ? String(localized: "Signing in…") : String(localized: "Sign in with passkey"), systemImage: "person.badge.key.fill")
                        }.buttonStyle(PrimaryButton()).disabled(social.busy)
                        Text("New here? Start by verifying your email.").font(.footnote).foregroundStyle(Palette.secondary)
                    } else {
                        Button(working ? String(localized: "Checking…") : friend ? String(localized: "Add Friend") : String(localized: "Join Group")) {
                            working = true
                            Task { let accepted = await social.accept(invite); working = false; if accepted { dismiss() } }
                        }.buttonStyle(PrimaryButton()).disabled(working).accessibilityIdentifier("acceptInvite")
                        Button("Not Now") { dismiss() }.frame(maxWidth: .infinity, minHeight: 44)
                    }
                }.padding(.horizontal, Space.lg).padding(.bottom, Space.lg).readableContent()
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.socialAlert("Check this invite", duringInvite: true)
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
                if DataScannerViewController.isSupported && permission == .notDetermined {
                    ProgressView("Preparing camera…").frame(maxHeight: .infinity)
                } else if permission == .authorized && DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    QRScanner { text in
                        if let invite = SocialInvite.parse(text) { dismiss(); onInvite(invite) }
                        else { error = String(localized: "Scan a FoLog invite QR code.") }
                    } onError: { error = $0 }
                    .clipShape(.rect(cornerRadius: Radius.xl)).padding(.horizontal, Space.lg)
                } else {
                    ContentUnavailableView("Camera unavailable", systemImage: "camera", description: Text("Allow camera access in Settings."))
                }
                if let error { Text(error).font(.subheadline).foregroundStyle(Palette.secondary).padding() }
            }.padding(.vertical, 24).background(Palette.background).navigationTitle("Scan QR")
                .navigationBarTitleDisplayMode(.inline)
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
        do { try controller.startScanning() } catch { Task { @MainActor in onError(String(localized: "Couldn't start the camera. You can add with an invite link too.")) } }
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
        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) { onError(String(localized: "Camera unavailable. You can add with a code too.")) }
    }
}
