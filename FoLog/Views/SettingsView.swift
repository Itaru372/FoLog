import SwiftUI
import SwiftData
import AuthenticationServices
import LinkPresentation

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    @Environment(AIModelInstaller.self) private var installer
    @Query private var sessions: [FocusSession]
    @AppStorage("dailyGoal") private var dailyGoal = 60
    @AppStorage("weeklyGoal") private var weeklyGoal = 300
    @AppStorage("preferredFocusMinutes") private var minutes = 25
    @AppStorage("preferredCameraEnabled") private var cameraEnabled = true
    @AppStorage(FocusSupportLevel.key) private var supportLevel = FocusSupportLevel.firm
    @State private var sharedProfile: ProfileExport?
    @State private var exportFailed = false
    @State private var editingProfile = false
    @State private var deleting = false
    @State private var signingOut = false
    @State private var showingWelcome = false
    @State private var profile = LocalProfile()
    private var aiStatus: String {
        installer.downloading ? "\(installer.progressPercent)%" : installer.installed ? String(localized: "Ready") : String(localized: "Not downloaded")
    }
    private var previewing: Bool {
        #if DEBUG
        LaunchFlags.isDesignPreview
        #else
        false
        #endif
    }
    private var demoing: Bool {
        #if DEBUG
        social.isDemoActive
        #else
        false
        #endif
    }
    #if DEBUG
    private var demoMode: DemoMode { DemoMode.shared }
    #endif

    var body: some View {
        @Bindable var social = social
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    profileCard(exporting: false)
                    settingsSection("Goals") {
                        SettingsGoalEditor(dailyGoal: $dailyGoal, weeklyGoal: $weeklyGoal)
                    }
                    settingsSection("Recording Section") {
                        settingsGroup {
                            NavigationLink { RecordingPreferencesView() } label: {
                                let mode = cameraEnabled ? String(localized: "With video") : String(localized: "Timer only")
                                settingsRow("Recording Row", symbol: "video.fill", value: "\(DurationCopy.minutes(minutes)) · \(mode)")
                            }.accessibilityLabel("Recording Row").accessibilityIdentifier("recordingSettings")
                            rowDivider
                            NavigationLink { FocusSupportView() } label: {
                                settingsRow("Focus Support", symbol: supportLevel.symbol, value: supportLevel.label)
                            }.accessibilityLabel("Focus Support").accessibilityValue(supportLevel.label).accessibilityIdentifier("focusSupportSettings")
                            rowDivider
                            NavigationLink { AIModelView() } label: {
                                settingsRow("AI Auto-Tag", symbol: "sparkles", value: aiStatus)
                            }.accessibilityLabel("AI Auto-Tag").accessibilityValue(aiStatus)
                        }
                    }
                    settingsSection("Friends") {
                        settingsGroup {
                            Toggle(isOn: $social.sharePresence) {
                                HStack(spacing: Space.sm) { rowIcon("dot.radiowaves.left.and.right"); Text("Share activity").font(.body.weight(.medium)) }
                            }
                                .padding(.horizontal, Space.md).padding(.vertical, 12)
                                .accessibilityIdentifier("sharePresenceSetting")
                        }
                        Text("When on, friends can see statuses like \"Studying\" while you focus.").font(.footnote).foregroundStyle(Palette.secondary)
                            .padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
                        if social.userID != nil || previewing || demoing {
                            settingsGroup {
                                NavigationLink { SharedLogsView(account: social.userID ?? (demoing ? demoAccountPlaceholder : nil), previewing: previewing) } label: {
                                    settingsRow("Shared Logs", symbol: "person.2.fill")
                                }.accessibilityIdentifier("sharedLogs")
                                rowDivider
                                NavigationLink { BlockedUsersView() } label: { settingsRow("Blocked Users", symbol: "hand.raised.fill") }
                                    .accessibilityIdentifier("blockedUsers")
                            }
                        }
                    }
                    settingsSection("About FoLog") {
                        settingsGroup {
                            Button { showingWelcome = true } label: { settingsRow("View Guide", symbol: "play.circle.fill") }
                            rowDivider
                            NavigationLink { SupportDetailsView() } label: { settingsRow("Support", symbol: "questionmark.circle.fill") }
                            rowDivider
                            NavigationLink { PrivacyDetailsView() } label: { settingsRow("Privacy", symbol: "hand.raised.fill") }
                            rowDivider
                            NavigationLink { LicenseView() } label: { settingsRow("Licenses", symbol: "doc.text.fill") }
                        }
                        Text("FoLog \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.footnote).foregroundStyle(Palette.secondary)
                            .padding(.horizontal, 4)
                    }
                    if social.userID != nil && !demoing {
                        settingsGroup {
                            Button { signingOut = true } label: { settingsRow("Sign Out", symbol: "rectangle.portrait.and.arrow.right", chevron: false) }
                                .confirmationDialog("Sign out?", isPresented: $signingOut, titleVisibility: .visible) {
                                    Button("Sign Out") { Task { await social.signOut(context: context) } }
                                } message: { Text("Your logs on this device will stay saved.") }
                            rowDivider
                            Button(role: .destructive) { deleting = true } label: {
                                settingsRow("Delete Account", symbol: "trash.fill", chevron: false, destructive: true)
                            }
                        }
                    }
                    #if DEBUG
                    if !previewing && !LaunchFlags.isUITesting {
                        settingsSection("Demo Data") {
                            settingsGroup {
                                Toggle(isOn: Binding(get: { demoMode.enabled }, set: { demoMode.setEnabled($0, social: social) })) {
                                    HStack(spacing: Space.sm) { rowIcon("sparkles"); Text("Use demo data").font(.body.weight(.medium)) }
                                }
                                .padding(.horizontal, Space.md).padding(.vertical, 12)
                                if demoMode.enabled {
                                    rowDivider
                                    Button { social.shuffleDemoFriends() } label: {
                                        settingsRow("Shuffle friends status", symbol: "person.2.wave.2.fill", chevron: false)
                                    }
                                    rowDivider
                                    Button { Task { await demoMode.resetData(social: social) } } label: {
                                        settingsRow("Reset demo data", symbol: "arrow.counterclockwise", chevron: false)
                                    }.disabled(demoMode.preparing)
                                }
                            }
                        }
                    }
                    #endif
                }.padding(.horizontal, Space.lg).padding(.top, Space.xs).padding(.bottom, 28).readableContent()
            }
            .background(Palette.background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() }
            }
        }.tint(Palette.interactive)
        .onAppear { profile = effectiveProfile }
        .onChange(of: social.userID) { _, _ in
            editingProfile = false
            profile = effectiveProfile
        }
        .sheet(item: $sharedProfile) { ProfileShareSheet(image: $0.image) }
        .alert("Couldn't create image.", isPresented: $exportFailed) { Button("OK") {} }
        #if DEBUG
        .onChange(of: social.isDemoActive) { _, _ in profile = effectiveProfile }
        #endif
        .sheet(isPresented: $editingProfile, onDismiss: { profile = .load(userID: social.userID) }) { ProfileEditorView().fologSheet() }
        .fullScreenCover(isPresented: $showingWelcome) { OnboardingView { showingWelcome = false } }
        .sheet(isPresented: $deleting) { AccountDeletionView().fologSheet() }
        .socialAlert(when: !editingProfile && !deleting)
    }

    private var demoAccountPlaceholder: UUID? {
        #if DEBUG
        DemoMode.demoAccountID
        #else
        nil
        #endif
    }
    private var effectiveProfile: LocalProfile {
        #if DEBUG
        if demoing { return LocalProfile(name: DemoMode.demoProfileName, avatar: 0) }
        #endif
        return .load(userID: social.userID)
    }

    // Your own page: who you are here, and everything recorded so far.
    private func profileCard(exporting: Bool) -> some View {
        let finished = sessions.filter { $0.endedAt != nil }
        let total = finished.reduce(0) { $0 + $1.activeSeconds }
        return StageCard(padding: Space.lg) {
            HStack(spacing: Space.xs) {
                let identity = HStack(spacing: Space.sm) {
                    ProfileAvatar(name: profile.name.isEmpty ? String(localized: "You") : profile.name,
                                  style: profile.avatar, size: 64, photo: profile.photo)
                        .environment(\.colorScheme, .light)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.name.isEmpty ? (exporting ? String(localized: "You") : String(localized: "Add a name")) : profile.name)
                            .font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7)
                        if !exporting {
                            Label("Edit profile", systemImage: "pencil")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                        }
                    }
                    Spacer(minLength: 0)
                }
                if exporting {
                    identity
                } else {
                    Button { editingProfile = true } label: { identity.contentShape(.rect) }
                        .buttonStyle(TactileSelection()).accessibilityLabel("Edit profile").accessibilityValue(profile.name)
                    Button(action: shareProfile) {
                        Image(systemName: "square.and.arrow.up").font(.body.bold())
                            .tapTarget().background(.white.opacity(0.18), in: Circle())
                    }.buttonStyle(TactileSelection()).accessibilityLabel("Share profile card")
                        .accessibilityIdentifier("shareProfileCard")
                }
            }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            Rectangle().fill(.white.opacity(0.22)).frame(height: 1).padding(.vertical, 4)
            HStack(alignment: .top, spacing: Space.sm) {
                stat(clipDuration(total), "Total")
                stat(String(localized: "\(finished.count) sessions"), "Logs")
                stat(String(localized: "\(finished.filter { $0.videoURL != nil }.count) clips"), "Clips")
            }
            if exporting {
                HStack(spacing: 6) {
                    Spacer()
                    Image("BrandIcon").resizable().frame(width: 22, height: 22)
                        .clipShape(.rect(cornerRadius: 5))
                    Text("FoLog").font(.system(.subheadline, design: .rounded, weight: .black))
                }
            }
        }
    }

    private func shareProfile() {
        let renderer = ImageRenderer(content: profileCard(exporting: true).frame(width: 390).dynamicTypeSize(.large))
        renderer.scale = 3
        guard let image = renderer.uiImage else { exportFailed = true; return }
        sharedProfile = ProfileExport(image: image)
    }

    private func stat(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title3, design: .rounded, weight: .black)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.6)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func settingsSection<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.headline)
                .padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            content()
        }
    }
    private func settingsGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .buttonStyle(.plain)
            .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
    }
    private var rowDivider: some View { Divider().padding(.leading, 60).padding(.trailing, Space.md) }
    private func rowIcon(_ symbol: String, destructive: Bool = false) -> some View {
        Image(systemName: symbol).font(.footnote.bold()).foregroundStyle(destructive ? Color.red : Palette.interactive)
            .frame(width: 32, height: 32).background(Palette.background, in: .rect(cornerRadius: 10))
            .accessibilityHidden(true)
    }
    private func settingsRow(_ title: LocalizedStringKey, symbol: String, value: String? = nil, chevron: Bool = true, destructive: Bool = false) -> some View {
        HStack(spacing: Space.sm) {
            rowIcon(symbol, destructive: destructive)
            Text(title).font(.body.weight(.medium)).foregroundStyle(destructive ? Color.red : Palette.ink)
            Spacer(minLength: 4)
            if let value { Text(value).font(.subheadline).foregroundStyle(Palette.secondary).lineLimit(1) }
            if chevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.secondary).accessibilityHidden(true)
            }
        }.padding(.horizontal, Space.md).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .contentShape(Rectangle())
    }
}

private struct ProfileExport: Identifiable {
    let id = UUID()
    let image: UIImage
}

private final class ProfileShareItem: NSObject, UIActivityItemSource {
    let image: UIImage
    init(image: UIImage) { self.image = image }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any { image }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? { image }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = "FoLog"
        metadata.imageProvider = NSItemProvider(object: image)
        metadata.iconProvider = NSItemProvider(object: image)
        return metadata
    }
}

private struct ProfileShareSheet: UIViewControllerRepresentable {
    let image: UIImage
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [ProfileShareItem(image: image)], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct SettingsGoalEditor: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var dailyGoal: Int
    @Binding var weeklyGoal: Int
    @State private var period = GoalPeriod.daily
    @State private var dailyDraft: Int
    @State private var weeklyDraft: Int

    init(dailyGoal: Binding<Int>, weeklyGoal: Binding<Int>) {
        _dailyGoal = dailyGoal
        _weeklyGoal = weeklyGoal
        _dailyDraft = State(initialValue: dailyGoal.wrappedValue)
        _weeklyDraft = State(initialValue: weeklyGoal.wrappedValue)
    }

    private var draft: Int { period == .daily ? dailyDraft : weeklyDraft }
    private var hasChanges: Bool { dailyDraft != dailyGoal || weeklyDraft != weeklyGoal }
    private var presets: [Int] { period == .daily ? [30, 60, 90, 120] : [180, 300, 600, 1200] }

    var body: some View {
        VStack(spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                target(.daily, label: "Daily", minutes: dailyDraft)
                target(.weekly, label: "Weekly", minutes: weeklyDraft)
            }
            GoalDial(minutes: period == .daily ? $dailyDraft : $weeklyDraft,
                     stops: period.stops(including: period == .daily ? dailyGoal : weeklyGoal),
                     settingsPeriod: period)
                .id(period)
            HStack(spacing: 4) {
                let columns = typeSize >= .xxLarge ? 2 : 4
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 6) {
                    ForEach(presets, id: \.self) { value in
                        Button {
                            if period == .daily { dailyDraft = value } else { weeklyDraft = value }
                        } label: {
                            Text(value == 90 ? DurationCopy.minutes(value) : DurationCopy.hoursAndMinutes(value))
                                .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.55)
                                .padding(.horizontal, 3)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(draft == value ? Palette.onYellow : Palette.ink)
                                .background(draft == value ? Palette.yellow : Palette.background, in: Capsule())
                        }.buttonStyle(TactileSelection())
                            .accessibilityAddTraits(draft == value ? .isSelected : [])
                            .accessibilityIdentifier("goalPreset-\(value)")
                    }
                }.frame(maxWidth: .infinity).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                Button {
                    dailyGoal = dailyDraft
                    weeklyGoal = weeklyDraft
                } label: {
                    Image(systemName: "checkmark").font(.headline.bold()).dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(width: 44, height: 44)
                        .foregroundStyle(hasChanges ? Color.white : Palette.secondary)
                        .background(hasChanges ? Palette.cobalt : Palette.line, in: Circle())
                }.buttonStyle(TactileSelection()).disabled(!hasChanges)
                    .accessibilityLabel("Save").accessibilityIdentifier("saveGoals")
            }
        }.padding(Space.sm).background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
            .sensoryFeedback(.selection, trigger: period)
    }

    private func target(_ choice: GoalPeriod, label: LocalizedStringKey, minutes: Int) -> some View {
        let selected = choice == period
        return Button { period = choice } label: {
            VStack(spacing: 2) {
                Text(label).font(.caption.bold())
                Text(DurationCopy.hoursAndMinutes(minutes))
                    .font(.system(.title2, design: .rounded, weight: .black)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .contentTransition(.numericText(value: Double(minutes)))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: minutes)
            }
            .frame(maxWidth: .infinity).padding(.vertical, Space.xs)
            .foregroundStyle(selected ? Color.white : Palette.ink)
            .background(selected ? Palette.cobalt : Color.clear, in: .rect(cornerRadius: Radius.md))
        }.buttonStyle(TactileSelection()).accessibilityLabel(label)
            .accessibilityValue(DurationCopy.hoursAndMinutes(minutes))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier(choice == .daily ? "dailyGoalValue" : "weeklyGoalValue")
    }
}

// Bounds and increments match the existing stored goals; opening settings never rewrites them.
enum GoalPeriod: Hashable {
    case daily, weekly
    var bounds: ClosedRange<Int> { self == .daily ? 10...600 : 30...4200 }
    func stops(including saved: Int) -> [Int] {
        var values = Array(stride(from: bounds.lowerBound, through: bounds.upperBound, by: step))
        if bounds.contains(saved), !values.contains(saved) { values.append(saved); values.sort() }
        return values
    }
    var step: Int { self == .daily ? 10 : 30 }
}
private enum FoLogWebURL {
    private static var isJapanese: Bool {
        Locale.current.language.languageCode?.identifier == "ja"
    }
    static var privacy: URL {
        URL(string: isJapanese ? "https://folog.vercel.app/ja/privacy" : "https://folog.vercel.app/privacy")!
    }
    static var support: URL {
        URL(string: isJapanese ? "https://folog.vercel.app/ja/support" : "https://folog.vercel.app/support")!
    }
}

struct SupportDetailsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.md) {
                    Text("support.contactTitle").font(.headline).accessibilityAddTraits(.isHeader)
                    Text("support.contactSummary").font(.subheadline).foregroundStyle(Palette.supportingText).lineSpacing(4)
                    Link(destination: FoLogWebURL.support) {
                        Label("Open Contact Form", systemImage: "envelope.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButton())
                    .accessibilityIdentifier("openSupportForm")
                }
                .padding(Space.lg)
                .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))

                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Supported Devices").font(.headline).padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
                    HStack(spacing: Space.sm) {
                        Image(systemName: "iphone.and.ipad").font(.body.bold()).foregroundStyle(Palette.interactive)
                            .frame(width: 32, height: 32).background(Palette.background, in: .rect(cornerRadius: 10))
                            .accessibilityHidden(true)
                        Text("support.requirements").font(.body.weight(.medium)).foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(Space.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                }

                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Common Troubleshooting").font(.headline).padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        troubleRow("support.faqCameraTitle", body: "support.faqCameraBody")
                        Divider().padding(.horizontal, Space.md)
                        troubleRow("support.faqThermalTitle", body: "support.faqThermalBody")
                        Divider().padding(.horizontal, Space.md)
                        troubleRow("support.faqScoreTitle", body: "support.faqScoreBody")
                        Divider().padding(.horizontal, Space.md)
                        troubleRow("support.faqReminderTitle", body: "support.faqReminderBody")
                        Divider().padding(.horizontal, Space.md)
                        troubleRow("support.faqDeleteTitle", body: "support.faqDeleteBody")
                        Divider().padding(.horizontal, Space.md)
                        troubleRow("support.faqAccountTitle", body: "support.faqAccountBody")
                    }
                    .background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                }
            }
            .padding(.horizontal, Space.lg).padding(.top, Space.md).padding(.bottom, 28)
            .readableContent()
        }
        .background(Palette.background)
        .navigationTitle("Support").navigationBarTitleDisplayMode(.inline)
    }

    private func troubleRow(_ title: LocalizedStringKey, body: LocalizedStringKey) -> some View {
        DisclosureGroup {
            Text(body)
                .font(.subheadline).foregroundStyle(Palette.supportingText).lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6).padding(.bottom, 4)
        } label: {
            Text(title).font(.body.weight(.medium)).foregroundStyle(Palette.ink).multilineTextAlignment(.leading)
        }
        .tint(Palette.interactive)
        .padding(.horizontal, Space.md).padding(.vertical, 12)
    }
}

struct PrivacyDetailsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("privacy.preamble")
                    .font(.subheadline).foregroundStyle(Palette.supportingText).lineSpacing(5)
                privacySection("Video & Camera", text: "privacy.videoCamera")
                privacySection("Deleting Videos & Logs", text: "privacy.deleting")
                privacySection("Data Stored on Device", text: "privacy.localData")
                privacySection("AI Estimates", text: "privacy.aiEstimates")
                privacySection("Account & Profile", text: "privacy.account")
                privacySection("Sharing", text: "privacy.sharing")
                privacySection("Social Data", text: "privacy.socialData")
                privacySection("External Services", text: "privacy.externalServices")
                privacySection("Sign Out & Deletion", text: "privacy.signOut")
                privacySection("Focus Support", text: "privacy.focusSupport")
                privacySection("Return Reminders", text: "privacy.returnReminders")
                privacySection("When Screen Check Isn't Active", text: "privacy.noScreenCheck")
                privacySection("Lock Screen & Dynamic Island", text: "privacy.lockScreen")
                privacySection("Permissions & Siri", text: "privacy.permissions")
                privacySection("Support & Inquiries", text: "privacy.supportInquiries")
                privacySection("Minors & User Rights", text: "privacy.rightsAndMinors")
                Link(destination: FoLogWebURL.privacy) {
                    Label("Open Full Privacy Policy", systemImage: "safari.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButton())
                .accessibilityIdentifier("openFullPrivacyPolicy")
            }
            .font(.body).foregroundStyle(Palette.ink).lineSpacing(6)
            .textSelection(.enabled).padding(24).readableContent()
        }
        .background(Palette.background)
        .navigationTitle("Privacy").navigationBarTitleDisplayMode(.inline)
    }

    private func privacySection(_ title: LocalizedStringKey, text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(text)
        }
    }
}
struct ProfileEditorView: View {
    @Environment(SocialService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var original = LocalProfile()
    @State private var draft = LocalProfile()
    @State private var hasLoadedProfile = false
    @State private var loadingPhoto = false
    @State private var saving = false
    var body: some View {
        let submitted = draft.sanitized
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    StageCard(padding: Space.lg) {
                        VStack(spacing: Space.sm) {
                            ProfilePhotoPicker(photo: $draft.photo, loading: $loadingPhoto) {
                                ProfileAvatar(name: submitted.name.isEmpty ? String(localized: "You") : submitted.name,
                                              style: draft.avatar, size: 112, photo: draft.photo)
                                    .environment(\.colorScheme, .light)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: 4))
                                    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: draft.avatar)
                                    .accessibilityHidden(true)
                            }
                            .disabled(saving)
                            Text(submitted.name.isEmpty ? String(localized: "Name") : submitted.name)
                                .font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.6)
                                .foregroundStyle(.white.opacity(submitted.name.isEmpty ? 0.5 : 1))
                                .accessibilityHidden(true)
                            if draft.photo != nil {
                                Text("Only you can see your icon photo.").font(.footnote)
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                        }.frame(maxWidth: .infinity)
                    }
                    TextField("Name", text: $draft.name).font(.title3.weight(.semibold)).textContentType(.nickname).autocorrectionDisabled()
                        .submitLabel(.done)
                        .padding(Space.md).background(Palette.surface, in: .rect(cornerRadius: Radius.md))
                        .disabled(saving)
                    AvatarSwatches(avatar: $draft.avatar, photo: $draft.photo)
                        .frame(maxWidth: .infinity).disabled(saving || loadingPhoto)
                    Button(saving ? String(localized: "Saving…") : String(localized: "Save")) {
                        saving = true
                        Task {
                            let saved = await social.saveProfile(submitted)
                            saving = false
                            if saved { dismiss() }
                        }
                    }.buttonStyle(PrimaryButton()).disabled(saving || loadingPhoto || !submitted.canSave(comparedTo: original))
                }.padding(.horizontal, Space.lg).padding(.bottom, Space.lg).readableContent()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Profile").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }
        .onAppear {
            guard !hasLoadedProfile else { return }
            original = .load(userID: social.userID)
            draft = original
            hasLoadedProfile = true
        }
        .socialAlert("Couldn't save")
    }
}
struct AccountDeletionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(SocialService.self) private var social
    @State private var deleting = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    Text("Delete Account").font(.largeTitle.bold())
                    Card {
                        deletionPoint("person.2.slash", "Your friends and group connections will be removed")
                        deletionPoint("tray", "Your shared logs will be deleted")
                        deletionPoint(UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone", "Your personal logs on this device will stay saved")
                    }
                    Text("This can't be undone.").font(.headline)
                    Button(deleting ? String(localized: "Verifying…") : String(localized: "Verify & Delete")) {
                        deleting = true
                        Task {
                            let deleted = await social.deleteAccount(context: context)
                            deleting = false
                            if deleted { dismiss() }
                        }
                    }.buttonStyle(SolidButton(tint: .red)).disabled(deleting || social.busy)
                }.padding(Space.xl).readableContent()
            }.toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }.interactiveDismissDisabled(deleting)
        .socialAlert("Couldn't delete")
    }
    private func deletionPoint(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: symbol).foregroundStyle(Palette.secondary) }
            .font(.subheadline.weight(.medium))
    }
}
// Who you have blocked, and the way back.
struct BlockedUsersView: View {
    @Environment(SocialService.self) private var social
    @State private var users: [FriendProfile] = []
    @State private var loaded = false
    @State private var failed = false
    @State private var unblocking: FriendProfile?
    @State private var working = false
    private var previewing: Bool {
        #if DEBUG
        LaunchFlags.isDesignPreview
        #else
        false
        #endif
    }
    private var demoing: Bool {
        #if DEBUG
        social.isDemoActive
        #else
        false
        #endif
    }
    #if DEBUG
    private var demoMode: DemoMode { DemoMode.shared }
    #endif
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                if failed {
                    Text("Couldn't load").font(.subheadline).foregroundStyle(Palette.secondary)
                    Button("Try Again") { Task { await load() } }.buttonStyle(SecondaryButton())
                } else if !loaded {
                    ProgressView().frame(maxWidth: .infinity).padding().accessibilityLabel("Loading")
                } else if users.isEmpty {
                    EmptyCard(title: "No blocked users", symbol: "hand.raised")
                } else {
                    VStack(spacing: 0) {
                        ForEach(users) { user in
                            HStack(spacing: Space.sm) {
                                ProfileAvatar(name: user.display_name, style: user.avatar, size: 44).accessibilityHidden(true)
                                Text(user.display_name).font(.headline).lineLimit(2)
                                Spacer(minLength: Space.xs)
                                Button("Unblock") { unblocking = user }.font(.subheadline.bold()).tapTarget().disabled(working || previewing)
                                    .accessibilityLabel("Unblock \(user.display_name)")
                            }.padding(.leading, 14).padding(.trailing, Space.xs).padding(.vertical, 10)
                            if user.id != users.last?.id { Divider().padding(.leading, 70) }
                        }
                    }.background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                }
            }.padding(Space.lg).readableContent()
        }
        .background(Palette.background).navigationTitle("Blocked Users").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .confirmationDialog("Unblock \(unblocking?.display_name ?? "")?", isPresented: Binding(get: { unblocking != nil }, set: { if !$0 { unblocking = nil } }), titleVisibility: .visible, presenting: unblocking) { user in
            Button("Unblock") {
                working = true
                Task {
                    if await social.unblock(user) { users.removeAll { $0.id == user.id } }
                    working = false
                }
            }
        } message: { _ in Text("You'll need a new invite to become friends again.") }
        .socialAlert()
    }
    private func load() async {
        if previewing { users = [FriendProfile(id: UUID(), display_name: String(localized: "Yu"), avatar: 1)]; loaded = true; return }
        do { users = try await social.blockedUsers(); loaded = true; failed = false }
        catch { if !Task.isCancelled { failed = true } }
    }
}
private struct SharedLogsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SocialService.self) private var social
    let account: UUID?
    let previewing: Bool
    @State private var cards: [SharedCard] = []
    @State private var loading = true
    @State private var failed = false
    @State private var hasMore = false
    @State private var removing: SharedCard?
    @State private var working = false
    private let pageSize = 30

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                if !cards.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(cards) { card in
                            HStack(spacing: Space.sm) {
                                VStack(alignment: .leading, spacing: 4) {
                                    let subject = Subject(rawValue: card.subject) ?? .unknown
                                    Text(subject == .unknown ? String(localized: "Focus Log") : subject.label).font(.headline)
                                    Text(card.completed_at, format: .dateTime.month().day().hour().minute())
                                        .font(.subheadline).foregroundStyle(Palette.secondary)
                                }
                                Spacer(minLength: Space.xs)
                                Button("Stop Sharing") { removing = card }.tapTarget().disabled(working || loading)
                            }.padding(.horizontal, Space.md).padding(.vertical, 10)
                            if card.id != cards.last?.id { Divider().padding(.leading, Space.md) }
                        }
                    }.background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                }
                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding().accessibilityLabel("Loading")
                } else if failed {
                    Text("Couldn't load").font(.subheadline).foregroundStyle(Palette.secondary)
                    Button("Try Again") { Task { await load() } }.buttonStyle(SecondaryButton())
                } else if cards.isEmpty {
                    EmptyCard(title: "No shared logs", symbol: "person.2")
                } else if hasMore {
                    Button("Load More") { Task { await load() } }.buttonStyle(SecondaryButton()).disabled(working)
                }
            }.padding(Space.lg).readableContent()
        }
        .background(Palette.background).navigationTitle("Shared Logs").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .confirmationDialog("Stop sharing this log?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { card in
            Button("Confirm Stop Sharing", role: .destructive) {
                working = true
                social.errorMessage = nil
                Task {
                    defer { working = false }
                    if previewing { cards.removeAll { $0.id == card.id }; return }
                    #if DEBUG
                    if social.isDemoActive {
                        if await social.removeSharedCard(card, context: context) {
                            cards = []
                            await load()
                        }
                        return
                    }
                    #endif
                    if await social.removeSharedCard(card, context: context) {
                        cards = []
                        await load()
                    }
                }
            }
        }
        .socialAlert()
    }

    private func load() async {
        loading = true; failed = false
        defer { loading = false }
        if previewing {
            cards = [.init(id: UUID(), user_id: UUID(), duration_seconds: 1200, subject: "math", completed_at: .now)]
            return
        }
        guard let account else { return }
        do {
            #if DEBUG
            if social.isDemoActive {
                let page = try await social.ownSharedCards(account: account, offset: cards.count, limit: pageSize + 1)
                cards.append(contentsOf: page.prefix(pageSize))
                hasMore = page.count > pageSize
                return
            }
            #endif
            let page = try await social.ownSharedCards(account: account, offset: cards.count, limit: pageSize + 1)
            guard social.userID == account, !Task.isCancelled else { return }
            cards.append(contentsOf: page.prefix(pageSize))
            hasMore = page.count > pageSize
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}
struct LicenseView: View {
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 24) { Text("LFM3-VL-2B").font(.headline); Text(text("LFM-LICENSE")); Text("llama.cpp (MIT)").font(.headline); Text(text("LLAMA-LICENSE")); Text("MLX Swift / MLX Swift LM (MIT)").font(.headline); Text(text("ThirdParty-LICENSES")) }.font(.caption).textSelection(.enabled).padding(Space.xl).readableContent() }.background(Palette.background).navigationTitle("Licenses").navigationBarTitleDisplayMode(.inline) }
    private func text(_ name: String) -> String { Bundle.main.url(forResource: name, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? String(localized: "Couldn't display the license text.") }
}
