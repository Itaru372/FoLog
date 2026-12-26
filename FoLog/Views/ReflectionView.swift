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
    @State private var clipOrigin = 0
    private var hasClip: Bool { session.videoURL != nil || session.clipState == "creating" }

    var body: some View {
        NavigationStack {
            Group {
                if step == 2 {
                    ClipDetailView(sessions: [session])
                } else {
                    VStack(alignment: .leading, spacing: Space.lg) {
                        StepBars(count: hasClip ? 3 : 2, index: step)
                        StepContent {
                            VStack(alignment: .leading, spacing: Space.lg) {
                                if step == 0 { ratingStep } else { scoreStep }
                            }
                        }
                    }.padding(.horizontal, Space.xl).padding(.top, Space.xs).readableContent()
                        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: step)
                }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                VStack(spacing: 4) {
                    if step == 0 {
                        if hasClip {
                            Button { advance(to: 2) } label: { Label("Watch Clip", systemImage: "play.fill") }
                                .buttonStyle(PrimaryButton()).accessibilityIdentifier("watchClipFirst")
                        }
                        Button("See Score") { advance(to: 1) }.buttonStyle(PrimaryButton())
                            .disabled(rating == nil).accessibilityIdentifier("showFocusScore")
                        Button("Skip") { advance(to: 1) }.tapTarget().accessibilityIdentifier("skipRating")
                    } else if step == 1 {
                        if hasClip {
                            Button { advance(to: 2) } label: { Label("Watch Clip", systemImage: "play.fill") }
                                .buttonStyle(PrimaryButton()).accessibilityIdentifier("editReflectionClip")
                        } else {
                            Button("Done") { finishReflection(rating) }.buttonStyle(PrimaryButton())
                                .accessibilityIdentifier("finishReflection")
                        }
                    }
                }.padding(.horizontal, step < 2 ? Space.xl : 0).padding(.vertical, step < 2 ? 10 : 0).readableContent()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step == 1 || (step == 2 && clipOrigin == 0) {
                        Button("Feeling", systemImage: "chevron.left") { step = 0 }.accessibilityIdentifier("backToRating")
                    } else if step == 2 {
                        Button("Score", systemImage: "chevron.left") { step = 1 }.accessibilityIdentifier("backToScore")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // One Done at a time: the bottom button owns it when the score is the last step.
                    if step != 1 || hasClip {
                        Button("Done") { finishReflection(step == 2 ? session.selfRating : rating) }
                            .accessibilityIdentifier("finishReflection")
                    }
                }
            }
        }.fologSheet().onAppear { rating = session.selfRating }
            .onChange(of: installer.installed) { _, installed in downloadedHere = installed }
            .messageAlert("Saving", message: $saveError)
    }

    // What was just recorded, then one question answered with one drag.
    @ViewBuilder private var ratingStep: some View {
        StageCard(padding: Space.lg) {
            HStack(alignment: .bottom, spacing: Space.md) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title).font(.headline).foregroundStyle(.white.opacity(0.75))
                    Text(session.durationLabel).font(.display(64)).tracking(-2).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
                Spacer(minLength: 0)
                if session.thumbnailURL != nil, !typeSize.isAccessibilitySize {
                    ClipPrint(url: session.thumbnailURL, height: 112, showsPlay: false).padding(.trailing, 6).padding(.bottom, 2)
                }
            }
            FocusMeter(progress: session.activeSeconds / (Double(max(1, session.targetMinutes)) * 60))
        }.accessibilityElement(children: .combine)
        VStack(spacing: Space.md) {
            Text("How did it go?").font(.title.bold()).accessibilityAddTraits(.isHeader)
            // At the largest sizes the track must stay on screen, so the big face gives way to a word.
            if !hasClip && !typeSize.isAccessibilitySize { RatingFace(rating: rating) }
            RatingPicker(rating: $rating).frame(maxWidth: 460)
            if hasClip || typeSize.isAccessibilitySize, let label = RatingScale.label(rating) {
                Text(label).font(.headline).accessibilityHidden(true)
            }
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var scoreStep: some View {
        let summary = session.focusSummary
        FocusReportView(session: session, rating: rating, downloadedHere: downloadedHere, compact: true, reveal: true)
        let availability = summary.scoreAvailability(rating: rating, modelInstalled: installer.installed)
        if availability != .needsModel && !(downloadedHere && summary.judged == 0) {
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

// The chosen weather, large enough to feel like an answer.
struct RatingFace: View {
    let rating: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: Space.xs) {
            Image(systemName: RatingScale.symbol(rating)).font(.system(size: 56, weight: .bold))
                .foregroundStyle(rating == nil ? Palette.secondary : Palette.onYellow)
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .frame(width: 112, height: 112)
                .background(rating == nil ? Palette.surface : Palette.yellow, in: Circle())
                .scaleEffect(rating == nil || reduceMotion ? 1 : 1 + CGFloat(rating ?? 0) * 0.02)
            Text(RatingScale.label(rating) ?? String(localized: "Slide to pick")).font(.headline)
                .foregroundStyle(rating == nil ? Palette.supportingText : Palette.ink)
                .contentTransition(.opacity)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.6), value: rating)
        .accessibilityHidden(true)
    }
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
