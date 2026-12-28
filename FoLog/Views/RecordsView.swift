import SwiftUI
import SwiftData
import AVKit

enum RecordRoute: Hashable { case day(Date), session(UUID) }

// Everything the log screen shows, worked out once for each update instead of once for each row and day.
struct RecordsSummary {
    struct ClipDay: Identifiable {
        let date: Date
        let seconds: Double
        let cover: URL?
        var id: Date { date }
    }
    let finished: [FocusSession]
    let week: [(date: Date, minutes: Double)]
    let clipDays: [ClipDay]
    let weekVideos: [URL]
    let topSubject: Subject?
    let previousSeconds: Double
    var longestDay: Date? { week.filter { $0.minutes > 0 }.max { $0.minutes < $1.minutes }?.date }

    // `sessions` arrive newest first, so a day's cover is its latest video.
    init(sessions: [FocusSession], now: Date = .now, calendar: Calendar = .current, existingFiles: Set<String> = ClipFiles.existingFileNames()) {
        finished = sessions.filter { $0.endedAt != nil }
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let prior = calendar.date(byAdding: .day, value: -7, to: first) ?? first
        var subjectTime: [Subject: Double] = [:]
        var videos: [URL] = []
        var previous = 0.0
        var seconds: [Date: Double] = [:]
        var covers: [Date: URL?] = [:]
        for session in finished {
            let day = calendar.startOfDay(for: session.startedAt)
            seconds[day, default: 0] += session.activeSeconds
            if day >= first && day <= today {
                let subject = session.clipSubject
                if subject != .unknown && session.activeSeconds > 0 {
                    subjectTime[subject, default: 0] += session.activeSeconds
                }
                if let video = session.videoFile, existingFiles.contains(video), let url = ClipFiles.url(video) {
                    videos.append(url)
                }
            } else if day >= prior && day < first {
                previous += session.activeSeconds
            }
            if covers[day] == nil, let video = session.videoFile, existingFiles.contains(video) {
                let thumb = session.thumbnailFile.flatMap { existingFiles.contains($0) ? ClipFiles.url($0) : nil }
                covers[day] = .some(thumb)
            }
        }
        previousSeconds = previous
        weekVideos = videos.reversed()
        topSubject = Subject.allCases.filter { subjectTime[$0] != nil }.max { subjectTime[$0, default: 0] < subjectTime[$1, default: 0] }
        week = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - 6, to: today) }
            .map { ($0, (seconds[$0] ?? 0) / 60) }
        clipDays = covers.keys.sorted(by: >).map { ClipDay(date: $0, seconds: seconds[$0] ?? 0, cover: covers[$0] ?? nil) }
    }
}

struct RecordsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    @Query(sort: \FocusSession.startedAt, order: .reverse) private var sessions: [FocusSession]
    @AppStorage("weeklyGoal") private var weeklyGoal = 300
    @State private var showWeek = false
    @State private var deleting: FocusSession?
    @State private var removing = false
    @State private var deleteError: String?
    @State private var containerWidth: CGFloat = 0
    @Namespace private var zoom

    var body: some View {
        let summary = RecordsSummary(sessions: sessions)
        let wide = containerWidth >= 840
        NavigationStack {
            ScrollView {
                AdaptiveColumns(width: containerWidth, minimumWidth: 840) {
                    VStack(alignment: .leading, spacing: 28) {
                        weeklySummary(summary)
                        if !summary.clipDays.isEmpty { clipStrip(summary.clipDays) }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text("Past Logs").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        if summary.finished.isEmpty {
                            EmptyCard(title: "No past logs yet", symbol: "film.stack")
                        } else {
                            LazyVStack(alignment: .leading, spacing: Space.sm) {
                                ForEach(summary.finished) { session in
                                    NavigationLink(value: RecordRoute.session(session.id)) {
                                        SessionRow(session: session)
                                            .padding(.horizontal, 14).padding(.vertical, Space.xs)
                                            .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                                    }.buttonStyle(TactileSelection())
                                        .accessibilityIdentifier("savedSession")
                                        .matchedTransitionSource(id: RecordRoute.session(session.id), in: zoom)
                                        .contextMenu {
                                            Button("Delete Log", systemImage: "trash", role: .destructive) { deleting = session }
                                        }
                                        .disabled(removing)
                                        // Asked from the row itself, so the question points at the log it is about.
                                        .confirmationDialog("Delete this log?", isPresented: Binding(get: { deleting?.id == session.id }, set: { if !$0 { deleting = nil } }),
                                                            titleVisibility: .visible) {
                                            Button("Delete Log", role: .destructive) { delete(session) }
                                        } message: { Text("The video and log will be removed. This can't be undone.") }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .padding(.horizontal, Space.lg).padding(.top, Space.xs).padding(.bottom, Space.xl)
                .readableContent(maxWidth: wide ? 1080 : 680)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
            .background(Palette.background)
            .navigationTitle("Logs")
            .sheet(isPresented: $showWeek) {
                WeekPlayback(videos: summary.weekVideos).fologSheet()
            }
            .toolbarVisibility(.visible, for: .tabBar)
            .navigationDestination(for: RecordRoute.self) { route in destination(route, in: summary.finished) }
            .messageAlert("Couldn't delete", message: $deleteError)
            .socialAlert(when: deleteError == nil)
        }
    }

    // Nothing of a deleted log stays with friends: the share is withdrawn first, and the log is kept if that fails.
    private func delete(_ session: FocusSession) {
        guard !removing else { return }
        removing = true; social.errorMessage = nil
        Task {
            defer { removing = false }
            guard await social.withdrawShare(of: session, context: context) else {
                if social.errorMessage == nil { deleteError = String(localized: "Couldn't stop sharing. Please try again in a moment.") }
                return
            }
            do { try FocusSession.delete(session, in: context) }
            catch { deleteError = String(localized: "Check available storage and try again.") }
        }
    }

    @ViewBuilder private func destination(_ route: RecordRoute, in finished: [FocusSession]) -> some View {
        switch route {
        case .day(let date):
            DayClipView(day: date).navigationTransition(.zoom(sourceID: route, in: zoom))
        case .session(let id):
            if let session = finished.first(where: { $0.id == id }) {
                if session.videoURL != nil || session.clipState != nil {
                    ClipDetailView(sessions: [session]).navigationTransition(.zoom(sourceID: route, in: zoom))
                } else {
                    SessionDetailView(session: session)
                }
            } else {
                ContentUnavailableView("Log not found", systemImage: "film.stack")
            }
        }
    }

    private func weeklySummary(_ summary: RecordsSummary) -> some View {
        let week = summary.week
        let values = week.map(\.minutes)
        let total = values.reduce(0, +)
        let maximum = max(1, values.max() ?? 0)
        return StageCard {
            let goal = Text(DurationCopy.goalStatus(minutes: weeklyGoal, elapsed: total * 60)).font(.footnote.bold()).foregroundStyle(.white.opacity(0.92))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Last 7 Days").font(.headline).fixedSize()
                    Spacer(minLength: Space.xs)
                    goal.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) { Text("Last 7 Days").font(.headline); goal }
            }
            Text(DurationCopy.clip(total * 60)).font(.display(54)).tracking(-2).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5)
            FocusMeter(progress: total / Double(max(1, weeklyGoal)))
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(week, id: \.date) { date, value in
                    VStack(spacing: 6) {
                        Capsule().fill(value == 0 ? Color.white.opacity(0.26) : Palette.yellow)
                            .frame(maxWidth: 28)
                            .frame(height: value == 0 ? 6 : max(10, value / maximum * 64))
                        Text(date, format: .dateTime.weekday(.narrow))
                            .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
                            .foregroundStyle(.white.opacity(Calendar.current.isDateInToday(date) ? 1 : 0.9))
                    }.frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(date, format: .dateTime.month().day()))
                        .accessibilityValue(DurationCopy.minutes(Int(value)))
                }
            }.frame(minHeight: 88, alignment: .bottom).padding(.top, Space.xs)
            if let best = summary.longestDay {
                Divider().overlay(.white.opacity(0.35))
                weeklyRow("Longest day", value: best.formatted(.dateTime.month().day().weekday()))
                if let subject = summary.topSubject {
                    weeklyRow("Top subject", value: subject.label)
                }
                if summary.previousSeconds > 0 {
                    weeklyRow("Previous 7 days", value: DurationCopy.clip(summary.previousSeconds))
                }
            }
            if !summary.weekVideos.isEmpty {
                Button { showWeek = true } label: {
                    HStack {
                        Image(systemName: "play.fill")
                        Text("Watch your week")
                        Spacer()
                        Text("\(summary.weekVideos.count) clips").font(.subheadline.bold())
                    }
                }.buttonStyle(SolidButton(tint: Palette.yellow, ink: Palette.onYellow))
                    .accessibilityIdentifier("playWeek")
            }
        }
    }

    private func weeklyRow(_ label: LocalizedStringKey, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(label).fixedSize(); Spacer(); Text(value).bold().fixedSize() }
            VStack(alignment: .leading) { Text(label); Text(value).bold() }
        }.font(.subheadline).accessibilityElement(children: .combine)
    }

    // Days line up like frames on a strip of film.
    private func clipStrip(_ days: [RecordsSummary.ClipDay]) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Clips").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Space.sm) {
                    ForEach(days) { day in
                        let date = day.date
                        NavigationLink(value: RecordRoute.day(date)) {
                            Color.clear.frame(width: 156, height: 208)
                                .overlay { ClipThumbnail(url: day.cover) }
                                .overlay(alignment: .bottomLeading) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(date, format: .dateTime.month().day()).font(.caption.bold())
                                        Text(clipDuration(day.seconds))
                                            .font(.system(.title3, design: .rounded, weight: .black))
                                    }
                                    // The tile has a fixed width; its caption stops growing before it truncates.
                                    .lineLimit(1).minimumScaleFactor(0.6).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                    .foregroundStyle(.white).padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                                }
                                .clipShape(.rect(cornerRadius: Radius.lg))
                                .matchedTransitionSource(id: RecordRoute.day(date), in: zoom)
                        }.buttonStyle(TactileSelection())
                    }
                }.scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden).scrollClipDisabled()
        }
    }
}

// A private, read-only reel. Never writes a merged file or changes any day's edits.
private struct WeekPlayback: View {
    let videos: [URL]
    @State private var player: AVPlayer?
    @State private var error: String?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            Group {
                if let player {
                    VideoPlayer(player: player)
                        .accessibilityIdentifier("weeklyPlayer")
                } else if let error {
                    ContentUnavailableView(error, systemImage: "film")
                } else {
                    ProgressView("Creating video")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Last 7 Days").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { SheetCloseButton() } }
        }
        .preferredColorScheme(.dark)
        .task(id: videos) {
            do {
                let composition = try await ClipExporter.compose(videos: videos)
                guard !Task.isCancelled else { return }
                let player = AVPlayer(playerItem: AVPlayerItem(asset: composition))
                self.player = player
                if phase == .active { player.play() }
            } catch {
                self.error = ClipError.userMessage(for: error, fallback: String(localized: "Couldn't prepare the video."))
            }
        }
        .onChange(of: phase) { _, phase in if phase != .active { player?.pause() } }
        .onDisappear { player?.pause() }
    }
}

struct SessionDetailView: View {
    @Environment(AIModelInstaller.self) private var installer
    @State private var downloadedHere = false
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    @Bindable var session: FocusSession
    var showsClip: Bool
    @State private var selected: DeskObservation?
    @State private var errorMessage: String?
    @State private var containerWidth: CGFloat = 0
    @Namespace private var zoom

    init(session: FocusSession, showsClip: Bool = true) {
        self.session = session
        self.showsClip = showsClip
    }

    var body: some View {
        let hasObservations = !session.observations.isEmpty
        let split = hasObservations && containerWidth >= 860
        ScrollView {
            AdaptiveColumns(width: hasObservations ? containerWidth : 0, minimumWidth: 860) {
                VStack(alignment: .leading, spacing: Space.lg) {
                    if showsClip, session.videoURL != nil {
                        NavigationLink {
                            ClipDetailView(sessions: [session]).navigationTransition(.zoom(sourceID: session.id, in: zoom))
                        } label: {
                            Color.clear.frame(height: 220)
                                .overlay { ClipThumbnail(url: session.thumbnailURL) }
                                .overlay {
                                    Image(systemName: "play.fill").font(.title2.bold()).foregroundStyle(Palette.onYellow)
                                        .frame(width: 64, height: 64).background(Palette.yellow, in: Circle())
                                }
                                .clipShape(.rect(cornerRadius: Radius.xl))
                                .matchedTransitionSource(id: session.id, in: zoom)
                        }.buttonStyle(TactileSelection()).accessibilityLabel("Play video")
                    }
                    FocusReportView(session: session, downloadedHere: downloadedHere)
                    Card {
                        HStack {
                            Text("How focused did you feel?").font(.headline)
                            Spacer()
                            Text(RatingScale.label(session.selfRating) ?? String(localized: "Not yet")).font(.subheadline.weight(.semibold))
                                .foregroundStyle(session.selfRating == nil ? Palette.secondary : Palette.interactive)
                        }
                        RatingPicker(rating: $session.selfRating, track: Palette.background).frame(maxWidth: 460)
                            .frame(maxWidth: .infinity).padding(.top, Space.xs)
                    }
                    if let account = social.userID, social.available {
                        let identity = ShareIdentity(sessionID: session.id, account: account)
                        SessionSharingCard(session: session, identity: identity).id(identity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                if hasObservations {
                    LazyVStack(alignment: .leading, spacing: Space.sm) {
                        Text("AI checks").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        ForEach(session.observations.sorted { $0.offset < $1.offset }) { observation in
                            Button { selected = observation } label: {
                                HStack(spacing: Space.sm) {
                                    Image(systemName: observation.focusState.symbol).font(.title3).foregroundStyle(observation.focusState.color).frame(width: 36, height: 44)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("\(timeLabel(observation.offset))–\(timeLabel(observation.coveredUntil))").font(.caption).monospacedDigit().foregroundStyle(Palette.secondary)
                                        Text(observation.focusState.label + " · " + (Subject(rawValue: observation.subject) ?? .unknown).inferredLabel).font(.subheadline.bold())
                                        Text(observation.focusReason.label).font(.caption).foregroundStyle(Palette.secondary)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "pencil").font(.caption).foregroundStyle(Palette.secondary).accessibilityHidden(true)
                                }.padding(Space.md).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                            }.buttonStyle(.plain).accessibilityHint("Edit check")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }.padding(Space.lg).readableContent(maxWidth: split ? 1080 : 680)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
        .background(Palette.background).navigationTitle(session.title).navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .tabBar)
        .onChange(of: installer.installed) { _, installed in downloadedHere = installed }
        .onChange(of: session.selfRating) { _, _ in do { try context.save() } catch { errorMessage = String(localized: "Couldn't save.") } }
        .sheet(item: $selected) { observation in CorrectionView(observation: observation) }
        .messageAlert("Saving", message: $errorMessage)
        .socialAlert(when: errorMessage == nil)
    }
}

private struct SessionSharingCard: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    let session: FocusSession
    let identity: ShareIdentity
    @Query private var pendingJobs: [ShareJob]
    @State private var unsharing = false
    @State private var refreshID = UUID()

    init(session: FocusSession, identity: ShareIdentity) {
        self.session = session
        self.identity = identity
        let sessionID = identity.sessionID, cardID = identity.cardID
        _pendingJobs = Query(filter: #Predicate<ShareJob> { $0.sessionID == sessionID || $0.sessionID == cardID })
    }

    var body: some View {
        let status = social.shareStatus(identity, jobs: pendingJobs)
        Card {
            Text("Share with friends").font(.headline)
            Text("Friends only see your time and subject. Videos and scores aren't sent.").font(.caption).foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            switch status {
            case .checking:
                ProgressView("Checking sharing status").font(.subheadline)
            case .unavailable, .unshared:
                if status == .unavailable {
                    Text("Couldn't check sharing status.").font(.caption).foregroundStyle(Palette.secondary)
                    Button("Check Again") { refreshID = UUID() }.tapTarget()
                }
                Button("Share This Log") {
                    social.errorMessage = nil
                    social.enqueue(session, identity: identity, context: context)
                }.buttonStyle(SolidButton()).disabled(unsharing)
            case .pending, .shared:
                let pending = status == .pending
                Label(pending ? String(localized: "Waiting to send") : String(localized: "Shared"), systemImage: pending ? "clock.fill" : "checkmark.circle.fill")
                    .font(.subheadline.bold()).foregroundStyle(pending ? Palette.secondary : Palette.interactive)
                Button(unsharing ? String(localized: "Removing…") : String(localized: "Stop Sharing")) {
                    unsharing = true; social.errorMessage = nil
                    Task { await social.unshare(identity, context: context); unsharing = false }
                }.tapTarget().disabled(unsharing)
            }
        }.task(id: refreshID) { await social.checkShareStatus(identity, context: context) }
    }
}

struct CorrectionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let observation: DeskObservation
    @State private var activity = Activity.study
    @State private var subject = Subject.unknown
    @State private var focusState = FocusState.unknown
    @State private var errorMessage: String?
    var body: some View {
        NavigationStack {
            ScrollView {
                Card {
                    MenuPickerRow(title: "Focus state", selection: $focusState) {
                        ForEach(FocusState.allCases, id: \.self) { Label($0.label, systemImage: $0.symbol).tag($0) }
                    }
                    Divider()
                    MenuPickerRow(title: "Activity", selection: $activity) {
                        ForEach(Activity.allCases, id: \.self) { Label($0.label, systemImage: $0.symbol).tag($0) }
                    }
                    Divider()
                    SubjectMenu(subject: $subject, allowsAllSubjects: true)
                }
                .padding(Space.lg).readableContent()
                Text("Changes apply to your personal log.").font(.footnote).foregroundStyle(Palette.secondary)
            }
            .navigationTitle("Edit Log").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationSizing(.form)
        .onAppear { focusState = observation.focusState; activity = Activity(rawValue: observation.activity) ?? .unknown; subject = Subject(rawValue: observation.subject) ?? .unknown }
        .messageAlert("Notice", message: $errorMessage)
    }
    private func save() {
        observation.activity = activity.rawValue; observation.subject = subject.rawValue; observation.source = "manual"
        observation.focusStateRaw = focusState.rawValue; observation.focusReasonRaw = FocusReason.manual.rawValue
        do { try context.save(); dismiss() } catch { errorMessage = String(localized: "Couldn't save.") }
    }
}
