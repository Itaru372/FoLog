import SwiftUI
import AVKit
import ImageIO

// Decoded at display size off the main thread and kept for reuse.
enum ThumbnailCache {
    private static let cache = NSCache<NSURL, UIImage>()
    static func image(for url: URL?) async -> UIImage? {
        guard let url else { return nil }
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        let image = await Task.detached(priority: .userInitiated) {
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: 540
                ]
                if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                    return UIImage(cgImage: cgImage).preparingForDisplay()
                }
            }
            return UIImage(contentsOfFile: url.path)?.preparingForDisplay()
        }.value
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }
}

enum ClipPreviewSource: Equatable {
    case file(URL)
    case composition(AVAsset, id: UUID)
    var id: String {
        switch self {
        case .file(let url): url.absoluteString
        case .composition(_, let id): id.uuidString
        }
    }
    var asset: AVAsset {
        switch self {
        case .file(let url): AVURLAsset(url: url)
        case .composition(let asset, _): asset
        }
    }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

struct ClipThumbnail: View {
    let url: URL?
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            Palette.surface
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Image(systemName: "play.rectangle").font(.system(size: 44, weight: .light)).foregroundStyle(Palette.secondary) }
        }
        .clipped()
        .task(id: url) { image = await ThumbnailCache.image(for: url) }
    }
}

// A cover shown like a print left on the desk.
struct ClipPrint: View {
    let url: URL?
    var height: CGFloat = 176
    var stacked = false
    var showsPlay = true
    var body: some View {
        let width = height * 0.75
        ZStack {
            if stacked {
                RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.5))
                    .frame(width: width, height: height).rotationEffect(.degrees(-5)).offset(x: -10, y: 2)
            }
            Color.clear.frame(width: width, height: height)
                .overlay { ClipThumbnail(url: url) }
                .clipShape(.rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white, lineWidth: 4) }
                .overlay {
                    if showsPlay {
                        Image(systemName: "play.fill").font(.body.bold()).foregroundStyle(Palette.onYellow)
                            .frame(width: 44, height: 44).background(Palette.yellow, in: Circle())
                    }
                }
                .rotationEffect(.degrees(4))
                .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
        }
        .accessibilityHidden(true)
    }
}

struct ClipPlayerSurface<Rail: View>: View {
    let source: ClipPreviewSource
    var liked = false
    var title = ""
    var pauseToken: UUID?
    var maxHeight: CGFloat = 620
    var playOnOpen = false
    @State private var startedOnOpen = false
    var onLike: () -> Bool = { true }
    // Actions that float on the video's trailing edge.
    @ViewBuilder let rail: Rail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var player: AVPlayer?
    @State private var playing = false
    @State private var progress: Double = 0
    @State private var duration: Double = 0
    @State private var pulse = false
    @State private var likeFeedback = 0
    @State private var transportFeedback = 0
    @State private var seekFeedback = 0
    @State private var playbackError: String?
    @State private var playbackTask: Task<Void, Never>?
    @State private var playbackRequest = UUID()
    @State private var scrubbing = false
    @State private var resumeAfterScrub = false
    @State private var startingPlayback = false
    @State private var hasAudio = false
    @State private var audioOwner: UUID?
    var body: some View {
        VStack(spacing: Space.sm) {
            ZStack(alignment: .bottom) {
                screen
                transport
            }
            .overlay(alignment: .bottomTrailing) { rail.padding(.trailing, Space.sm).padding(.bottom, 76) }
            .frame(maxWidth: .infinity).aspectRatio(0.7, contentMode: .fit).frame(maxHeight: maxHeight)
            if let playbackError { Text(playbackError).font(.footnote).foregroundStyle(Palette.secondary) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: likeFeedback)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: transportFeedback)
        .sensoryFeedback(.selection, trigger: seekFeedback)
        .task(id: source.id) {
            teardownPlayback(); progress = 0; playbackError = nil; hasAudio = false
            let asset = source.asset
            do {
                let loadedDuration = try await asset.load(.duration).seconds
                let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
                guard !Task.isCancelled else { return }
                duration = loadedDuration
                hasAudio = !audioTracks.isEmpty
                let item = AVPlayerItem(asset: asset)
                let newPlayer = AVPlayer(playerItem: item)
                newPlayer.isMuted = !hasAudio
                player = newPlayer
                if playOnOpen, !startedOnOpen, phase == .active {
                    startedOnOpen = true
                    beginPlayback(newPlayer)
                }
                while !Task.isCancelled {
                    if let player {
                        let value = player.currentTime().seconds
                        if value.isFinite, !scrubbing, !startingPlayback { progress = min(max(0, value), duration) }
                        if duration > 0, progress >= duration - 0.03, playing, !startingPlayback, !scrubbing {
                            pausePlayback()
                        }
                        if item.status == .failed { playbackError = String(localized: "Couldn't play the video."); pausePlayback() }
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }
            } catch { playbackError = String(localized: "Couldn't open the video.") }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
            guard let item = note.object as? AVPlayerItem, item === player?.currentItem,
                  playing, !startingPlayback, !scrubbing else { return }
            progress = duration
            pausePlayback()
        }
        .onDisappear { teardownPlayback() }
        .onChange(of: phase) { _, new in if new != .active { pausePlayback() } }
        .onChange(of: pauseToken) { _, _ in pausePlayback() }
    }

    private var screen: some View {
        ZStack {
            PlayerLayerView(player: player)
            if !playing {
                Image(systemName: "play.fill").font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Palette.onYellow).frame(width: 84, height: 84).background(Palette.yellow, in: Circle())
                    .transition(reduceMotion ? .identity : .scale(scale: 0.85).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
            if pulse {
                Image(systemName: "heart.fill").font(.system(size: 94, weight: .black))
                    .foregroundStyle(Palette.yellow).shadow(color: .black.opacity(0.2), radius: 12)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topLeading) {
            if !title.isEmpty {
                Text(title).font(.subheadline.bold()).foregroundStyle(Palette.onYellow)
                    .lineLimit(2).multilineTextAlignment(.leading)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Palette.yellow, in: .rect(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: 3))
                    .frame(maxWidth: 240, alignment: .leading)
                    .rotationEffect(.degrees(-3)).padding(Space.md).allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black).clipShape(.rect(cornerRadius: Radius.xl))
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: playing)
        .contentShape(.rect(cornerRadius: Radius.xl))
        .gesture(TapGesture(count: 2).onEnded { like() }
            .exclusively(before: TapGesture().onEnded { toggle() }))
        .accessibilityElement(children: .ignore).accessibilityLabel("Video")
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(playing ? String(localized: "Playing") : String(localized: "Paused"))
        .accessibilityAction { toggle() }
        .accessibilityAction(named: "Like") { like() }
        .accessibilityIdentifier("clipPlayer")
    }

    // Playback controls float on the video as one glass bar.
    private var transport: some View {
        HStack(spacing: 10) {
            Button { toggle() } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.body.bold())
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .frame(width: 44, height: 44).contentShape(.circle)
            }.buttonStyle(.plain).accessibilityLabel(playing ? String(localized: "Pause") : String(localized: "Play"))
            Slider(value: $progress, in: 0...max(duration, 0.01)) { editing in
                if editing { scrubbing = true; resumeAfterScrub = playing; pausePlayback() }
                else { finishScrubbing() }
            }.tint(Palette.yellow).accessibilityLabel("Playback position")
            Text(timeLabel(duration)).font(.caption.monospacedDigit().weight(.semibold))
        }
        .padding(.leading, 4).padding(.trailing, Space.md).frame(minHeight: 52).glass()
        .foregroundStyle(.white)
        .padding(Space.sm)
        .environment(\.colorScheme, .dark)
    }

    private func toggle() {
        guard let player else { return }
        transportFeedback += 1
        if playing { pausePlayback() } else { beginPlayback(player) }
    }
    private func beginPlayback(_ player: AVPlayer) {
        playbackTask?.cancel()
        let token = UUID(); playbackRequest = token
        let needsExclusiveAudio = hasAudio
        playing = true; startingPlayback = true
        playbackTask = Task {
            defer { if playbackRequest == token { startingPlayback = false } }
            if progress >= duration - 0.05 { await player.seek(to: .zero); progress = 0 }
            guard playing, playbackRequest == token, phase == .active, !Task.isCancelled else {
                return
            }
            if needsExclusiveAudio {
                audioOwner = token
                await ClipAudioSession.shared.activate(owner: token)
            } else {
                await ClipAudioSession.shared.prepareAmbient()
            }
            guard playing, playbackRequest == token, self.player === player, phase == .active, !Task.isCancelled else {
                if needsExclusiveAudio { await ClipAudioSession.shared.deactivate(owner: token) }
                return
            }
            player.play()
        }
    }
    private func finishScrubbing() {
        let wanted = resumeAfterScrub
        let position = progress
        let token = playbackRequest
        Task {
            guard let player else { scrubbing = false; return }
            let settled = await player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            scrubbing = false
            if settled, token == playbackRequest, phase == .active { seekFeedback += 1 }
            if wanted, token == playbackRequest, phase == .active { beginPlayback(player) }
        }
    }
    private func pausePlayback() {
        playbackRequest = UUID(); playbackTask?.cancel()
        player?.pause(); playing = false; startingPlayback = false
        if let audioOwner {
            ClipAudioSession.shared.enqueueDeactivate(owner: audioOwner)
        }
    }
    private func teardownPlayback() {
        playbackRequest = UUID(); playbackTask?.cancel()
        let current = player
        player = nil
        current?.pause()
        current?.replaceCurrentItem(with: nil)
        playing = false; startingPlayback = false
        if let audioOwner {
            ClipAudioSession.shared.enqueueDeactivate(owner: audioOwner)
        }
        audioOwner = nil
    }
    private func like() {
        guard onLike() else { return }
        likeFeedback += 1
        withAnimation(reduceMotion ? .linear(duration: 0.1) : .spring(response: 0.3, dampingFraction: 0.6)) { pulse = true }
        Task { try? await Task.sleep(for: .milliseconds(650)); withAnimation(.easeOut(duration: 0.18)) { pulse = false } }
    }
}

private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer?
    func makeUIView(context: Context) -> PlayerSurfaceView { PlayerSurfaceView() }
    func updateUIView(_ view: PlayerSurfaceView, context: Context) { view.videoLayer.player = player }
    static func dismantleUIView(_ view: PlayerSurfaceView, coordinator: ()) { view.videoLayer.player = nil }
}
private final class PlayerSurfaceView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var videoLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    override init(frame: CGRect) { super.init(frame: frame); videoLayer.videoGravity = .resizeAspectFill }
    required init?(coder: NSCoder) { fatalError() }
}

// The same muted desk footage as the landing page, confined to the intro's viewfinder.
struct DeskLoop: UIViewRepresentable {
    let playing: Bool

    final class Coordinator {
        let player = AVQueuePlayer()
        var loop: AVPlayerLooper?
        init() {
            player.isMuted = true
            if let url = Bundle.main.url(forResource: "desk-loop", withExtension: "mp4") {
                loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let view = PlayerSurfaceView()
        view.videoLayer.player = context.coordinator.player
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {
        let player = context.coordinator.player
        if playing { player.play() } else { player.pause() }
    }
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.player.pause()
        coordinator.loop?.disableLooping()
    }
}
