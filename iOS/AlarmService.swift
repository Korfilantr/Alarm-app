import Foundation
import SwiftUI
import AlarmKit
import AppIntents

struct RiseAlarmMetadata: AlarmMetadata {
    var kind: String          // wake, backup, smart, guard, checkin, snooze, test
    var presetID: String?
}

/// Wraps AlarmKit: schedules the wake alarm, its backup, smart-wake alarms
/// triggered by the watch, stay-up guards and check-in escalations.
@MainActor
final class AlarmService: ObservableObject {
    static let shared = AlarmService()

    @Published var authorization: AlarmManager.AuthorizationState = AlarmManager.shared.authorizationState
    @Published var alertingAlarmIDs: Set<UUID> = []

    private var store: RiseStore { RiseStore.shared }
    private var observing = false

    func requestAuthorization() async -> Bool {
        do {
            authorization = try await AlarmManager.shared.requestAuthorization()
        } catch {
            store.lastError = "Alarm permission failed: \(error.localizedDescription)"
        }
        return authorization == .authorized
    }

    /// Watches AlarmKit state so the UI can react when an alarm is ringing.
    func startObserving() {
        guard !observing else { return }
        observing = true
        Task { @MainActor in
            for await alarms in AlarmManager.shared.alarmUpdates {
                let alerting = Set(alarms.filter { $0.state == .alerting }.map(\.id))
                self.alertingAlarmIDs = alerting
            }
        }
    }

    // MARK: Building alarms

    private func configuration(kind: String, title: String, date: Date, presetID: UUID?, secondary: SecondaryButton, alarmID: UUID)
        -> AlarmManager.AlarmConfiguration<RiseAlarmMetadata> {
        let tint = Color(red: 1.0, green: 0.55, blue: 0.15)
        let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill")
        let alert: AlarmPresentation.Alert
        var secondaryIntent: (any LiveActivityIntent)?
        switch secondary {
        case .routine:
            let button = AlarmButton(text: "I'm up", textColor: .white, systemImageName: "figure.cross.training")
            alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), stopButton: stop,
                                            secondaryButton: button, secondaryButtonBehavior: .custom)
            secondaryIntent = StartRoutineIntent(alarmID: alarmID.uuidString)
        case .snooze:
            let button = AlarmButton(text: "Snooze", textColor: .white, systemImageName: "zzz")
            alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), stopButton: stop,
                                            secondaryButton: button, secondaryButtonBehavior: .custom)
            secondaryIntent = SnoozeAlarmIntent(alarmID: alarmID.uuidString)
        case .none:
            alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), stopButton: stop)
        }
        let attributes = AlarmAttributes<RiseAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: RiseAlarmMetadata(kind: kind, presetID: presetID?.uuidString),
            tintColor: tint
        )
        return AlarmManager.AlarmConfiguration<RiseAlarmMetadata>(
            schedule: .fixed(date),
            attributes: attributes,
            stopIntent: StopRiseAlarmIntent(alarmID: alarmID.uuidString, kind: kind),
            secondaryIntent: secondaryIntent
        )
    }

    @discardableResult
    func schedule(kind: String, title: String, at date: Date, presetID: UUID?, secondary: SecondaryButton) async -> UUID? {
        if authorization != .authorized {
            guard await requestAuthorization() else { return nil }
        }
        let id = UUID()
        let config = configuration(kind: kind, title: title, date: max(date, Date().addingTimeInterval(1)),
                                   presetID: presetID, secondary: secondary, alarmID: id)
        do {
            _ = try await AlarmManager.shared.schedule(id: id, configuration: config)
            return id
        } catch {
            store.lastError = "Couldn't schedule alarm: \(error.localizedDescription)"
            return nil
        }
    }

    func cancel(_ id: UUID?) {
        guard let id else { return }
        try? AlarmManager.shared.cancel(id: id)
    }

    func stop(_ id: UUID?) {
        guard let id else { return }
        try? AlarmManager.shared.stop(id: id)
    }

    func stopAllAlerting() {
        let ids = (try? AlarmManager.shared.alarms.filter { $0.state == .alerting }.map(\.id)) ?? []
        for id in ids { try? AlarmManager.shared.stop(id: id) }
    }

    // MARK: Wake planning

    /// Cancels the planned wake alarms and schedules them again from the current
    /// presets and schedule. Call after any change and whenever the app wakes.
    func reschedule() async {
        let old = store.scheduled
        guard let next = store.nextWake() else {
            cancel(old?.mainAlarmID)
            cancel(old?.backupAlarmID)
            store.scheduled = nil
            PhoneConnectivity.shared.sendPlan(nil)
            return
        }
        // Keep alarms that already match, so reopening the app doesn't churn AlarmKit.
        if let old, old.wakeDate == next.date, old.presetID == next.preset.id,
           alarmExists(old.mainAlarmID),
           (next.preset.routine.backupAlarmMinutes == 0) == (old.backupAlarmID == nil) {
            PhoneConnectivity.shared.sendPlan(plan(for: next.date, preset: next.preset))
            return
        }
        cancel(old?.mainAlarmID)
        cancel(old?.backupAlarmID)

        let r = next.preset.routine
        guard let main = await schedule(kind: "wake", title: "Time to get up", at: next.date,
                                        presetID: next.preset.id, secondary: r.secondaryButton) else {
            store.scheduled = nil
            return
        }
        var backup: UUID?
        if r.backupAlarmMinutes > 0 {
            backup = await schedule(kind: "backup", title: "Still in bed?",
                                    at: next.date.addingTimeInterval(TimeInterval(r.backupAlarmMinutes * 60)),
                                    presetID: next.preset.id, secondary: r.secondaryButton)
        }
        store.scheduled = ScheduledWake(wakeDate: next.date, presetID: next.preset.id, mainAlarmID: main, backupAlarmID: backup)
        PhoneConnectivity.shared.sendPlan(plan(for: next.date, preset: next.preset))
    }

    func plan(for wake: Date, preset: WakePreset) -> WatchWakePlan {
        let window = TimeInterval(min(30, max(0, preset.routine.smartWindowMinutes)) * 60)
        return WatchWakePlan(windowStart: wake.addingTimeInterval(-window), windowEnd: wake,
                             sensitivity: preset.routine.sensitivity, presetName: preset.name)
    }

    private func alarmExists(_ id: UUID) -> Bool {
        (try? AlarmManager.shared.alarms.contains { $0.id == id }) ?? false
    }

    // MARK: Morning events

    /// The watch detected a restless moment: ring the phone now too.
    func smartWakeTriggered(at date: Date) async {
        guard let s = store.scheduled, abs(s.wakeDate.timeIntervalSince(date)) < 45 * 60 else { return }
        if let session = store.session, Date().timeIntervalSince(session.started) < 3600 { return } // already up
        let preset = store.preset(s.presetID)
        store.beginMorningIfNeeded(presetID: s.presetID, scheduledWake: s.wakeDate)
        store.updateCurrentLog { $0.smartWakeAt = date }
        await schedule(kind: "smart", title: "Good morning", at: Date().addingTimeInterval(1),
                       presetID: s.presetID, secondary: preset?.routine.secondaryButton ?? .routine)
    }

    /// Called from the alarm's Stop button (and anywhere else an alarm is stopped).
    func handleStopped(kind: String, alarmID: UUID?) async {
        if kind == "test" { return }
        if kind == "checkin" {
            store.updateCurrentLog { $0.reAlarms += 1 }
            return
        }
        PhoneConnectivity.shared.send(WCKey.stopRinging)
        let s = store.scheduled
        store.beginMorningIfNeeded(presetID: s?.presetID, scheduledWake: s?.wakeDate)
        store.updateCurrentLog { log in
            if log.stoppedAt == nil { log.stoppedAt = Date() } else { log.reAlarms += 1 }
        }
        guard let preset = store.sessionPreset else { return }
        if store.routinePending {
            if preset.routine.stayUpGuard {
                await armGuard(minutes: preset.routine.guardMinutes)
            }
        } else {
            await finishWakePhase()
        }
    }

    /// Re-alarm if the routine still isn't done after `minutes`.
    func armGuard(minutes: Int) async {
        guard var session = store.session else { return }
        cancel(session.guardAlarmID)
        session.guardAlarmID = await schedule(kind: "guard", title: "Back in bed? Finish your routine",
                                              at: Date().addingTimeInterval(TimeInterval(max(1, minutes) * 60)),
                                              presetID: session.presetID, secondary: .routine)
        store.session = session
    }

    /// The person is up: drop wake-phase alarms (backup, guard) and the planned
    /// main alarm if a smart wake happened early, then plan the next morning.
    func finishWakePhase() async {
        if let s = store.scheduled {
            cancel(s.mainAlarmID)
            cancel(s.backupAlarmID)
            store.scheduled = nil
        }
        if var session = store.session {
            cancel(session.guardAlarmID)
            session.guardAlarmID = nil
            store.session = session
        }
        await reschedule()
    }

    /// Routine finished: stop guards and set up check-ins.
    func routineCompleted() async {
        guard var session = store.session, let preset = store.sessionPreset else { return }
        session.routineDone = true
        store.session = session
        store.updateCurrentLog { $0.routineDoneAt = Date() }
        await finishWakePhase()
        await scheduleCheckIns(preset: preset)
    }

    /// Sick day: end the morning without re-alarms or check-ins.
    func skipRoutine() async {
        guard var session = store.session else { return }
        session.routineDone = true
        store.session = session
        await finishWakePhase()
    }

    func scheduleCheckIns(preset: WakePreset) async {
        guard preset.routine.checkInsEnabled, preset.routine.checkInCount > 0, var session = store.session else { return }
        for id in session.checkInAlarmIDs { cancel(id) }
        let r = preset.routine
        var ids: [UUID] = []
        var times: [Date] = []
        for i in 1...r.checkInCount {
            let at = Date().addingTimeInterval(TimeInterval(i * r.checkInIntervalMinutes * 60))
            let escalation = at.addingTimeInterval(TimeInterval(r.checkInGraceSeconds))
            if let id = await schedule(kind: "checkin", title: "Missed check-in. Get up!", at: escalation,
                                       presetID: preset.id, secondary: .none) {
                ids.append(id)
                times.append(at)
            }
        }
        session.checkInAlarmIDs = ids
        session.checkInTimes = times
        store.session = session
        store.updateCurrentLog { $0.checkInsPlanned = ids.count }
        CheckInNotifier.schedule(times: times, graceSeconds: r.checkInGraceSeconds)
    }

    /// "I'm up" on check-in `index`: cancel its escalation alarm.
    func acknowledgeCheckIn(index: Int) {
        guard var session = store.session, index >= 0, index < session.checkInAlarmIDs.count else { return }
        cancel(session.checkInAlarmIDs[index])
        store.updateCurrentLog { $0.checkInsAcked += 1 }
        session.checkInTimes[index] = .distantPast
        store.session = session
    }

    func snooze(alarmID: UUID?) async {
        stop(alarmID)
        let preset = store.preset(store.scheduled?.presetID) ?? store.sessionPreset
        let minutes = preset?.routine.snoozeMinutes ?? 5
        await schedule(kind: "snooze", title: "Snooze over", at: Date().addingTimeInterval(TimeInterval(minutes * 60)),
                       presetID: preset?.id, secondary: .routine)
    }

    func testAlarm(in seconds: Int) async {
        await schedule(kind: "test", title: "Rise test alarm", at: Date().addingTimeInterval(TimeInterval(seconds)),
                       presetID: nil, secondary: .none)
    }
}

// MARK: - Intents run by the alarm's buttons

struct StopRiseAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop alarm"
    static let isDiscoverable = false

    @Parameter(title: "Alarm ID") var alarmID: String
    @Parameter(title: "Kind") var kind: String

    init() {}
    init(alarmID: String, kind: String) {
        self.alarmID = alarmID
        self.kind = kind
    }

    func perform() async throws -> some IntentResult {
        let id = UUID(uuidString: alarmID)
        await MainActor.run {
            RiseStore.shared.reload()
            AlarmService.shared.stop(id)
        }
        await AlarmService.shared.handleStopped(kind: kind, alarmID: id)
        return .result()
    }
}

struct StartRoutineIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start morning routine"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    @Parameter(title: "Alarm ID") var alarmID: String

    init() {}
    init(alarmID: String) { self.alarmID = alarmID }

    func perform() async throws -> some IntentResult {
        let id = UUID(uuidString: alarmID)
        await MainActor.run {
            RiseStore.shared.reload()
            AlarmService.shared.stop(id)
        }
        await AlarmService.shared.handleStopped(kind: "wake", alarmID: id)
        await MainActor.run {
            if RiseStore.shared.routinePending { RiseStore.shared.showMorningFlow = true }
        }
        return .result()
    }
}

struct SnoozeAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Snooze"
    static let isDiscoverable = false

    @Parameter(title: "Alarm ID") var alarmID: String

    init() {}
    init(alarmID: String) { self.alarmID = alarmID }

    func perform() async throws -> some IntentResult {
        await MainActor.run { RiseStore.shared.reload() }
        await AlarmService.shared.snooze(alarmID: UUID(uuidString: alarmID))
        return .result()
    }
}
