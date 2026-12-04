import Foundation
import SwiftUI

/// App state, persisted to UserDefaults as JSON. Shared by the UI, alarm intents
/// (which can run while the app is in the background) and the watch connection.
@MainActor
final class RiseStore: ObservableObject {
    static let shared = RiseStore()

    @Published var presets: [WakePreset] { didSet { save() } }
    @Published var schedule: Schedule { didSet { save() } }
    @Published var logs: [MorningLog] { didSet { save() } }
    @Published var session: MorningSession? { didSet { save() } }
    @Published var scheduled: ScheduledWake? { didSet { save() } }
    @Published var showMorningFlow = false
    @Published var hasOnboarded: Bool { didSet { save() } }
    @Published var lastError: String?

    private let defaults = UserDefaults.standard
    private var loading = true

    private init() {
        let d = UserDefaults.standard
        let early = WakePreset.earlyWeek
        let late = WakePreset.lateWeek
        presets = [WakePreset].fromJSON(d.data(forKey: "presets")) ?? [early, late]
        schedule = Schedule.fromJSON(d.data(forKey: "schedule"))
            ?? Schedule(mode: .alternating, primaryPresetID: early.id, weekBPresetID: late.id, weekAAnchor: Date())
        logs = [MorningLog].fromJSON(d.data(forKey: "logs")) ?? []
        session = MorningSession.fromJSON(d.data(forKey: "session"))
        scheduled = ScheduledWake.fromJSON(d.data(forKey: "scheduled"))
        hasOnboarded = d.bool(forKey: "hasOnboarded")
        loading = false
    }

    /// Re-read state that a background intent may have changed.
    func reload() {
        loading = true
        if let s = MorningSession.fromJSON(defaults.data(forKey: "session")) { session = s }
        if let l = [MorningLog].fromJSON(defaults.data(forKey: "logs")) { logs = l }
        if let w = ScheduledWake.fromJSON(defaults.data(forKey: "scheduled")) { scheduled = w }
        loading = false
    }

    private func save() {
        guard !loading else { return }
        defaults.set(presets.jsonData(), forKey: "presets")
        defaults.set(schedule.jsonData(), forKey: "schedule")
        defaults.set(logs.jsonData(), forKey: "logs")
        defaults.set(session?.jsonData(), forKey: "session")
        defaults.set(scheduled?.jsonData(), forKey: "scheduled")
        defaults.set(hasOnboarded, forKey: "hasOnboarded")
    }

    // MARK: Presets

    func preset(_ id: UUID?) -> WakePreset? {
        guard let id else { return nil }
        return presets.first { $0.id == id }
    }

    func update(_ preset: WakePreset) {
        if let i = presets.firstIndex(where: { $0.id == preset.id }) {
            presets[i] = preset
        } else {
            presets.append(preset)
        }
        if schedule.primaryPresetID == nil { schedule.primaryPresetID = preset.id }
    }

    func delete(_ preset: WakePreset) {
        presets.removeAll { $0.id == preset.id }
        if schedule.primaryPresetID == preset.id { schedule.primaryPresetID = presets.first?.id }
        if schedule.weekBPresetID == preset.id { schedule.weekBPresetID = nil }
    }

    // MARK: Schedule

    private var calendar: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2 // weeks start on Monday
        return c
    }

    /// True when `day` falls in a week-A week of the rotation.
    func isWeekA(_ day: Date) -> Bool {
        let cal = calendar
        guard let a = cal.dateInterval(of: .weekOfYear, for: schedule.weekAAnchor)?.start,
              let b = cal.dateInterval(of: .weekOfYear, for: day)?.start else { return true }
        let days = cal.dateComponents([.day], from: a, to: b).day ?? 0
        let weeks = Int((Double(days) / 7.0).rounded())
        return weeks % 2 == 0
    }

    func setThisWeekIsA(_ isA: Bool) {
        schedule.weekAAnchor = isA ? Date() : (calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date())
    }

    func presetFor(day: Date) -> WakePreset? {
        switch schedule.mode {
        case .off: return nil
        case .single: return preset(schedule.primaryPresetID) ?? presets.first
        case .alternating:
            let a = preset(schedule.primaryPresetID) ?? presets.first
            let b = preset(schedule.weekBPresetID) ?? a
            return isWeekA(day) ? a : b
        }
    }

    /// The next wake time and the preset that owns it, honouring a skipped wake.
    func nextWake(after now: Date = Date(), honourSkip: Bool = true) -> (date: Date, preset: WakePreset)? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        for offset in 0..<21 {
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  let preset = presetFor(day: day) else { continue }
            let weekday = cal.component(.weekday, from: day)
            guard preset.weekdays.contains(weekday) else { continue }
            guard let date = cal.date(bySettingHour: preset.hour, minute: preset.minute, second: 0, of: day) else { continue }
            guard date > now.addingTimeInterval(30) else { continue }
            if honourSkip, let skipped = schedule.skippedWake, abs(skipped.timeIntervalSince(date)) < 60 { continue }
            return (date, preset)
        }
        return nil
    }

    func skipNext() {
        if let next = nextWake() { schedule.skippedWake = next.date }
    }

    func unskip() { schedule.skippedWake = nil }

    var nextIsSkipped: Bool {
        guard let skipped = schedule.skippedWake, let raw = nextWake(honourSkip: false) else { return false }
        return abs(skipped.timeIntervalSince(raw.date)) < 60
    }

    // MARK: Logs

    func updateLog(_ id: UUID, _ change: (inout MorningLog) -> Void) {
        guard let i = logs.firstIndex(where: { $0.id == id }) else { return }
        change(&logs[i])
    }

    func updateCurrentLog(_ change: (inout MorningLog) -> Void) {
        guard let id = session?.logID else { return }
        updateLog(id, change)
    }

    /// Starts (or returns) the session for the morning whose alarm just went off.
    @discardableResult
    func beginMorningIfNeeded(presetID: UUID?, scheduledWake: Date?) -> MorningSession? {
        if let s = session, !s.routineDone, Date().timeIntervalSince(s.started) < 4 * 3600 {
            return s
        }
        let pid = presetID ?? scheduled?.presetID ?? presets.first?.id
        guard let pid, let preset = preset(pid) else { return nil }
        let log = MorningLog(presetName: preset.name, scheduledWake: scheduledWake ?? scheduled?.wakeDate ?? Date())
        logs.insert(log, at: 0)
        if logs.count > 120 { logs.removeLast(logs.count - 120) }
        let s = MorningSession(logID: log.id, presetID: pid, started: Date(),
                               lightsDone: !preset.routine.lightsEnabled,
                               squatsDone: !preset.routine.squatsEnabled)
        session = s
        return s
    }

    var sessionPreset: WakePreset? { preset(session?.presetID) }

    /// The routine is owed when a morning started and isn't finished yet.
    var routinePending: Bool {
        guard let s = session, !s.routineDone else { return false }
        guard let p = preset(s.presetID), p.routine.hasRoutine else { return false }
        return Date().timeIntervalSince(s.started) < 4 * 3600
    }
}
