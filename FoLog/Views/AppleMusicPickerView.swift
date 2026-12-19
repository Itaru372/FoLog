import SwiftUI
import MusicKit

struct MusicArtwork: View {
    let track: AppleMusicTrack
    var size: CGFloat = 52
    var body: some View {
        AsyncImage(url: track.artworkURL) { image in image.resizable().scaledToFill() } placeholder: {
            Palette.surface.overlay { Image(systemName: "music.note").foregroundStyle(Palette.interactive) }
        }.frame(width: size, height: size).clipShape(.rect(cornerRadius: 12)).accessibilityHidden(true)
    }
}

struct AppleMusicPickerView: View {
    var current: ClipMusicSelection?
    var videoDuration: Double
    let onSave: (ClipMusicSelection) -> Void
    let onChooseFile: () -> Void
    @State private var catalog = AppleMusicCatalog()
    @State private var query = ""
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                if let current {
                    Section("選んだ曲") { songLink(current.track, selection: current) }
                }
                if catalog.authorization == .authorized {
                    Section(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "日本で人気" : "検索結果") {
                        if catalog.loading { ProgressView().frame(maxWidth: .infinity).padding() }
                        else if let error = catalog.error {
                            Text(error).font(.subheadline).foregroundStyle(Palette.secondary)
                            Button("もう一度") { Task { await catalog.load(query: query) } }
                        } else if catalog.songs.isEmpty {
                            Text(query.isEmpty ? "曲がありません" : "見つかりませんでした").foregroundStyle(Palette.secondary)
                        } else {
                            ForEach(catalog.songs) { songLink($0, selection: nil) }
                        }
                    }
                } else {
                    Section {
                        if catalog.authorization == .notDetermined {
                            Button("Apple Musicを使う", systemImage: "music.note") {
                                Task { await catalog.authorize(); await catalog.load(query: query) }
                            }.disabled(catalog.authorizing).accessibilityIdentifier("authorizeAppleMusic")
                        } else if catalog.authorization == .denied {
                            Text("Apple Musicへのアクセスを許可してください。").font(.subheadline)
                            Button("設定を開く") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }.accessibilityIdentifier("musicSettings")
                        } else { Text("Apple Musicを利用できません。").font(.subheadline) }
                    }
                }
                Section { Button("ファイルから", systemImage: "folder") { onChooseFile() } }
            }
            .navigationTitle("曲を選ぶ").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "曲・アーティスト")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
            .task(id: query) {
                catalog.cancel()
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                await catalog.load(query: query)
            }
            .onChange(of: phase) { _, phase in
                guard phase == .active else { return }
                catalog.checkAuthorization()
                Task { await catalog.load(query: query) }
            }
            .onDisappear { catalog.cancel() }
        }.tint(Palette.interactive).fologSheet()
    }
    private func songLink(_ track: AppleMusicTrack, selection: ClipMusicSelection?) -> some View {
        NavigationLink {
            MusicExcerptEditor(track: track, initial: selection ?? (current?.track.id == track.id ? current : nil),
                videoDuration: videoDuration, onSave: onSave)
        } label: {
            HStack(spacing: 12) {
                MusicArtwork(track: track)
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title).font(.body.bold()).foregroundStyle(Palette.ink)
                    Text(track.artist).font(.caption).foregroundStyle(Palette.secondary)
                    if let selection { Text(selection.rangeLabel).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondary) }
                }.lineLimit(2)
            }.padding(.vertical, 4)
        }.accessibilityIdentifier("musicTrack-\(track.id)")
    }
}

struct MusicExcerptEditor: View {
    let track: AppleMusicTrack
    var initial: ClipMusicSelection?
    var videoDuration: Double
    let onSave: (ClipMusicSelection) -> Void
    @State private var start: Double = 0
    @State private var end: Double = 1
    @State private var playback = ClipMusicPlayer()
    @State private var playbackTask: Task<Void, Never>?
    @State private var audioOwner: UUID?
    @Environment(\.scenePhase) private var phase
    private var limit: Double { max(1, floor(track.duration)) }
    private var selection: ClipMusicSelection { .init(track: track, start: start, end: end) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                HStack(spacing: Space.md) {
                    MusicArtwork(track: track, size: 88)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.title).font(.title3.bold())
                        Text(track.artist).font(.subheadline).foregroundStyle(Palette.secondary)
                        if let url = track.musicURL { Link("Apple Music", destination: url).font(.caption.bold()).tapTarget() }
                    }
                }
                VStack(alignment: .leading, spacing: Space.xl) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("使う範囲").font(.headline)
                        Spacer()
                        Text(selection.rangeLabel).font(.system(.title2, design: .rounded, weight: .black)).monospacedDigit()
                            .accessibilityIdentifier("musicRange")
                    }
                    timeControl("開始", id: "musicStart", value: Binding(get: { start }, set: {
                        start = min(max(0, $0.rounded()), end - 1); stop()
                    }), bounds: 0...max(0, end - 1))
                    timeControl("終了", id: "musicEnd", value: Binding(get: { end }, set: {
                        end = max(min(limit, $0.rounded()), start + 1); stop()
                    }), bounds: min(limit, start + 1)...limit)
                }.padding(Space.lg).background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                GlassEffectContainer {
                    HStack(spacing: Space.sm) {
                        Button {
                            if playback.isPlaying || playback.preparing { stop() }
                            else { play(whole: false) }
                        } label: {
                            Label(playback.preparing ? "準備中…" : playback.isPlaying ? "一時停止" : "再生",
                                systemImage: playback.isPlaying ? "pause.fill" : "play.fill")
                        }.buttonStyle(SecondaryButton()).accessibilityIdentifier("previewMusic")
                        Button { stop() } label: {
                            Image(systemName: "stop.fill").font(.body.bold())
                                .frame(width: 52, height: 52).glass(interactive: true, in: Circle())
                        }.buttonStyle(.plain).accessibilityLabel("スキップ").accessibilityIdentifier("skipMusic")
                    }
                }
                Button("曲を聴く", systemImage: "music.note") { play(whole: true) }.font(.subheadline.bold()).tapTarget()
                    .accessibilityIdentifier("playWholeSong")
                if let error = playback.error { Text(error).font(.footnote).foregroundStyle(Palette.secondary) }
            }.padding(Space.xl).readableContent()
        }.background(Palette.background)
        .navigationTitle("曲の設定").navigationBarTitleDisplayMode(.inline)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            Button("使う") { stop(); onSave(selection) }.buttonStyle(PrimaryButton()).disabled(!selection.isValid)
                .accessibilityIdentifier("saveMusic").padding(.horizontal, Space.xl).padding(.vertical, Space.sm).readableContent()
        }
        .task {
            start = initial?.start ?? 0
            end = initial?.end ?? min(limit, max(1, videoDuration.isFinite ? ceil(videoDuration) : 15))
            while !Task.isCancelled {
                playback.refresh()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        .onDisappear { stop() }
        .onChange(of: phase) { _, phase in if phase != .active { stop() } }
    }
    private func timeControl(_ title: String, id: String, value: Binding<Double>, bounds: ClosedRange<Double>) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(musicTime(value.wrappedValue)).font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit().contentTransition(.numericText())
            }
            Slider(value: value, in: bounds.lowerBound...max(bounds.lowerBound + 1, bounds.upperBound), step: 1)
                .tint(Palette.interactive)
                .sensoryFeedback(.selection, trigger: value.wrappedValue)
                .disabled(bounds.upperBound <= bounds.lowerBound)
                .accessibilityLabel(title).accessibilityValue(musicTime(value.wrappedValue)).accessibilityIdentifier(id)
        }
    }
    private func play(whole: Bool) {
        stop()
        let owner = UUID(); audioOwner = owner
        let excerpt = whole ? ClipMusicSelection(track: track, start: 0, end: track.duration) : selection
        playbackTask = Task {
            await ClipAudioSession.shared.activate(owner: owner)
            guard !Task.isCancelled, phase == .active else {
                await ClipAudioSession.shared.deactivate(owner: owner); return
            }
            await playback.play(excerpt, repeating: false)
        }
    }
    private func stop() {
        playbackTask?.cancel(); playback.stop()
        if let owner = audioOwner { Task { await ClipAudioSession.shared.deactivate(owner: owner) } }
        audioOwner = nil
    }
}
