import SwiftUI
import SwiftData
import AVKit
import ImageIO
import UniformTypeIdentifiers

// Decoded at display size off the main thread and kept for reuse.
enum ThumbnailCache {
    private static let cache: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.countLimit = 80
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()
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
        if let image {
            let cost = Int(image.size.width * image.scale * image.size.height * image.scale * 4)
            cache.setObject(image, forKey: url as NSURL, cost: max(1, cost))
        }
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

// One day's finished sessions, joined into a single video.
struct DayClipView: View {
    @Query private var started: [FocusSession]
    init(day: Date) {
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        _started = Query(filter: #Predicate<FocusSession> { $0.startedAt >= start && $0.startedAt < end },
                         sort: \FocusSession.startedAt, order: .reverse)
    }
    var body: some View { ClipDetailView(sessions: started.filter { $0.endedAt != nil }, isDay: true) }
}

struct ClipPlayerSurface<Rail: View>: View {
    let source: ClipPreviewSource
    var liked = false
    var title = ""
    var appleMusic: ClipMusicSelection?
    var pauseToken: UUID?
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
    @State private var soundtrack = ClipMusicPlayer()
    @State private var playbackTask: Task<Void, Never>?
    @State private var playbackRequest = UUID()
    @State private var scrubbing = false
    @State private var resumeAfterScrub = false
    @State private var skipSoundtrack = false
    @State private var startingPlayback = false
    @State private var audioOwner: UUID?
    var body: some View {
        VStack(spacing: Space.sm) {
            ZStack(alignment: .bottom) {
                screen
                transport
            }
            .overlay(alignment: .bottomTrailing) { rail.padding(.trailing, Space.sm).padding(.bottom, 76) }
            .frame(maxWidth: .infinity).aspectRatio(0.7, contentMode: .fit).frame(maxHeight: 620)
            if let playbackError { Text(playbackError).font(.footnote).foregroundStyle(Palette.secondary) }
            if let error = soundtrack.error { Text(error).font(.footnote).foregroundStyle(Palette.secondary) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: likeFeedback)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: transportFeedback)
        .sensoryFeedback(.selection, trigger: seekFeedback)
        .task(id: source.id) {
            pausePlayback(); progress = 0; playbackError = nil; skipSoundtrack = false
            let asset = source.asset
            do {
                duration = try await asset.load(.duration).seconds
                guard !Task.isCancelled else { return }
                let item = AVPlayerItem(asset: asset)
                player = AVPlayer(playerItem: item)
                player?.isMuted = appleMusic != nil
                while !Task.isCancelled {
                    if let player {
                        let value = player.currentTime().seconds
                        if value.isFinite, !scrubbing, !startingPlayback { progress = min(max(0, value), duration) }
                        if duration > 0, progress >= duration - 0.03, playing, !startingPlayback, !scrubbing {
                            pausePlayback()
                        }
                        if item.status == .failed { playbackError = "動画を再生できませんでした。"; pausePlayback() }
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }
            } catch { playbackError = "動画を開けませんでした。" }
        }
        .onDisappear { pausePlayback() }
        .onChange(of: phase) { _, new in if new != .active { pausePlayback() } }
        .onChange(of: pauseToken) { _, _ in pausePlayback() }
        .onChange(of: appleMusic) { _, _ in pausePlayback(); player?.isMuted = appleMusic != nil; skipSoundtrack = false }
    }

    private var screen: some View {
        ZStack {
            PlayerLayerView(player: player)
            if soundtrack.preparing { ProgressView().tint(.white).scaleEffect(1.4).allowsHitTesting(false) }
            else if !playing {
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
        .accessibilityElement(children: .ignore).accessibilityLabel("動画")
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(playing ? "再生中" : "一時停止")
        .accessibilityAction { toggle() }
        .accessibilityAction(named: "いいね") { like() }
        .accessibilityIdentifier("clipPlayer")
    }

    // Playback controls float on the video as one glass bar.
    private var transport: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if appleMusic != nil {
                Button { soundtrack.stop(); skipSoundtrack = true } label: {
                    Label("曲をスキップ", systemImage: "forward.end.fill").font(.caption.bold())
                        .padding(.horizontal, 14).frame(minHeight: 44).glass(interactive: true)
                }.buttonStyle(.plain).accessibilityIdentifier("skipClipMusic")
            }
            HStack(spacing: 10) {
                Button { toggle() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.body.bold())
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .frame(width: 44, height: 44).contentShape(.circle)
                }.buttonStyle(.plain).accessibilityLabel(playing ? "一時停止" : "再生")
                Slider(value: $progress, in: 0...max(duration, 0.01)) { editing in
                    if editing { scrubbing = true; resumeAfterScrub = playing; pausePlayback() }
                    else { finishScrubbing() }
                }.tint(Palette.yellow).accessibilityLabel("再生位置")
                Text(timeLabel(duration)).font(.caption.monospacedDigit().weight(.semibold))
            }
            .padding(.leading, 4).padding(.trailing, Space.md).frame(minHeight: 52).glass()
        }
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
        audioOwner = token
        playing = true; startingPlayback = true
        playbackTask = Task {
            defer { if playbackRequest == token { startingPlayback = false } }
            if progress >= duration - 0.05 { await player.seek(to: .zero); progress = 0; skipSoundtrack = false }
            guard playing, playbackRequest == token, phase == .active, !Task.isCancelled else { return }
            await ClipAudioSession.shared.activate(owner: token)
            guard playing, playbackRequest == token, self.player === player, phase == .active, !Task.isCancelled else {
                await ClipAudioSession.shared.deactivate(owner: token); return
            }
            if let appleMusic, !skipSoundtrack { await soundtrack.play(appleMusic, videoTime: progress) }
            guard playing, playbackRequest == token, self.player === player, phase == .active, !Task.isCancelled else {
                await ClipAudioSession.shared.deactivate(owner: token); return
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
        player?.pause(); playing = false; startingPlayback = false; soundtrack.stop()
        if let owner = audioOwner { Task { await ClipAudioSession.shared.deactivate(owner: owner) } }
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
}
private final class PlayerSurfaceView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var videoLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    override init(frame: CGRect) { super.init(frame: frame); videoLayer.videoGravity = .resizeAspectFill }
    required init?(coder: NSCoder) { fatalError() }
}

struct ClipShareItem: Identifiable { let id = UUID(); let url: URL }
struct ClipShareSheet: UIViewControllerRepresentable {
    let url: URL
    let caption: String
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url, caption], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ClipDetailView: View {
    let sessions: [FocusSession]
    var isDay = false
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previewSource: ClipPreviewSource?
    @State private var exportedShareURL: URL?
    @State private var caption = ""
    @State private var captionSave: UUID?
    @State private var music: String?
    @State private var appleMusic: ClipMusicSelection?
    @State private var choosingAppleMusic = false
    @State private var chooseFileAfterPicker = false
    @State private var pauseToken = UUID()
    @State private var choosingMusic = false
    @State private var working = false
    @State private var error: String?
    @State private var share: ClipShareItem?
    @State private var temporaryFiles: [URL] = []
    @State private var confirmDelete = false
    @State private var preparation: Task<Void, Never>?
    @State private var audioImport: Task<Void, Never>?
    @State private var previewRequest = UUID()
    @State private var heartFeedback = 0
    private func computeClips(existingFiles: Set<String> = ClipFiles.existingFileNames()) -> [FocusSession] {
        sessions.filter { $0.videoFile.map(existingFiles.contains) == true }.sorted(by: FocusSession.dayOrder)
    }
    private var clips: [FocusSession] { computeClips() }
    private var seconds: Double { sessions.reduce(0) { $0 + $1.activeSeconds } }
    var dayAnchor: FocusSession? { FocusSession.dayAnchor(in: sessions) }
    private var liked: Bool { isDay ? dayAnchor?.dayClipLiked == true : sessions.first?.clipLiked == true }
    private var creationState: String? { sessions.first?.clipState }
    private var title: String {
        guard let date = sessions.first?.startedAt else { return "動画" }
        if Calendar.current.isDateInToday(date) { return isDay ? "今日の動画" : "今日" }
        return date.formatted(.dateTime.month().day().weekday().locale(Locale(identifier: "ja_JP")))
    }
    private var storedCaption: String {
        isDay ? dayAnchor?.dayCaption ?? ClipCaption.day(subjects: sessions.map(\.clipSubject)) : sessions.first?.displayCaption ?? ""
    }

    var body: some View {
        let existingFiles = ClipFiles.existingFileNames()
        let currentClips = computeClips(existingFiles: existingFiles)
        let firstThumbURL = currentClips.first?.thumbnailFile.flatMap { existingFiles.contains($0) ? ClipFiles.url($0) : nil }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                HStack(alignment: .firstTextBaseline) {
                    Text(clipDuration(seconds)).font(.display(44)).tracking(-1)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Spacer()
                    if !isDay, !currentClips.isEmpty { subjectMenu }
                }
                if let previewSource {
                    ClipPlayerSurface(source: previewSource, liked: liked, title: isDay ? "" : caption,
                                      appleMusic: appleMusic, pauseToken: pauseToken, onLike: { setLiked(true) }) { rail }
                } else {
                    ZStack {
                        ClipThumbnail(url: firstThumbURL)
                        if working || creationState == "creating" {
                            VStack(spacing: Space.sm) {
                                ProgressView().tint(.white)
                                Text("動画をつくっています").font(.subheadline.bold()).foregroundStyle(.white)
                            }.padding(Space.lg).glass(in: RoundedRectangle(cornerRadius: Radius.lg)).environment(\.colorScheme, .dark)
                        } else {
                            Text(!currentClips.isEmpty ? "動画を開けませんでした" : creationState == "failed" ? "動画を保存できませんでした" : "動画なし")
                                .font(.subheadline.bold()).padding(.horizontal, Space.md).frame(minHeight: 44).glass()
                        }
                    }.frame(height: 320).clipShape(.rect(cornerRadius: Radius.xl))
                        .overlay(alignment: .bottomTrailing) { if !currentClips.isEmpty { rail.padding(Space.sm) } }
                }
                if !currentClips.isEmpty {
                    if isDay {
                        ScrollView(.horizontal) {
                            HStack(spacing: 10) {
                                ForEach(currentClips) { session in
                                    let subject = session.clipSubject == .unknown ? "記録" : session.clipSubject.label
                                    NavigationLink { ClipDetailView(sessions: [session]) } label: {
                                        Text("\(subject) \(session.durationLabel)")
                                            .font(.subheadline.bold()).padding(.horizontal, Space.md).frame(minHeight: 44)
                                            .background(Palette.subject(session.clipSubject), in: Capsule()).foregroundStyle(Palette.onTint)
                                    }.buttonStyle(TactileSelection())
                                        .accessibilityLabel("\(subject)、\(session.durationLabel)")
                                }
                            }
                        }.scrollIndicators(.hidden).scrollClipDisabled()
                    }
                    captionField
                    if music != nil || appleMusic != nil { soundtrackRow }
                    if appleMusic == nil {
                        Button { prepareShare() } label: {
                            Label(working ? "準備中…" : "共有", systemImage: "square.and.arrow.up")
                        }.buttonStyle(PrimaryButton()).disabled(working || previewSource == nil).accessibilityIdentifier("shareClip")
                    } else {
                        Label("Apple Musicの曲つきは共有できません。曲を外すと共有できます。", systemImage: "square.and.arrow.up.trianglebadge.exclamationmark")
                            .font(.footnote).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Palette.secondary)
                    if !currentClips.isEmpty { Button("もう一度") { preparePreview() }.font(.subheadline.bold()).tapTarget() }
                }
                if !isDay, let session = sessions.first { recordStrip(session) }
            }.padding(.horizontal, Space.lg).padding(.bottom, Space.xl).readableContent()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background).navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isDay, sessions.first?.clipState != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu { Button("動画を削除", role: .destructive) { confirmDelete = true } } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("動画のメニュー")
                }
            }
        }
        .task {
            caption = storedCaption
            music = isDay ? dayAnchor?.dayMusicFile : sessions.first?.musicFile
            appleMusic = ClipMusicSelection.decode(isDay ? dayAnchor?.dayAppleMusicData : sessions.first?.appleMusicData)
            preparePreview()
        }
        .onChange(of: sessions.map(\.videoFile)) { _, _ in
            if isDay, dayAnchor?.dayCaption == nil { caption = ClipCaption.day(subjects: sessions.map(\.clipSubject)) }
            preparePreview()
        }
        .onChange(of: caption) { _, value in
            if value.count > 160 { caption = String(value.prefix(160)); return }
            // Loading the stored text is not an edit.
            guard value != storedCaption else { return }
            if isDay { dayAnchor?.dayCaption = value } else { sessions.first?.clipCaption = value }
            captionSave = UUID()
        }
        // Typing stays smooth: write once the keyboard has rested for a moment.
        .task(id: captionSave) {
            guard captionSave != nil, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            persist(); captionSave = nil
        }
        .fileImporter(isPresented: $choosingMusic, allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let url):
                working = true
                preparation?.cancel()
                previewRequest = UUID()
                previewSource = nil
                exportedShareURL = nil
                audioImport = Task {
                    do {
                        let file = try await ClipExporter.importAudio(url)
                        guard !Task.isCancelled else { try? FileManager.default.removeItem(at: ClipFiles.directory.appending(path: file)); return }
                        changeSoundtrack(file: file, selection: nil)
                    } catch {
                        self.error = (error as? ClipError)?.errorDescription ?? "音源を読み込めませんでした。"
                        working = false
                    }
                }
            case .failure: self.error = "音源を読み込めませんでした。"
            }
        }
        .sheet(isPresented: $choosingAppleMusic, onDismiss: {
            if chooseFileAfterPicker { chooseFileAfterPicker = false; choosingMusic = true }
        }) {
            AppleMusicPickerView(current: appleMusic, videoDuration: clips.reduce(0) { $0 + ($1.videoSeconds ?? 0) }) { selection in
                if changeSoundtrack(file: nil, selection: selection) { choosingAppleMusic = false }
            } onChooseFile: { chooseFileAfterPicker = true; choosingAppleMusic = false }
        }
        .sheet(item: $share) { item in ClipShareSheet(url: item.url, caption: caption) }
        .confirmationDialog("動画を削除？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("動画を削除", role: .destructive) { deleteClip() }
        } message: { Text("時間と教科の記録は残ります。") }
        .onDisappear {
            if captionSave != nil { persist(); captionSave = nil }
            preparation?.cancel()
            audioImport?.cancel()
            for file in temporaryFiles { try? FileManager.default.removeItem(at: file) }
            temporaryFiles = []
        }
    }

    // Like, music and subject sit on the video, where a thumb already is.
    private var rail: some View {
        GlassEffectContainer {
            VStack(spacing: 10) {
                Button {
                    if setLiked(!liked) { heartFeedback += 1 }
                } label: {
                    railIcon(liked ? "heart.fill" : "heart", active: liked)
                }.buttonStyle(.plain).sensoryFeedback(.impact(weight: .light), trigger: heartFeedback)
                    .accessibilityLabel(liked ? "いいねを取り消す" : "いいね").accessibilityIdentifier("clipLike")
                    .accessibilityValue(liked ? "オン" : "オフ")
                Button { pauseToken = UUID(); choosingAppleMusic = true } label: {
                    railIcon("music.note", active: music != nil || appleMusic != nil)
                }.buttonStyle(.plain)
                    .accessibilityLabel(music == nil && appleMusic == nil ? "曲を選ぶ" : "曲を変更").accessibilityIdentifier("chooseClipMusic")
            }
        }.environment(\.colorScheme, .dark)
    }
    private var subjectMenu: some View {
        let current = sessions.first?.clipSubject ?? .unknown
        return Menu {
            ForEach(Subject.allCases, id: \.self) { subject in
                Button {
                    sessions.first?.plannedSubject = subject.rawValue
                    sessions.first?.clipCaption = nil
                    caption = sessions.first?.suggestedCaption ?? ""
                    persist()
                } label: {
                    if sessions.first?.plannedSubject == subject.rawValue { Label(subject == .unknown ? "未指定" : subject.label, systemImage: "checkmark") }
                    else { Text(subject == .unknown ? "未指定" : subject.label) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: current.symbol).font(.footnote.bold())
                Text(current == .unknown ? "教科" : current.label).font(.subheadline.bold())
                Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(Palette.onTint.opacity(0.6))
            }
            .foregroundStyle(Palette.onTint).padding(.horizontal, 14).frame(minHeight: 44)
            .background(Palette.subject(current), in: Capsule())
        }
        .accessibilityLabel("教科、" + (current == .unknown ? "未指定" : current.label)).accessibilityHint("教科を変更")
        .accessibilityIdentifier("editClipSubject")
    }

    private func railIcon(_ symbol: String, active: Bool) -> some View {
        Image(systemName: symbol).font(.body.bold())
            .foregroundStyle(active ? Palette.onYellow : .white)
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            .frame(width: 48, height: 48).contentShape(.circle)
            .glass(tint: active ? Palette.yellow : nil, interactive: true, in: Circle())
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: active)
    }

    // On a single video the memo is the yellow sticker, so the field wears the same colour.
    private var captionField: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(alignment: .top, spacing: Space.sm) {
                Image(systemName: isDay ? "text.bubble" : "character.textbox").font(.body.weight(.semibold))
                    .foregroundStyle(isDay ? Palette.secondary : Palette.onYellow)
                    .frame(width: 32, height: 32).background(isDay ? Palette.background : Palette.yellow, in: .rect(cornerRadius: 10))
                    .accessibilityHidden(true)
                TextField(isDay ? "メモ" : "ステッカーの文字", text: $caption, axis: .vertical).font(.body.weight(.medium))
                    .padding(.vertical, 5)
                    .accessibilityIdentifier("clipCaption")
            }.padding(Space.sm).background(Palette.surface, in: .rect(cornerRadius: Radius.md))
            if caption.count >= 140 {
                Text("\(caption.count) / 160").font(.caption2).monospacedDigit().foregroundStyle(Palette.secondary)
            }
        }
    }

    private var soundtrackRow: some View {
        HStack(spacing: Space.sm) {
            if let appleMusic {
                MusicArtwork(track: appleMusic.track, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(appleMusic.track.title).font(.subheadline.bold()).lineLimit(1)
                    Text(appleMusic.track.artist).font(.caption).foregroundStyle(Palette.secondary).lineLimit(1)
                    Text(appleMusic.rangeLabel).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
                        .accessibilityIdentifier("savedMusicRange")
                }.accessibilityElement(children: .contain)
            } else {
                Image(systemName: "waveform").font(.body.bold()).foregroundStyle(Palette.interactive)
                    .frame(width: 48, height: 48).background(Palette.background, in: .rect(cornerRadius: Radius.sm))
                    .accessibilityHidden(true)
                Text("音声ファイル").font(.subheadline.bold())
            }
            Spacer(minLength: Space.xs)
            Button("外す") { changeSoundtrack(file: nil, selection: nil) }.font(.subheadline.weight(.semibold)).tapTarget()
                .accessibilityIdentifier("removeClipMusic")
        }.padding(Space.sm).background(Palette.surface, in: .rect(cornerRadius: Radius.md))
    }

    // The written record behind this video: score, flow, and a way in to fix it.
    private func recordStrip(_ session: FocusSession) -> some View {
        let summary = session.focusSummary
        let score = summary.score(rating: session.selfRating)
        return NavigationLink { SessionDetailView(session: session, showsClip: false) } label: {
            HStack(spacing: Space.md) {
                VStack(spacing: 0) {
                    Text(score.map(String.init) ?? "--").font(.display(34)).monospacedDigit()
                        .foregroundStyle(score == nil ? Palette.secondary : Palette.ink)
                    Text("スコア").font(.caption2.weight(.semibold)).foregroundStyle(Palette.secondary)
                }.frame(minWidth: 56)
                VStack(alignment: .leading, spacing: Space.xs) {
                    FocusTimeline(session: session, precomputedSummary: summary).frame(height: 14)
                    Text([summary.focusPercent.map { "集中 \($0)%（推定）" }, RatingScale.label(session.selfRating).map { "実感 " + $0 }]
                        .compactMap { $0 }.joined(separator: " · ").ifEmpty("記録を見る"))
                        .font(.caption.weight(.semibold)).foregroundStyle(Palette.secondary)
                }
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.secondary)
            }.padding(Space.md).background(Palette.surface, in: .rect(cornerRadius: Radius.md))
                .foregroundStyle(Palette.ink)
        }.buttonStyle(TactileSelection())
            .accessibilityElement(children: .ignore).accessibilityLabel("記録の詳細")
            .accessibilityValue(score.map { "スコア \($0)" } ?? "スコアなし")
    }

    private func persist() {
        do {
            if isDay {
                let unused = try FocusSession.normalizeDayAnchor(in: sessions, context: context)
                for file in unused { if let url = ClipFiles.existing(file) { try? FileManager.default.removeItem(at: url) } }
            } else {
                try context.save()
            }
        } catch { self.error = "保存できませんでした。" }
    }
    @discardableResult private func setLiked(_ value: Bool) -> Bool {
        if isDay {
            guard dayAnchor != nil else { return false }
            do {
                let unused = try FocusSession.setDayLiked(value, in: sessions, context: context)
                for file in unused { if let url = ClipFiles.existing(file) { try? FileManager.default.removeItem(at: url) } }
                return true
            } catch {
                self.error = "いいねを保存できませんでした。"
                return false
            }
        }
        guard let session = sessions.first else { return false }
        let old = session.clipLiked
        session.clipLiked = value
        do { try context.save(); return true }
        catch {
            session.clipLiked = old
            self.error = "いいねを保存できませんでした。"
            return false
        }
    }
    @discardableResult private func changeSoundtrack(file: String?, selection: ClipMusicSelection?) -> Bool {
        let old = music
        var unusedFiles: [String] = []
        if isDay {
            do {
                unusedFiles = try FocusSession.setDaySoundtrack(file: file, selection: selection, in: sessions, context: context)
            } catch {
                if file != old, let url = ClipFiles.existing(file) { try? FileManager.default.removeItem(at: url) }
                self.error = "保存できませんでした。"; return false
            }
        } else if let session = sessions.first {
            let oldData = session.appleMusicData
            do {
                let data = try selection.map { try JSONEncoder().encode($0) }
                session.musicFile = file; session.appleMusicData = data
                try context.save()
            } catch {
                session.musicFile = old; session.appleMusicData = oldData
                if file != old, let url = ClipFiles.existing(file) { try? FileManager.default.removeItem(at: url) }
                self.error = "保存できませんでした。"; return false
            }
            if old != file, let old { unusedFiles = [old] }
        }
        music = file; appleMusic = selection; pauseToken = UUID()
        exportedShareURL = nil
        for unused in unusedFiles { if let url = ClipFiles.existing(unused) { try? FileManager.default.removeItem(at: url) } }
        preparePreview()
        return true
    }
    private func preparePreview() {
        preparation?.cancel()
        let request = UUID(); previewRequest = request
        let videos = clips.compactMap(\.videoURL)
        previewSource = nil
        exportedShareURL = nil
        guard !videos.isEmpty else { working = false; return }
        if videos.count == 1, music == nil || appleMusic != nil {
            previewSource = .file(videos[0])
            exportedShareURL = videos[0]
            working = false
            return
        }
        working = true; error = nil
        let audio = appleMusic == nil ? ClipFiles.existing(music) : nil
        preparation = Task {
            defer { if previewRequest == request { working = false } }
            do {
                // Play the in-memory composition immediately without waiting for MP4 re-encoding.
                let composition = try await ClipExporter.compose(videos: videos, music: audio)
                guard !Task.isCancelled else { return }
                previewSource = .composition(composition, id: request)
            } catch {
                if !Task.isCancelled {
                    self.error = (error as? ClipError)?.errorDescription ?? "動画を準備できませんでした。"
                }
            }
        }
    }
    private func prepareShare() {
        guard appleMusic == nil, previewSource != nil, !working else { return }
        if let exportedShareURL { share = .init(url: exportedShareURL); return }
        let videos = clips.compactMap(\.videoURL)
        guard !videos.isEmpty else { return }
        if videos.count == 1, music == nil {
            exportedShareURL = videos[0]
            share = .init(url: videos[0])
            return
        }
        working = true; error = nil
        let audio = ClipFiles.existing(music)
        let request = previewRequest
        preparation = Task {
            defer { if previewRequest == request { working = false } }
            do {
                let url = try await ClipExporter.export(videos: videos, music: audio)
                guard !Task.isCancelled else { try? FileManager.default.removeItem(at: url); return }
                temporaryFiles.append(url)
                exportedShareURL = url
                share = .init(url: url)
            } catch {
                if !Task.isCancelled {
                    self.error = (error as? ClipError)?.errorDescription ?? "動画を準備できませんでした。"
                }
            }
        }
    }
    private func deleteClip() {
        guard let session = sessions.first else { return }
        let files = [session.videoURL ?? ClipFiles.existing(ClipFiles.video(session.id).lastPathComponent),
            session.thumbnailURL ?? ClipFiles.existing(ClipFiles.thumbnail(session.id).lastPathComponent),
            ClipFiles.existing(session.musicFile)].compactMap { $0 }
        let old = (session.videoFile, session.thumbnailFile, session.videoSeconds, session.musicFile, session.clipState, session.appleMusicData)
        session.videoFile = nil; session.thumbnailFile = nil; session.videoSeconds = nil; session.musicFile = nil; session.clipState = nil
        session.appleMusicData = nil
        do {
            try context.save()
            for file in files { try? FileManager.default.removeItem(at: file) }
            dismiss()
        } catch {
            session.videoFile = old.0; session.thumbnailFile = old.1; session.videoSeconds = old.2
            session.musicFile = old.3; session.clipState = old.4
            session.appleMusicData = old.5
            self.error = "削除できませんでした。"
        }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
