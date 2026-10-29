import SwiftUI
import SwiftData
import AVKit
import UniformTypeIdentifiers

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
        .task(id: url) { image = url.flatMap { UIImage(contentsOfFile: $0.path) } }
    }
}

struct ClipPlayerSurface: View {
    let url: URL
    var liked = false
    var title = ""
    var appleMusic: ClipMusicSelection?
    var pauseToken: UUID?
    var onLike: () -> Bool = { true }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var player: AVPlayer?
    @State private var playing = false
    @State private var progress: Double = 0
    @State private var duration: Double = 0
    @State private var pulse = false
    @State private var likeFeedback = 0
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
        VStack(spacing: 12) {
            ZStack {
                PlayerLayerView(player: player)
                if soundtrack.preparing { ProgressView().tint(.white).scaleEffect(1.4).allowsHitTesting(false) }
                else if !playing {
                    Image(systemName: "play.fill").font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white).padding(26).background(.black.opacity(0.45), in: Circle())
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
                    Text(title).font(.subheadline.bold()).foregroundStyle(.black)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(Palette.yellow, in: .rect(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white, lineWidth: 3))
                        .rotationEffect(.degrees(-3)).padding(18).allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity).aspectRatio(0.7, contentMode: .fit)
            .background(.black).clipShape(.rect(cornerRadius: 30))
            .contentShape(.rect(cornerRadius: 30))
            .gesture(TapGesture(count: 2).onEnded { like() }
                .exclusively(before: TapGesture().onEnded { toggle() }))
            .accessibilityElement(children: .ignore).accessibilityLabel("動画")
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(playing ? "再生中" : "一時停止")
            .accessibilityAction { toggle() }
            .accessibilityAction(named: "いいね") { like() }
            .accessibilityIdentifier("clipPlayer")
            HStack(spacing: 12) {
                Button { toggle() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 44, height: 44)
                }.accessibilityLabel(playing ? "一時停止" : "再生")
                Slider(value: $progress, in: 0...max(duration, 0.01)) { editing in
                    if editing { scrubbing = true; resumeAfterScrub = playing; pausePlayback() }
                    else { finishScrubbing() }
                }.accessibilityLabel("再生位置")
                Text(timeLabel(duration)).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
            }.tint(Palette.interactive)
            if let playbackError { Text(playbackError).font(.footnote).foregroundStyle(Palette.secondary) }
            if let error = soundtrack.error { Text(error).font(.footnote).foregroundStyle(Palette.secondary) }
            if appleMusic != nil {
                Button { soundtrack.stop(); skipSoundtrack = true } label: { Label("曲をスキップ", systemImage: "forward.end.fill") }
                    .font(.caption.bold()).accessibilityIdentifier("skipClipMusic")
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: likeFeedback)
        .task(id: url) {
            pausePlayback(); progress = 0; playbackError = nil; skipSoundtrack = false
            let asset = AVURLAsset(url: url)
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
    private func toggle() {
        guard let player else { return }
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
            await player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            scrubbing = false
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
    @State private var previewURL: URL?
    @State private var caption = ""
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
    @State private var editingSubject = false
    @State private var confirmDelete = false
    @State private var preparation: Task<Void, Never>?
    @State private var audioImport: Task<Void, Never>?
    @State private var previewRequest = UUID()
    private var clips: [FocusSession] { sessions.filter { $0.videoURL != nil }.sorted { $0.startedAt < $1.startedAt } }
    private var seconds: Double { sessions.reduce(0) { $0 + $1.activeSeconds } }
    private var likeAnchor: FocusSession? { sessions.min { $0.startedAt < $1.startedAt } }
    private var liked: Bool { isDay ? likeAnchor?.dayClipLiked == true : sessions.first?.clipLiked == true }
    private var creationState: String? { sessions.first?.clipState }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .firstTextBaseline) {
                    Text(clipDuration(seconds)).font(.system(.largeTitle, design: .rounded, weight: .black)).tracking(-1)
                    Spacer()
                    if let date = sessions.first?.startedAt { Text(date, format: .dateTime.month().day()).font(.subheadline).foregroundStyle(Palette.secondary) }
                }
                if let previewURL {
                    ClipPlayerSurface(url: previewURL, liked: liked, title: isDay ? "" : sessions.first?.suggestedCaption ?? "",
                        appleMusic: appleMusic, pauseToken: pauseToken) { setLiked(true) }
                } else {
                    ZStack {
                        ClipThumbnail(url: clips.first?.thumbnailURL)
                        if working || creationState == "creating" { ProgressView().tint(Palette.interactive) }
                        else { Text(!clips.isEmpty ? "動画を開けませんでした" : creationState == "failed" ? "動画を保存できませんでした" : "動画なし").font(.subheadline.bold()).padding(16).background(.regularMaterial, in: Capsule()) }
                    }.frame(height: 320).clipShape(.rect(cornerRadius: 30))
                }
                if !clips.isEmpty {
                    if isDay {
                        ScrollView(.horizontal) {
                            HStack(spacing: 10) {
                                ForEach(clips) { session in
                                    NavigationLink { ClipDetailView(sessions: [session]) } label: {
                                        Text("\(session.clipSubject == .unknown ? "記録" : session.clipSubject.label) \(session.durationLabel)")
                                            .font(.subheadline.bold()).padding(.horizontal, 16).padding(.vertical, 12)
                                            .background(Palette.subject(session.clipSubject), in: Capsule()).foregroundStyle(.black)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }.scrollIndicators(.hidden)
                    }
                    HStack(spacing: 12) {
                        if !isDay {
                            Button { editingSubject = true } label: { Label(sessions.first?.suggestedCaption ?? "教科", systemImage: "pencil").font(.subheadline.bold()) }
                                .buttonStyle(.plain).accessibilityIdentifier("editClipSubject")
                        }
                        Spacer()
                        Button { setLiked(!liked) } label: { Image(systemName: liked ? "heart.fill" : "heart").font(.title2).foregroundStyle(liked ? Palette.interactive : Palette.ink).frame(width: 44, height: 44) }
                            .accessibilityLabel(liked ? "いいねを取り消す" : "いいね").accessibilityIdentifier("clipLike")
                            .accessibilityValue(liked ? "オン" : "オフ")
                    }
                    TextField("メモ", text: captionBinding, axis: .vertical).font(.body.weight(.medium))
                        .padding(18).background(Palette.surface, in: .rect(cornerRadius: 20))
                        .accessibilityIdentifier("clipCaption")
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Label("BGM", systemImage: "music.note").font(.headline)
                            Spacer()
                            if music != nil || appleMusic != nil {
                                Button("外す") { changeSoundtrack(file: nil, selection: nil) }.font(.subheadline)
                                    .accessibilityIdentifier("removeClipMusic")
                            }
                            Button(music == nil && appleMusic == nil ? "曲を選ぶ" : "変更") {
                                pauseToken = UUID(); choosingAppleMusic = true
                            }.font(.subheadline.bold()).accessibilityIdentifier("chooseClipMusic")
                        }
                        if let appleMusic {
                            HStack(spacing: 12) {
                                MusicArtwork(track: appleMusic.track, size: 44)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(appleMusic.track.title).font(.subheadline.bold())
                                    Text(appleMusic.track.artist).font(.caption).foregroundStyle(Palette.secondary)
                                    Text(appleMusic.rangeLabel).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary)
                                        .accessibilityIdentifier("savedMusicRange")
                                }
                            }.accessibilityElement(children: .contain)
                        }
                    }.padding(18).background(Palette.surface, in: .rect(cornerRadius: 20))
                    if appleMusic == nil {
                        Button { prepareShare() } label: {
                            Label(working ? "準備中…" : "共有", systemImage: "square.and.arrow.up")
                        }.buttonStyle(PrimaryButton()).disabled(working || previewURL == nil).accessibilityIdentifier("shareClip")
                    }
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Palette.secondary)
                    if !clips.isEmpty { Button("もう一度") { preparePreview() }.font(.subheadline.bold()) }
                }
                if !isDay, let session = sessions.first {
                    DisclosureGroup("記録の詳細") {
                        RatingPicker(rating: Binding(get: { session.selfRating }, set: { session.selfRating = $0; persist() }))
                        FocusReportView(session: session, rating: session.selfRating).padding(.top, 16)
                        NavigationLink("判定を直す") { SessionDetailView(session: session, showsClip: false) }
                    }.font(.subheadline).padding(.top, 8)
                }
            }.padding(22).readableContent()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background).navigationTitle(isDay ? "今日の動画" : "動画")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isDay, sessions.first?.clipState != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu { Button("動画を削除", role: .destructive) { confirmDelete = true } } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                }
            }
        }
        .task {
            caption = isDay ? likeAnchor?.dayCaption ?? ClipCaption.day(subjects: sessions.map(\.clipSubject)) : sessions.first?.displayCaption ?? ""
            music = isDay ? likeAnchor?.dayMusicFile : sessions.first?.musicFile
            appleMusic = ClipMusicSelection.decode(isDay ? likeAnchor?.dayAppleMusicData : sessions.first?.appleMusicData)
            preparePreview()
        }
        .onChange(of: sessions.map(\.videoFile)) { _, _ in
            if isDay, likeAnchor?.dayCaption == nil { caption = ClipCaption.day(subjects: sessions.map(\.clipSubject)) }
            preparePreview()
        }
        .fileImporter(isPresented: $choosingMusic, allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let url):
                working = true
                preparation?.cancel()
                previewRequest = UUID()
                previewURL = nil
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
        .sheet(isPresented: $editingSubject) {
            NavigationStack {
                List(Subject.allCases, id: \.self) { subject in
                    Button(subject == .unknown ? "未指定" : subject.label) {
                        sessions.first?.plannedSubject = subject.rawValue
                        sessions.first?.clipCaption = nil
                        caption = sessions.first?.suggestedCaption ?? ""
                        persist(); editingSubject = false
                    }.foregroundStyle(Palette.ink)
                }.navigationTitle("教科").toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
            }.fologSheet()
        }
        .confirmationDialog("動画を削除？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("動画を削除", role: .destructive) { deleteClip() }
        } message: { Text("時間と教科の記録は残ります。") }
        .onDisappear {
            preparation?.cancel()
            audioImport?.cancel()
            for file in temporaryFiles { try? FileManager.default.removeItem(at: file) }
            temporaryFiles = []
        }
    }
    private func persist() { do { try context.save() } catch { self.error = "保存できませんでした。" } }
    private var captionBinding: Binding<String> {
        Binding(get: { caption }, set: { value in
            caption = String(value.prefix(160))
            if isDay { likeAnchor?.dayCaption = caption } else { sessions.first?.clipCaption = caption }
            persist()
        })
    }
    @discardableResult private func setLiked(_ value: Bool) -> Bool {
        guard let session = isDay ? likeAnchor : sessions.first else { return false }
        let old = isDay ? session.dayClipLiked : session.clipLiked
        if isDay { session.dayClipLiked = value } else { session.clipLiked = value }
        do { try context.save(); return true }
        catch {
            if isDay { session.dayClipLiked = old } else { session.clipLiked = old }
            self.error = "いいねを保存できませんでした。"
            return false
        }
    }
    @discardableResult private func changeSoundtrack(file: String?, selection: ClipMusicSelection?) -> Bool {
        let old = music
        if let session = isDay ? likeAnchor : sessions.first {
            let oldData = isDay ? session.dayAppleMusicData : session.appleMusicData
            do {
                let data = try selection.map { try JSONEncoder().encode($0) }
                if isDay { session.dayMusicFile = file; session.dayAppleMusicData = data }
                else { session.musicFile = file; session.appleMusicData = data }
                try context.save()
            }
            catch {
                if isDay { session.dayMusicFile = old; session.dayAppleMusicData = oldData }
                else { session.musicFile = old; session.appleMusicData = oldData }
                if file != old, let url = ClipFiles.existing(file) { try? FileManager.default.removeItem(at: url) }
                self.error = "保存できませんでした。"; return false
            }
        }
        music = file; appleMusic = selection; pauseToken = UUID()
        if old != file, let oldURL = ClipFiles.existing(old) { try? FileManager.default.removeItem(at: oldURL) }
        preparePreview()
        return true
    }
    private func preparePreview() {
        preparation?.cancel()
        let request = UUID(); previewRequest = request
        let videos = clips.compactMap(\.videoURL)
        previewURL = nil
        guard !videos.isEmpty else { working = false; return }
        if videos.count == 1, music == nil || appleMusic != nil { previewURL = videos[0]; working = false; return }
        working = true; error = nil
        let audio = appleMusic == nil ? ClipFiles.existing(music) : nil
        preparation = Task {
            defer { if previewRequest == request { working = false } }
            do {
                let url = try await ClipExporter.export(videos: videos, music: audio)
                guard !Task.isCancelled else { try? FileManager.default.removeItem(at: url); return }
                temporaryFiles.append(url); previewURL = url
            } catch {
                if !Task.isCancelled {
                    self.error = (error as? ClipError)?.errorDescription ?? "動画を準備できませんでした。"
                }
            }
        }
    }
    private func prepareShare() {
        guard appleMusic == nil, let previewURL, !working else { return }
        share = .init(url: previewURL)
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
