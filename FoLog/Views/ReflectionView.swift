import SwiftUI
import SwiftData

struct ReflectionView: View {
    @Environment(FocusCoordinator.self) private var focus
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let session: FocusSession
    @Environment(AIModelInstaller.self) private var installer
    @State private var downloadedHere = false
    @State private var rating: Int?
    @State private var saveError: String?
    @State private var step = 0
    @State private var credited: Double?
    @State private var beats = 0
    @State private var clipOrigin = 0
    private var hasClip: Bool { session.videoURL != nil || session.clipState == "creating" }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if step == 2 {
                    ClipDetailView(sessions: [session], playOnOpen: true)
                } else {
                    VStack(alignment: .leading, spacing: Space.lg) {
                        StepContent {
                            VStack(alignment: .leading, spacing: Space.lg) {
                                if step == 0 { ratingStep } else { scoreStep }
                            }
                        }
                    }.padding(.horizontal, Space.xl).padding(.top, hasClip ? Space.xs : Space.xl).readableContent()
                        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: step)
                }
                VStack(spacing: 4) {
                    if step == 0 {
                        if !hasClip {
                            Button("Done") { finishReflection(rating) }.buttonStyle(PrimaryButton())
                                .accessibilityIdentifier("finishReflection")
                        }
                        Button("AI Estimates", systemImage: "chart.bar.xaxis") { advance(to: 1) }
                            .font(.headline).tapTarget().accessibilityIdentifier("showFocusScore")
                    } else if step == 1 {
                        if hasClip {
                            Button { advance(to: 2) } label: { Label("Watch Clip", systemImage: "play.fill") }
                                .buttonStyle(PrimaryButton()).accessibilityIdentifier("editReflectionClip")
                        } else {
                            Button("Done") { finishReflection(rating) }.buttonStyle(PrimaryButton())
                                .accessibilityIdentifier("finishReflection")
                        }
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, step < 2 ? Space.xl : 0).padding(.vertical, step < 2 ? 10 : 0)
                .readableContent().fixedSize(horizontal: false, vertical: true)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step == 1 || (step == 2 && clipOrigin == 0) {
                        Button("Focus Log", systemImage: "chevron.left") { step = 0 }.accessibilityIdentifier("backToRating")
                    } else if step == 2 {
                        Button("AI Estimates", systemImage: "chevron.left") { step = 1 }.accessibilityIdentifier("backToScore")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // Without a clip, the main action below the result closes the sheet.
                    if step == 2 || hasClip {
                        Button("Done") { finishReflection(step == 2 ? session.selfRating : rating) }
                            .accessibilityIdentifier("finishReflection")
                    }
                }
            }
        }.fologSheet().onAppear { rating = session.selfRating }
            .onChange(of: session.selfRating) { _, new in rating = new }
            .onChange(of: installer.installed) { _, installed in downloadedHere = installed }
            .messageAlert("Saving", message: $saveError)
    }

    private var ratingStep: some View {
        VStack(spacing: Space.lg) {
            StageCard(padding: Space.lg) {
                if hasClip {
                    Button { advance(to: 2) } label: {
                        Color.clear.frame(height: typeSize.isAccessibilitySize ? 125 : 214)
                            .overlay { ClipThumbnail(url: session.thumbnailURL) }
                            .overlay {
                                if session.clipState == "creating" {
                                    ProgressView().tint(.white).padding().background(.black.opacity(0.5), in: Circle())
                                } else {
                                    Image(systemName: "play.fill").font(.title2.bold())
                                        .foregroundStyle(Palette.onYellow)
                                        .frame(width: 64, height: 64).background(Palette.yellow, in: Circle())
                                }
                            }
                            .clipShape(.rect(cornerRadius: Radius.lg))
                    }.buttonStyle(TactileSelection()).accessibilityIdentifier("watchClipFirst")
                        .accessibilityLabel(session.clipState == "creating" ? String(localized: "Creating video") : String(localized: "Watch Clip"))
                }
                HStack {
                    Label("Recorded time", systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(.white)
                    Spacer()
                    if session.clipSubject != .unknown { Text(session.title).font(.subheadline.bold()) }
                }.dynamicTypeSize(...DynamicTypeSize.accessibility1)
                let progress = (credited ?? session.activeSeconds) / (Double(max(1, session.targetMinutes)) * 60)
                let time = Text(DurationCopy.short(credited ?? session.activeSeconds))
                    .font(.display(68)).tracking(-2).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.4)
                    .contentTransition(.numericText(countsDown: false))
                    .accessibilityLabel(session.durationLabel)
                if hasClip {
                    time
                    FocusMeter(progress: progress)
                } else {
                    let goal = Group {
                        if progress >= 1 {
                            Label("Goal met", systemImage: "checkmark").foregroundStyle(Palette.yellow)
                        } else {
                            Text(String(localized: "Goal \(DurationCopy.minutes(session.targetMinutes))"))
                        }
                    }.font(.subheadline.bold()).multilineTextAlignment(.center)
                    DialMarks(progress: progress)
                        .aspectRatio(1, contentMode: .fit).frame(maxWidth: typeSize.isAccessibilitySize ? 158 : 252)
                        .overlay {
                            VStack(spacing: Space.xs) {
                                time
                                if !typeSize.isAccessibilitySize { goal }
                            }.padding(.horizontal, 24)
                        }
                        .frame(maxWidth: .infinity)
                    if typeSize.isAccessibilitySize {
                        goal.frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: beats)
            .task {
                guard credited == nil, !reduceMotion, session.activeSeconds > 0 else { return }
                defer { credited = session.activeSeconds }
                credited = 0
                for beat in 1...4 {
                    guard (try? await Task.sleep(for: .milliseconds(85))) != nil else { return }
                    withAnimation(.easeOut(duration: 0.16)) { credited = session.activeSeconds * Double(beat) / 4 }
                    beats += 1
                }
            }
            VStack(spacing: Space.sm) {
                Text("How focused did you feel?").font(.headline).accessibilityAddTraits(.isHeader)
                RatingPicker(rating: $rating).frame(maxWidth: 460)
                if let label = RatingScale.label(rating) {
                    Text(label).font(.subheadline.bold()).foregroundStyle(Palette.interactive).accessibilityHidden(true)
                }
            }
        }
    }

    @ViewBuilder private var scoreStep: some View {
        let summary = session.focusSummary
        FocusReportView(session: session, downloadedHere: downloadedHere, compact: true)
        if summary.judged > 0 {
            NavigationLink { SessionDetailView(session: session, showsClip: false) } label: {
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack {
                        Text("Focus timeline").font(.headline).foregroundStyle(Palette.ink)
                        Spacer()
                        HStack(spacing: 4) {
                            Text("Details").font(.subheadline.weight(.semibold))
                            Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                        }.foregroundStyle(Palette.supportingText)
                    }
                    VStack(spacing: 6) {
                        FocusTimeline(session: session, precomputedSummary: summary).frame(height: 22)
                        HStack {
                            Text("0:00"); Spacer(); Text(timeLabel(session.activeSeconds))
                        }.font(.caption2).monospacedDigit().foregroundStyle(Palette.supportingText)
                    }
                    FocusLegend(summary: summary)
                }.padding(Space.md).background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
            }.buttonStyle(TactileSelection()).accessibilityIdentifier("reflectionDetails")
        }
    }

    private func advance(to next: Int) {
        session.selfRating = rating
        do {
            try context.save()
            if next == 2 { clipOrigin = step }
            step = next
        }
        catch { saveError = String(localized: "Couldn't save. Please try again.") }
    }
    private func finishReflection(_ value: Int?) {
        session.selfRating = value
        do { try context.save(); focus.completed = nil; dismiss() }
        catch { saveError = String(localized: "Couldn't save your log. Check available storage.") }
    }
}

enum RatingScale {
    static let symbols = ["cloud.rain.fill", "cloud.fill", "cloud.sun.fill", "sun.max.fill", "sparkles"]
    static var labels: [String] {
        [String(localized: "Rough"), String(localized: "Meh"), String(localized: "Okay"), String(localized: "Good"), String(localized: "Great")]
    }
    static func symbol(_ rating: Int?) -> String { rating.flatMap { (1...5).contains($0) ? symbols[$0 - 1] : nil } ?? "questionmark" }
    static func label(_ rating: Int?) -> String? { rating.flatMap { (1...5).contains($0) ? labels[$0 - 1] : nil } }
}

// Five stops on one track; tap a stop or drag the yellow lens across.
struct RatingPicker: View {
    @Binding var rating: Int?
    var track = Palette.surface
    @GestureState private var dragOffset: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width / 5)
            let offset = dragOffset ?? CGFloat((rating ?? 1) - 1) * width
            ZStack(alignment: .leading) {
                if rating != nil {
                    Capsule().fill(Palette.yellow).frame(width: max(0, width - 8), height: 52)
                        .offset(x: offset + 4)
                        .transition(reduceMotion ? .identity : .scale(scale: 0.6).combined(with: .opacity))
                        .accessibilityHidden(true)
                }
                HStack(spacing: 0) {
                    ForEach(1...5, id: \.self) { value in
                        let selected = rating == value
                        Button { rating = value } label: {
                            Image(systemName: RatingScale.symbols[value - 1]).font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(selected ? Palette.onYellow : Palette.secondary)
                                .frame(width: width, height: 60).contentShape(.rect)
                        }.buttonStyle(.plain)
                            .accessibilityIdentifier("reflectionRating-\(value)")
                            .accessibilityLabel("Focus rating \(value) of 5").accessibilityValue(RatingScale.labels[value - 1])
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .background(track, in: Capsule())
            .contentShape(.capsule)
            .highPriorityGesture(DragGesture(minimumDistance: 8)
                .updating($dragOffset) { gesture, offset, transaction in
                    guard abs(gesture.translation.width) > abs(gesture.translation.height) else { return }
                    transaction.animation = nil
                    offset = min(width * 4, max(0, gesture.location.x - width / 2))
                }
                .onChanged { gesture in
                    guard abs(gesture.translation.width) > abs(gesture.translation.height) else { return }
                    rating = DurationDragPosition.index(offset: gesture.location.x - width / 2, segmentWidth: width, count: 5) + 1
                })
            .animation(dragOffset == nil && !reduceMotion ? .spring(response: 0.28, dampingFraction: 0.8) : nil, value: offset)
        }
        .frame(height: 60)
        .sensoryFeedback(.selection, trigger: rating)
    }
}
