import SwiftUI

struct RoutinesView: View {
    @EnvironmentObject var store: RiseStore
    @State private var newPreset: WakePreset?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.presets) { preset in
                        NavigationLink {
                            PresetEditorView(preset: preset, isNew: false)
                        } label: {
                            PresetRow(preset: preset, badge: badge(for: preset))
                        }
                        .listRowBackground(Theme.card)
                    }
                    .onDelete { offsets in
                        let doomed = offsets.map { store.presets[$0] }
                        doomed.forEach(store.delete)
                        Task { await AlarmService.shared.reschedule() }
                    }
                } footer: {
                    Text("Each routine has its own wake time, smart window and morning steps. Use two of them with “Alternate weekly” for your early and late weeks.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.sky.ignoresSafeArea())
            .navigationTitle("Routines")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newPreset = WakePreset(name: "New routine", hour: 7, minute: 0, weekdays: [2, 3, 4, 5, 6])
                    } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $newPreset) { preset in
                NavigationStack { PresetEditorView(preset: preset, isNew: true) }
            }
        }
    }

    private func badge(for preset: WakePreset) -> String? {
        let s = store.schedule
        switch s.mode {
        case .off: return nil
        case .single: return s.primaryPresetID == preset.id ? "Active" : nil
        case .alternating:
            if s.primaryPresetID == preset.id { return "Week A" }
            if s.weekBPresetID == preset.id { return "Week B" }
            return nil
        }
    }
}

struct PresetRow: View {
    let preset: WakePreset
    let badge: String?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(preset.name).font(.headline)
                    if let badge {
                        Text(badge).font(.caption2.weight(.bold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.sun.opacity(0.2), in: Capsule())
                            .foregroundStyle(Theme.sun)
                    }
                }
                Text(preset.daysText + (preset.routine.smartWindowMinutes > 0 ? " · \(preset.routine.smartWindowMinutes) min window" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(preset.timeText)
                .font(.system(.title, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.sunrise)
        }
        .padding(.vertical, 4)
    }
}

struct PresetEditorView: View {
    @EnvironmentObject var store: RiseStore
    @Environment(\.dismiss) private var dismiss
    @State var preset: WakePreset
    let isNew: Bool

    private var timeBinding: Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: preset.hour, minute: preset.minute, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            preset.hour = c.hour ?? 7
            preset.minute = c.minute ?? 0
        })
    }

    var body: some View {
        Form {
            Section("Routine") {
                TextField("Name", text: $preset.name)
                DatePicker("Wake by", selection: timeBinding, displayedComponents: .hourAndMinute)
                WeekdayPicker(selection: $preset.weekdays)
            }

            Section {
                Stepper(value: $preset.routine.smartWindowMinutes, in: 0...30, step: 5) {
                    LabeledContent("Smart window", value: preset.routine.smartWindowMinutes == 0 ? "Off" : "\(preset.routine.smartWindowMinutes) min")
                }
                if preset.routine.smartWindowMinutes > 0 {
                    Picker("Sensitivity", selection: $preset.routine.sensitivity) {
                        ForEach(Sensitivity.allCases) { Text($0.label).tag($0) }
                    }
                }
            } header: {
                Text("Smart wake")
            } footer: {
                Text(preset.routine.smartWindowMinutes > 0
                     ? "Your watch listens for a restless moment (\(preset.routine.sensitivity.detail.lowercased())) in the last \(preset.routine.smartWindowMinutes) minutes before your wake time and rings then. If nothing happens, the alarm rings at the wake time. Watch limit: 30 minutes."
                     : "A regular alarm at the wake time.")
            }

            Section {
                Picker("Second button", selection: $preset.routine.secondaryButton) {
                    ForEach(SecondaryButton.allCases) { Text($0.label).tag($0) }
                }
                if preset.routine.secondaryButton == .snooze {
                    Stepper("Snooze \(preset.routine.snoozeMinutes) min", value: $preset.routine.snoozeMinutes, in: 1...30)
                }
                Stepper(value: $preset.routine.backupAlarmMinutes, in: 0...30) {
                    LabeledContent("Backup alarm", value: preset.routine.backupAlarmMinutes == 0 ? "Off" : "+\(preset.routine.backupAlarmMinutes) min")
                }
            } header: {
                Text("Alarm")
            } footer: {
                Text("Any button press silences an alarm, so the backup alarm rings again a few minutes after the wake time unless you've already started your morning.")
            }

            Section {
                Toggle("Re-alarm if I go back to bed", isOn: $preset.routine.stayUpGuard)
                if preset.routine.stayUpGuard {
                    Stepper("After stopping: \(preset.routine.guardMinutes) min", value: $preset.routine.guardMinutes, in: 1...15)
                    Stepper("To finish routine: \(preset.routine.routineTimeoutMinutes) min", value: $preset.routine.routineTimeoutMinutes, in: 2...30)
                }
            } header: {
                Text("Stay up")
            } footer: {
                Text("Stopping the alarm doesn't end the morning. The alarm keeps coming back until the routine below is done.")
            }

            Section {
                Toggle("Turn on lights", isOn: $preset.routine.lightsEnabled)
                if preset.routine.lightsEnabled {
                    TextField("Shortcut name", text: $preset.routine.lightsShortcut)
                        .textInputAutocapitalization(.words)
                    Button("Test shortcut") { Task { _ = await Lights.run(shortcut: preset.routine.lightsShortcut) } }
                }
            } header: {
                Text("Lights")
            } footer: {
                Text("Runs a shortcut from the Shortcuts app by its exact name, for example the one that turns on your Vox lights. It runs as the first step of the routine, so the room is lit before the camera needs to see you.")
            }

            Section {
                Toggle("Squats", isOn: $preset.routine.squatsEnabled)
                if preset.routine.squatsEnabled {
                    Stepper("\(preset.routine.squatCount) squats", value: $preset.routine.squatCount, in: 1...100)
                    Picker("Counted by", selection: $preset.routine.squatMethod) {
                        ForEach(SquatMethod.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                    }
                    Picker("Strictness", selection: $preset.routine.strictness) {
                        ForEach(Strictness.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            } header: {
                Text("Get moving")
            } footer: {
                Text(preset.routine.squatsEnabled ? preset.routine.squatMethod.detail + " Strict needs deeper squats." : "")
            }

            Section {
                Toggle("Check-ins", isOn: $preset.routine.checkInsEnabled)
                if preset.routine.checkInsEnabled {
                    Stepper("\(preset.routine.checkInCount) check-ins", value: $preset.routine.checkInCount, in: 1...6)
                    Stepper("Every \(preset.routine.checkInIntervalMinutes) min", value: $preset.routine.checkInIntervalMinutes, in: 2...60)
                    Stepper("Grace \(preset.routine.checkInGraceSeconds) s", value: $preset.routine.checkInGraceSeconds, in: 10...300, step: 10)
                }
            } header: {
                Text("After the routine")
            } footer: {
                Text("A quiet buzz on your watch every \(preset.routine.checkInIntervalMinutes) minutes. Tap I'm up within \(preset.routine.checkInGraceSeconds) seconds, or the full alarm rings again.")
            }

            if !isNew {
                Section {
                    Button("Delete routine", role: .destructive) {
                        store.delete(preset)
                        Task { await AlarmService.shared.reschedule() }
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(isNew ? "New routine" : preset.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isNew {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    store.update(preset)
                    Task { await AlarmService.shared.reschedule() }
                    dismiss()
                }
                .bold()
            }
        }
    }
}

struct WeekdayPicker: View {
    @Binding var selection: Set<Int>
    private let order = [2, 3, 4, 5, 6, 7, 1]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(order, id: \.self) { day in
                let on = selection.contains(day)
                Button {
                    if on { selection.remove(day) } else { selection.insert(day) }
                } label: {
                    Text(Calendar.current.veryShortWeekdaySymbols[day - 1])
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 34, height: 34)
                        .background(on ? AnyShapeStyle(Theme.sunrise) : AnyShapeStyle(Color.white.opacity(0.08)), in: Circle())
                        .foregroundStyle(on ? .black : .primary)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
