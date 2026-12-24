import SwiftUI
import SwiftData
import AVKit
import UniformTypeIdentifiers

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
    @Environment(AIModelInstaller.self) private var installer
    @Environment(SocialService.self) private var social
    @Environment(VideoShareService.self) private var videoShare
    let sessions: [FocusSession]
    var isDay = false
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var previewSource: ClipPreviewSource?
    @State private var exportedShareURL: URL?
    @State private var caption = ""
    @State private var captionSave: UUID?
    @State private var music: String?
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
    @State private var containerSize = CGSize.zero
    @State private var showSendToFriend = false
    private var previewing: Bool {
        #if DEBUG
        LaunchFlags.isDesignPreview
        #else
        false
        #endif
    }
    private var canSendToFriend: Bool {
        !isDay && clips.first?.videoURL != nil && ((social.userID != nil && videoShare.supported) || previewing)
    }
    private var clips: [FocusSession] { sessions.filter { $0.videoURL != nil }.sorted { $0.startedAt < $1.startedAt } }
    private var seconds: Double { sessions.reduce(0) { $0 + $1.activeSeconds } }
    private var likeAnchor: FocusSession? { sessions.min { $0.startedAt < $1.startedAt } }
    private var liked: Bool { isDay ? likeAnchor?.dayClipLiked == true : sessions.first?.clipLiked == true }
    private var creationState: String? { sessions.first?.clipState }
    private var title: String {
        guard let date = sessions.first?.startedAt else { return String(localized: "Video") }
        if Calendar.current.isDateInToday(date) { return isDay ? String(localized: "Today's Clips") : String(localized: "Today") }
        return date.formatted(.dateTime.month().day().weekday())
    }
    private var storedCaption: String {
        isDay ? likeAnchor?.dayCaption ?? ClipCaption.day(subjects: sessions.map(\.clipSubject)) : sessions.first?.displayCaption ?? ""
    }

    private var isWideStudio: Bool {
        containerSize.width >= 820 && containerSize.width > containerSize.height && !typeSize.isAccessibilitySize
    }
    private var playerMaxHeight: CGFloat {
        guard containerSize.height > 0 else { return 620 }
        if isWideStudio { return min(640, max(360, containerSize.height - 56)) }
        return min(600, max(320, containerSize.height * 0.58))
    }

    var body: some View {
        ScrollView {
            Group {
                if isWideStudio {
                    HStack(alignment: .top, spacing: Space.xl) {
                        playerPane.frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: Space.md) {
                            headerSection
                            detailsPane
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, minHeight: max(0, containerSize.height - Space.xl * 2), alignment: .center)
                } else {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        headerSection
                        playerPane
                        detailsPane
                    }
                }
            }
            .padding(.horizontal, Space.lg).padding(.bottom, Space.xl)
            .readableContent(maxWidth: isWideStudio ? 1040 : 640)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { containerSize = $0 }
        .scrollDismissesKeyboard(.interactively)
        .toolbarVisibility(.hidden, for: .tabBar)
        .background(Palette.background).navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isDay, sessions.first?.clipState != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu { Button("Delete Video", role: .destructive) { confirmDelete = true } } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("Video menu")
                        .confirmationDialog("Delete video?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete Video", role: .destructive) { deleteClip() }
                        } message: { Text("Your time and subject log will stay saved.") }
                }
            }
        }
        .task {
            caption = storedCaption
            music = isDay ? likeAnchor?.dayMusicFile : sessions.first?.musicFile
            preparePreview()
        }
        .onChange(of: sessions.map(\.videoFile)) { _, _ in
            if isDay, likeAnchor?.dayCaption == nil { caption = ClipCaption.day(subjects: sessions.map(\.clipSubject)) }
            preparePreview()
        }
        .onChange(of: caption) { _, value in
            if value.count > 160 { caption = String(value.prefix(160)); return }
            // Loading the stored text is not an edit.
            guard value != storedCaption else { return }
            if isDay { likeAnchor?.dayCaption = value } else { sessions.first?.clipCaption = value }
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
                        changeSoundtrack(file: file)
                    } catch {
                        self.error = ClipError.userMessage(for: error, fallback: String(localized: "Couldn't load the audio file."))
                        working = false
                    }
                }
            case .failure: self.error = String(localized: "Couldn't load the audio file.")
            }
        }
        .sheet(item: $share) { item in
            ClipShareSheet(url: item.url, caption: caption)
                .presentationDetents([.medium, .large])
        }
        .fullScreenCover(isPresented: $showSendToFriend) {
            if let session = sessions.first, let url = clips.first?.videoURL {
                SendVideoShareDialog(videoURL: url, thumbnailURL: clips.first?.thumbnailURL, subject: session.clipSubject,
                                     caption: caption, recordedAt: session.startedAt, focusLabel: clipDuration(seconds))
            }
        }
        .onDisappear {
            if captionSave != nil { persist(); captionSave = nil }
            preparation?.cancel()
            audioImport?.cancel()
            for file in temporaryFiles { try? FileManager.default.removeItem(at: file) }
            temporaryFiles = []
        }
    }

    private var stackHeader: Bool { typeSize >= .xxLarge || clipDuration(seconds).count > 6 }
    private var headerSection: some View {
        let headerLayout = layout(stacked: stackHeader)
        return headerLayout {
            Text(clipDuration(seconds)).font(.display(44)).tracking(-1)
                .lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
            if !clips.isEmpty {
                if isDay { dayClips }
                else {
                    if !stackHeader { Spacer(minLength: 0) }
                    subjectMenu
                }
            }
        }
    }
    @ViewBuilder private var playerPane: some View {
        if let previewSource {
            ClipPlayerSurface(source: previewSource, liked: liked, title: isDay ? "" : caption,
                              pauseToken: pauseToken, maxHeight: playerMaxHeight, onLike: { setLiked(true) }) { rail }
        } else {
            ZStack {
                ClipThumbnail(url: clips.first?.thumbnailURL)
                if working || creationState == "creating" {
                    VStack(spacing: Space.sm) {
                        ProgressView().tint(.white)
                        Text("Creating video").font(.subheadline.bold()).foregroundStyle(.white)
                    }.padding(Space.lg).glass(in: RoundedRectangle(cornerRadius: Radius.lg)).environment(\.colorScheme, .dark)
                } else {
                    Text(!clips.isEmpty ? String(localized: "Couldn't open the video") : creationState == "failed" ? String(localized: "Couldn't save the video") : String(localized: "No video"))
                        .font(.subheadline.bold()).padding(.horizontal, Space.md).frame(minHeight: 44).glass()
                }
            }.frame(height: 320).clipShape(.rect(cornerRadius: Radius.xl))
                .overlay(alignment: .bottomTrailing) { if !clips.isEmpty { rail.padding(Space.sm) } }
        }
    }
    @ViewBuilder private var detailsPane: some View {
        if !clips.isEmpty {
            captionField
            let stacked = typeSize >= .xxLarge
            let actionLayout = layout(stacked: stacked)
            if canSendToFriend {
                // Friends first: the cobalt action leads, the system share sheet rides alongside.
                actionLayout {
                    Button { pauseToken = UUID(); setSocialDialog($showSendToFriend, true) } label: {
                        Label("Send to a Friend", systemImage: "paperplane.fill")
                    }.buttonStyle(PrimaryButton()).accessibilityIdentifier("sendClipToFriend")
                    if stacked { shareButton } else { compactShareButton }
                }
                if music != nil { soundtrackRow }
            } else {
                actionLayout {
                    if music != nil { soundtrackRow }
                    shareButton
                }
            }
        }
        if let error {
            Text(error).font(.footnote).foregroundStyle(Palette.secondary)
            if !clips.isEmpty { Button("Try Again") { preparePreview() }.font(.subheadline.bold()).tapTarget() }
        }
        if !isDay, let session = sessions.first { recordStrip(session) }
    }
    @ViewBuilder private var shareButton: some View {
        let button = Button { prepareShare() } label: {
            Label(working ? String(localized: "Preparing…") : String(localized: "Share"), systemImage: "square.and.arrow.up")
        }
        Group {
            if canSendToFriend { button.buttonStyle(SecondaryButton()) } else { button.buttonStyle(PrimaryButton()) }
        }.disabled(working || previewSource == nil).accessibilityIdentifier("shareClip")
    }
    private var compactShareButton: some View {
        Button { prepareShare() } label: {
            ZStack {
                if working { ProgressView() }
                else { Image(systemName: "square.and.arrow.up").font(.title3.weight(.semibold)).offset(y: -1) }
            }
            .foregroundStyle(Palette.ink).frame(width: 56, height: 56).contentShape(.circle)
            .glass(interactive: true, in: Circle())
        }.buttonStyle(TactileSelection())
            .disabled(working || previewSource == nil)
            .accessibilityLabel(working ? String(localized: "Preparing…") : String(localized: "Share"))
            .accessibilityIdentifier("shareClip")
    }
    private func layout(stacked: Bool) -> AnyLayout {
        stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.sm))
            : AnyLayout(HStackLayout(spacing: Space.sm))
    }

    private var dayClips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(clips) { session in
                    let subject = session.clipSubject == .unknown ? String(localized: "Log") : session.clipSubject.label
                    NavigationLink { ClipDetailView(sessions: [session]) } label: {
                        Text("\(subject) \(session.durationLabel)")
                            .font(.subheadline.bold()).padding(.horizontal, Space.md).frame(minHeight: 44)
                            .background(Palette.subject(session.clipSubject), in: Capsule()).foregroundStyle(Palette.onTint)
                    }.buttonStyle(TactileSelection())
                        .accessibilityLabel(String(localized: "\(subject), \(session.durationLabel)"))
                }
            }
        }.scrollIndicators(.hidden)
    }

    // Keep playback actions on the video, within thumb reach.
    private var rail: some View {
        GlassEffectContainer {
            VStack(spacing: 10) {
                Button {
                    if setLiked(!liked) { heartFeedback += 1 }
                } label: {
                    railIcon(liked ? "heart.fill" : "heart", active: liked)
                }.buttonStyle(.plain).sensoryFeedback(.impact(weight: .light), trigger: heartFeedback)
                    .accessibilityLabel(liked ? String(localized: "Remove like") : String(localized: "Like")).accessibilityIdentifier("clipLike")
                    .accessibilityValue(liked ? String(localized: "On") : String(localized: "Off"))
                Button { pauseToken = UUID(); choosingMusic = true } label: {
                    railIcon("music.note", active: music != nil)
                }.buttonStyle(.plain)
                    .accessibilityLabel(music == nil ? String(localized: "Choose BGM from files") : String(localized: "Change BGM from files"))
                    .accessibilityIdentifier("chooseClipMusic")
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
                    if sessions.first?.plannedSubject == subject.rawValue { Label(subject == .unknown ? String(localized: "Unspecified") : subject.label, systemImage: "checkmark") }
                    else { Text(subject == .unknown ? String(localized: "Unspecified") : subject.label) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: current.symbol).font(.footnote.bold())
                Text(current == .unknown ? String(localized: "Subject") : current.label).font(.subheadline.bold())
                Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(Palette.onTint.opacity(0.6))
            }
            .foregroundStyle(Palette.onTint).padding(.horizontal, 14).frame(minHeight: 44)
            .background(Palette.subject(current), in: Capsule())
        }
        .accessibilityLabel({
            let name = current == .unknown ? String(localized: "Unspecified") : current.label
            return String(localized: "Subject, \(name)")
        }()).accessibilityHint("Change subject")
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
                TextField(isDay ? String(localized: "Note") : String(localized: "Sticker text"), text: $caption, axis: .vertical).font(.body.weight(.medium))
                    .padding(.vertical, 5)
                    .accessibilityIdentifier("clipCaption")
            }.padding(Space.sm).background(Palette.surface, in: .rect(cornerRadius: Radius.md))
            if caption.count >= 140 {
                Text("\(caption.count) / 160").font(.caption2).monospacedDigit().foregroundStyle(Palette.secondary)
            }
        }
    }

    private var soundtrackRow: some View {
        Button { changeSoundtrack(file: nil) } label: {
            Label("Remove BGM", systemImage: "music.note").frame(minHeight: 56)
        }
        .buttonStyle(SecondaryButton())
        .disabled(working)
        .accessibilityIdentifier("removeClipMusic")
    }

    // The written record behind this video: score, flow, and a way in to fix it.
    private func recordStrip(_ session: FocusSession) -> some View {
        let summary = session.focusSummary
        let availability = summary.scoreAvailability(rating: session.selfRating, modelInstalled: installer.installed)
        let score: Int? = if case .available(let value) = availability { value } else { nil }
        let prompt = String(localized: "Download AI to see your score next time")
        return NavigationLink { SessionDetailView(session: session, showsClip: false) } label: {
            HStack(spacing: Space.md) {
                if availability == .needsModel {
                    Label(prompt, systemImage: "arrow.down.circle")
                        .font(.subheadline.bold()).foregroundStyle(Palette.interactive)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 0) {
                        Text(score.map(String.init) ?? "--").font(.display(34)).monospacedDigit()
                            .foregroundStyle(score == nil ? Palette.secondary : Palette.ink)
                        Text("Score").font(.caption2.weight(.semibold)).foregroundStyle(Palette.supportingText)
                    }.frame(minWidth: 56)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        FocusTimeline(session: session).frame(height: 14)
                        Text([summary.focusPercent.map { String(localized: "Focused \($0)% (est.)") }, RatingScale.label(session.selfRating).map { String(localized: "Feeling: \($0)") }]
                            .compactMap { $0 }.joined(separator: " · ").ifEmpty(String(localized: "View log")))
                            .font(.caption.weight(.semibold)).foregroundStyle(Palette.supportingText)
                    }
                }
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.secondary)
            }.padding(Space.md).background(Palette.surface, in: .rect(cornerRadius: Radius.md))
                .foregroundStyle(Palette.ink)
        }.buttonStyle(TactileSelection())
            .accessibilityElement(children: .ignore).accessibilityLabel("Log details")
            .accessibilityValue(availability == .needsModel ? prompt : score.map { String(localized: "Score \($0)") } ?? String(localized: "No score"))
    }

    private func persist() { do { try context.save() } catch { self.error = String(localized: "Couldn't save.") } }
    @discardableResult private func setLiked(_ value: Bool) -> Bool {
        guard let session = isDay ? likeAnchor : sessions.first else { return false }
        let old = isDay ? session.dayClipLiked : session.clipLiked
        if isDay { session.dayClipLiked = value } else { session.clipLiked = value }
        do { try context.save(); return true }
        catch {
            if isDay { session.dayClipLiked = old } else { session.clipLiked = old }
            self.error = String(localized: "Couldn't save like.")
            return false
        }
    }
    @discardableResult private func changeSoundtrack(file: String?) -> Bool {
        let old = music
        if let session = isDay ? likeAnchor : sessions.first {
            do {
                if isDay { session.dayMusicFile = file }
                else { session.musicFile = file }
                try context.save()
            }
            catch {
                if isDay { session.dayMusicFile = old }
                else { session.musicFile = old }
                if file != old, let url = ClipFiles.existing(file) { try? FileManager.default.removeItem(at: url) }
                self.error = String(localized: "Couldn't save."); return false
            }
        }
        music = file; pauseToken = UUID()
        exportedShareURL = nil
        if old != file, let oldURL = ClipFiles.existing(old) { try? FileManager.default.removeItem(at: oldURL) }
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
        if videos.count == 1, music == nil {
            previewSource = .file(videos[0])
            exportedShareURL = videos[0]
            working = false
            return
        }
        working = true; error = nil
        let audio = ClipFiles.existing(music)
        preparation = Task {
            defer { if previewRequest == request { working = false } }
            do {
                // Play the in-memory composition immediately without waiting for MP4 re-encoding.
                let composition = try await ClipExporter.compose(videos: videos, music: audio)
                guard !Task.isCancelled else { return }
                previewSource = .composition(composition, id: request)
            } catch {
                if !Task.isCancelled {
                    self.error = ClipError.userMessage(for: error, fallback: String(localized: "Couldn't prepare the video."))
                }
            }
        }
    }
    private func prepareShare() {
        guard previewSource != nil, !working else { return }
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
                    self.error = ClipError.userMessage(for: error, fallback: String(localized: "Couldn't prepare the video."))
                }
            }
        }
    }
    private func deleteClip() {
        guard let session = sessions.first else { return }
        let files = [session.videoURL ?? ClipFiles.existing(ClipFiles.video(session.id).lastPathComponent),
            session.thumbnailURL ?? ClipFiles.existing(ClipFiles.thumbnail(session.id).lastPathComponent),
            ClipFiles.existing(session.musicFile)].compactMap { $0 }
        let old = (session.videoFile, session.thumbnailFile, session.videoSeconds, session.musicFile, session.clipState)
        session.videoFile = nil; session.thumbnailFile = nil; session.videoSeconds = nil; session.musicFile = nil; session.clipState = nil
        do {
            try context.save()
            for file in files { try? FileManager.default.removeItem(at: file) }
            dismiss()
        } catch {
            session.videoFile = old.0; session.thumbnailFile = old.1; session.videoSeconds = old.2
            session.musicFile = old.3; session.clipState = old.4
            self.error = String(localized: "Couldn't delete.")
        }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
