import AVFoundation
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ProfilePhotoPicker<Preview: View>: View {
    @Binding var photo: Data?
    @Binding var loading: Bool
    @ViewBuilder let preview: () -> Preview

    @Environment(\.openURL) private var openURL
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var showingCamera = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var work: Task<Void, Never>?
    @State private var issue: Issue?

    private enum Issue {
        case unreadable, cameraUnavailable, cameraDenied

        var message: LocalizedStringKey {
            switch self {
            case .unreadable: "Couldn't open this image. Try another photo."
            case .cameraUnavailable: "The camera isn't available on this device."
            case .cameraDenied: "Allow camera access in Settings to take an icon photo."
            }
        }
    }

    var body: some View {
        Menu {
            Button { showingPhotos = true } label: { Label("Choose from Photos", systemImage: "photo.on.rectangle") }
            Button { showingFiles = true } label: { Label("Choose from Files", systemImage: "folder") }
            Button(action: openCamera) { Label("Take a Photo", systemImage: "camera") }
            if photo != nil {
                Button(role: .destructive) { photo = nil } label: { Label("Remove Photo", systemImage: "trash") }
            }
        } label: {
            preview()
                .overlay(alignment: .bottomTrailing) {
                    ZStack {
                        Circle().fill(Palette.yellow)
                        if loading {
                            ProgressView().tint(Palette.onYellow)
                        } else {
                            Image(systemName: photo == nil ? "camera.fill" : "pencil")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Palette.onYellow)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .accessibilityHidden(true)
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(loading)
        .accessibilityLabel(photo == nil ? Text("Add Icon Photo") : Text("Change Icon Photo"))
        .accessibilityIdentifier("profilePhotoPicker")
        .photosPicker(isPresented: $showingPhotos, selection: $selectedPhoto, matching: .images, preferredItemEncoding: .current)
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            selectedPhoto = nil
            loadPhoto {
                guard let photo = try await item.loadTransferable(type: ProfilePhoto.self) else { throw ProfilePhoto.InvalidImage() }
                return photo.data
            }
        }
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image]) { result in
            loadPhoto {
                let url = try result.get()
                return try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return try ProfilePhoto(contentsOf: url).data
                }.value
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            ProfilePhotoCamera { image in
                showingCamera = false
                if let image { loadPhoto { try ProfilePhoto.thumbnail(of: image) } }
            }
            .ignoresSafeArea()
        }
        .alert("Icon Photo", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
            if issue == .cameraDenied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Cancel", role: .cancel) {}
            } else {
                Button("Close", role: .cancel) {}
            }
        } message: {
            if let issue { Text(issue.message) }
        }
        .sensoryFeedback(.selection, trigger: photo) { _, photo in photo != nil }
        .onDisappear { work?.cancel(); loading = false }
    }

    private func openCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { issue = .cameraUnavailable; return }
        if AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
            showingCamera = true
        } else {
            work = Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard !Task.isCancelled else { return }
                if granted { showingCamera = true } else { issue = .cameraDenied }
            }
        }
    }

    private func loadPhoto(_ read: @escaping () async throws -> Data) {
        work?.cancel()
        loading = true
        work = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                let imageData = try await read()
                try Task.checkCancellation()
                photo = imageData
            } catch {
                if !Task.isCancelled, (error as? CocoaError)?.code != .userCancelled { issue = .unreadable }
            }
        }
    }
}

private struct ProfilePhoto: Transferable {
    struct InvalidImage: Error {}
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { file in
            try ProfilePhoto(contentsOf: file.file)
        }
    }

    init(contentsOf url: URL) throws {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw InvalidImage() }
        data = try Self.thumbnail(of: UIImage(cgImage: image))
    }

    // Store a small square thumbnail without the source photo's metadata.
    static func thumbnail(of image: UIImage) throws -> Data {
        let side: CGFloat = 224
        guard min(image.size.width, image.size.height) > 0 else { throw InvalidImage() }
        let scale = side / min(image.size.width, image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.jpegData(withCompressionQuality: 0.8) { context in
            context.cgContext.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.cgContext.fill(CGRect(x: 0, y: 0, width: side, height: side))
            image.draw(in: CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height))
        }
    }
}

private struct ProfilePhotoCamera: UIViewControllerRepresentable {
    let finish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        if UIImagePickerController.isCameraDeviceAvailable(.front) { picker.cameraDevice = .front }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finish: (UIImage?) -> Void

        init(finish: @escaping (UIImage?) -> Void) { self.finish = finish }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
    }
}
