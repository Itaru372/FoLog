import SwiftUI
import SwiftData

struct SchedulesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\FocusSchedule.hour), SortDescriptor(\FocusSchedule.minute)]) private var schedules: [FocusSchedule]
    let service: ScheduleService
    @State private var adding = false
    @State private var editing: FocusSchedule?
    @State private var errorMessage: String?
    var body: some View {
        NavigationStack {
            List {
                if schedules.isEmpty {
                    EmptyCard(title: "No schedules yet", symbol: "calendar")
                        .readableContent()
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                ForEach(schedules) { schedule in
                    HStack {
                        Button { editing = schedule } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(format: "%02d:%02d", schedule.hour, schedule.minute)).font(.system(.title, design: .rounded, weight: .black)).monospacedDigit()
                                Text("\(schedule.title) · \(DurationCopy.minutes(schedule.durationMinutes))").font(.subheadline)
                                Text(ScheduleWeekdays.summary(schedule.weekdays)).font(.caption).foregroundStyle(Palette.supportingText)
                                    .accessibilityLabel(ScheduleWeekdays.accessibilitySummary(schedule.weekdays))
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }.buttonStyle(TactileSelection()).accessibilityHint("Edit schedule")
                        Toggle("Enable \(schedule.title)", isOn: Binding(get: { schedule.enabled }, set: { value in schedule.enabled = value; persistAndNotify() })).labelsHidden()
                    }
                    .padding(Space.md).background(Palette.surface, in: .rect(cornerRadius: Radius.lg))
                    .readableContent()
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: Space.lg, bottom: 6, trailing: Space.lg))
                    .swipeActions { Button("Delete", role: .destructive) { context.delete(schedule); persistAndNotify() } }
                }
            }.listStyle(.plain).scrollContentBackground(.hidden).navigationTitle("Schedules")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                    ToolbarItem(placement: .primaryAction) {
                        Button { adding = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel("Add schedule")
                    }
                }
                .sheet(isPresented: $adding) { ScheduleEditor(service: service) }
                .sheet(item: $editing) { schedule in ScheduleEditor(service: service, existing: schedule) }
                .messageAlert("Schedule notifications", message: $errorMessage)
        }.calendarSheet()
    }
    private func persistAndNotify() {
        do { try context.save() } catch { errorMessage = String(localized: "Couldn't save the schedule."); return }
        Task { do { try await service.update(try context.fetch(FetchDescriptor<FocusSchedule>())) } catch { errorMessage = ScheduleError.userMessage(for: error) } }
    }
}

struct ScheduleEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let service: ScheduleService
    var existing: FocusSchedule?
    @State private var title = String(localized: "My focus time")
    @State private var time = Calendar.current.date(from: DateComponents(hour: 19, minute: 0)) ?? .now
    @State private var days = Set([2, 3, 4, 5, 6])
    @State private var minutes = 25
    @State private var subject = Subject.unknown
    @SwiftUI.FocusState private var editingTitle: Bool
    // A failed save keeps the editor open; a saved schedule with a notification problem closes it.
    @State private var saveFailure: String?
    @State private var savedNotice: String?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.sm) {
                    Card {
                        HStack(spacing: Space.sm) {
                            Image(systemName: "pencil.line")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Palette.interactive)
                                .accessibilityHidden(true)
                            TextField("Schedule name", text: $title)
                                .font(.headline)
                                .submitLabel(.done)
                                .focused($editingTitle)
                                .frame(minHeight: 40)
                            if editingTitle && !title.isEmpty {
                                Button { title = "" } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.body)
                                        .foregroundStyle(Palette.secondary)
                                        .frame(width: 32, height: 32)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Clear schedule name")
                                .transition(.scale(scale: 0.7).combined(with: .opacity))
                            }
                        }
                        .padding(.horizontal, Space.sm)
                        .padding(.vertical, 4)
                        .background(Palette.background, in: .rect(cornerRadius: Radius.sm))
                        .overlay {
                            RoundedRectangle(cornerRadius: Radius.sm)
                                .strokeBorder(editingTitle ? Palette.interactive : Palette.line, lineWidth: editingTitle ? 1.5 : 1)
                        }
                        .contentShape(.rect(cornerRadius: Radius.sm))
                        .onTapGesture { editingTitle = true }
                        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: editingTitle)
                        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: title.isEmpty)
                        Divider()
                        DatePicker("Start time", selection: $time, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.compact).font(.headline)
                        Divider()
                        SubjectMenu(subject: $subject)
                    }
                    Card {
                        MinuteSlider(title: "Focus duration", minutes: $minutes)
                    }
                    Card {
                        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                            Text("Repeat").font(.headline)
                            Spacer(minLength: Space.xs)
                            if !days.isEmpty {
                                Text(ScheduleWeekdays.summary(Array(days)))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Palette.supportingText)
                                    .contentTransition(.opacity)
                                    .accessibilityHidden(true)
                            }
                        }
                        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: days)
                        HStack(spacing: 4) {
                            ForEach(1...7, id: \.self) { day in
                                let selected = days.contains(day)
                                Button {
                                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                                        if selected { days.remove(day) } else { days.insert(day) }
                                    }
                                } label: {
                                    Text(ScheduleWeekdays.shortSymbol(day))
                                        .font(.callout.bold())
                                        .foregroundStyle(selected ? Palette.onYellow : Palette.ink)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(selected ? Palette.yellow : Palette.line, in: Capsule())
                                }.buttonStyle(TactileSelection())
                                    .accessibilityLabel(ScheduleWeekdays.fullSymbol(day)).accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }
                }.padding(.horizontal, Space.lg).padding(.vertical, Space.sm).readableContent()
            }.scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
            .navigationTitle(existing == nil ? String(localized: "New Schedule") : String(localized: "Edit Schedule")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(days.isEmpty || title.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
        }.calendarSheet().onAppear { if let existing { title = existing.title; days = Set(existing.weekdays); minutes = existing.durationMinutes; subject = Subject(rawValue: existing.subject) ?? .unknown; time = Calendar.current.date(from: DateComponents(hour: existing.hour, minute: existing.minute)) ?? .now } }
            .messageAlert("Couldn't save", message: $saveFailure)
            .messageAlert("Schedule saved", message: $savedNotice, buttonTitle: "Close") { dismiss() }
    }
    private func save() {
        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        if let existing { existing.title = String(title.prefix(40)); existing.hour = components.hour ?? 19; existing.minute = components.minute ?? 0; existing.weekdays = Array(days); existing.durationMinutes = minutes; existing.subject = subject.rawValue }
        else { context.insert(FocusSchedule(title: String(title.prefix(40)), hour: components.hour ?? 19, minute: components.minute ?? 0, weekdays: Array(days), durationMinutes: minutes, subject: subject)) }
        do { try context.save() } catch { saveFailure = String(localized: "Check available storage and try again."); return }
        Task { do { try await service.update(try context.fetch(FetchDescriptor<FocusSchedule>())); dismiss() } catch { savedNotice = ScheduleError.userMessage(for: error) } }
    }
}

private extension View {
    func calendarSheet() -> some View {
        // Partial-height sheets supply native Liquid Glass on iOS 26+.
        // Leave their background and corner shape to the system.
        presentationDetents([.fraction(0.75)])
            .presentationDragIndicator(.visible)
            .presentationSizing(.page)
            .presentationContentInteraction(.scrolls)
    }
}
