import SwiftUI
import AlarmKit

struct TonightView: View {
    @EnvironmentObject var store: RiseStore
    @EnvironmentObject var alarms: AlarmService
    @EnvironmentObject var watch: PhoneConnectivity
    @State private var showSettings = false
    @State private var editingPreset: WakePreset?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if alarms.authorization != .authorized { permissionCard }
                    if store.routinePending { pendingCard }
                    heroCard
                    scheduleCard
                    watchCard
                    if let err = store.lastError {
                        Card {
                            Label(err, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote).foregroundStyle(.orange)
                            Button("Dismiss") { store.lastError = nil }.font(.footnote)
                        }
                    }
                }
                .padding()
            }
            .background(Theme.sky.ignoresSafeArea())
            .navigationTitle("Rise")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(item: $editingPreset) { preset in
                NavigationStack { PresetEditorView(preset: preset, isNew: false) }
            }
        }
    }

    private var next: (date: Date, preset: WakePreset)? { store.nextWake() }

    private var permissionCard: some View {
        Card {
            Label("Alarms aren't allowed yet", systemImage: "alarm.waves.left.and.right.fill")
                .font(.headline)
            Text("Rise needs alarm permission to ring through silent mode and Focus.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button("Allow alarms") {
                Task {
                    _ = await alarms.requestAuthorization()
                    await alarms.reschedule()
                }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    private var pendingCard: some View {
        Card {
            Label("Your morning routine isn't done", systemImage: "figure.strengthtraining.functional")
                .font(.headline)
            Text("The alarm will come back until you finish it.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button("Start routine") { store.showMorningFlow = true }
                .buttonStyle(PrimaryButtonStyle())
        }
    }

    private var heroCard: some View {
        Card(padding: 20) {
            if let next {
                let preset = next.preset
                let window = preset.routine.smartWindowMinutes
                HStack(alignment: .firstTextBaseline) {
                    Text(next.date.dayLabel.uppercased())
                        .font(.caption.weight(.bold)).foregroundStyle(Theme.sun)
                    Spacer()
                    Text(preset.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(next.date.shortTime)
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.sunrise)
                    .contentTransition(.numericText())
                if window > 0 {
                    let start = next.date.addingTimeInterval(TimeInterval(-window * 60))
                    Label("Smart window \(start.shortTime) – \(next.date.shortTime)", systemImage: "waveform.path.ecg")
                        .font(.subheadline)
                } else {
                    Label("Regular alarm, no smart window", systemImage: "alarm")
                        .font(.subheadline)
                }
                Text("In \(next.date.timeIntervalSinceNow.hoursMinutes)")
                    .font(.footnote).foregroundStyle(.secondary)
                routineChips(preset.routine)
                HStack(spacing: 10) {
                    Button("Edit routine") { editingPreset = preset }
                        .buttonStyle(SecondaryButtonStyle())
                    Button("Skip this one") {
                        store.skipNext()
                        Task { await alarms.reschedule() }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                if store.schedule.skippedWake != nil {
                    Button("Undo skip") {
                        store.unskip()
                        Task { await alarms.reschedule() }
                    }
                    .font(.footnote)
                }
            } else {
                Text("No alarm set")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                Text(store.schedule.mode == .off ? "Rise is turned off." : "None of your routines has a day selected.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func routineChips(_ r: RoutineConfig) -> some View {
        let columns = [GridItem(.adaptive(minimum: 120), spacing: 8, alignment: .leading)]
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            if r.lightsEnabled { StepChip(symbol: "lightbulb.max.fill", text: "Lights") }
            if r.squatsEnabled { StepChip(symbol: r.squatMethod.symbol, text: "\(r.squatCount) squats") }
            if r.checkInsEnabled {
                StepChip(symbol: "applewatch.radiowaves.left.and.right", text: "\(r.checkInCount) check-ins")
            }
            if r.stayUpGuard { StepChip(symbol: "arrow.uturn.backward.circle", text: "Re-alarm \(r.guardMinutes) min") }
        }
        .padding(.top, 4)
    }

    private var scheduleCard: some View {
        Card {
            Text("Schedule").font(.headline)
            Picker("Mode", selection: Binding(get: { store.schedule.mode }, set: { mode in
                store.schedule.mode = mode
                Task { await alarms.reschedule() }
            })) {
                ForEach(ScheduleMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)

            switch store.schedule.mode {
            case .single:
                presetPicker("Routine", selection: \.primaryPresetID)
            case .alternating:
                presetPicker("Week A", selection: \.primaryPresetID)
                presetPicker("Week B", selection: \.weekBPresetID)
                HStack {
                    Text("This week is")
                    Spacer()
                    Picker("This week", selection: Binding(get: { store.isWeekA(Date()) }, set: { isA in
                        store.setThisWeekIsA(isA)
                        Task { await alarms.reschedule() }
                    })) {
                        Text("Week A").tag(true)
                        Text("Week B").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                }
                .font(.subheadline)
            case .off:
                Text("No alarms will ring until you turn this back on.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func presetPicker(_ title: String, selection: WritableKeyPath<Schedule, UUID?>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Picker(title, selection: Binding(get: { store.schedule[keyPath: selection] }, set: { id in
                store.schedule[keyPath: selection] = id
                Task { await alarms.reschedule() }
            })) {
                ForEach(store.presets) { p in
                    Text("\(p.name) · \(p.timeText)").tag(Optional(p.id))
                }
            }
            .tint(Theme.sun)
        }
        .font(.subheadline)
    }

    private var watchCard: some View {
        Card {
            HStack {
                Image(systemName: "applewatch").font(.title2).foregroundStyle(Theme.sun)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Watch").font(.headline)
                    Text(watchStatus).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if watch.isWatchAppInstalled, let next, next.preset.routine.smartWindowMinutes > 0 {
                Text("Open Rise on your watch before bed so it can listen for a restless moment in the window.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var watchStatus: String {
        if !watch.isPaired { return "No watch paired" }
        if !watch.isWatchAppInstalled {
            return "Watch app not installed. Alarms and check-ins still reach your watch as alerts, but the smart window needs the watch app."
        }
        if let armed = watch.lastArmedWindow, armed > Date() {
            return "Armed for \(armed.shortTime)"
        }
        return watch.isReachable ? "Connected" : "Installed"
    }
}
