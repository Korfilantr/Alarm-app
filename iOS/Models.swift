import Foundation

enum SquatMethod: String, Codable, CaseIterable, Identifiable {
    case camera, watch, phone
    var id: String { rawValue }
    var label: String {
        switch self {
        case .camera: return "Camera"
        case .watch: return "Watch"
        case .phone: return "Phone in hand"
        }
    }
    var symbol: String {
        switch self {
        case .camera: return "camera.viewfinder"
        case .watch: return "applewatch"
        case .phone: return "iphone.gen3"
        }
    }
    var detail: String {
        switch self {
        case .camera: return "Prop the phone up facing you. Joints are tracked on-device."
        case .watch: return "Counted by the watch on your wrist. Needs the Rise watch app."
        case .phone: return "Hold the phone against your chest while you squat."
        }
    }
}

enum SecondaryButton: String, Codable, CaseIterable, Identifiable {
    case routine, snooze, none
    var id: String { rawValue }
    var label: String {
        switch self {
        case .routine: return "Start routine"
        case .snooze: return "Snooze"
        case .none: return "None"
        }
    }
}

/// Everything that happens on a morning, configured per preset.
struct RoutineConfig: Codable, Equatable {
    // Wake
    var smartWindowMinutes: Int = 30          // 0 = plain alarm at wake time
    var sensitivity: Sensitivity = .medium
    var secondaryButton: SecondaryButton = .routine
    var snoozeMinutes: Int = 5
    var backupAlarmMinutes: Int = 5           // extra alarm after wake time in case the first is silenced by a button

    // Stay up
    var stayUpGuard: Bool = true
    var guardMinutes: Int = 3                 // re-alarm this long after stopping if the routine is not done
    var routineTimeoutMinutes: Int = 8        // re-alarm if the routine is started but not finished

    // Lights
    var lightsEnabled: Bool = true
    var lightsShortcut: String = "Lights On"

    // Squats
    var squatsEnabled: Bool = true
    var squatCount: Int = 15
    var squatMethod: SquatMethod = .camera
    var strictness: Strictness = .normal

    // Check-ins
    var checkInsEnabled: Bool = true
    var checkInCount: Int = 2
    var checkInIntervalMinutes: Int = 10
    var checkInGraceSeconds: Int = 30

    var hasRoutine: Bool { lightsEnabled || squatsEnabled }
}

struct WakePreset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var hour: Int
    var minute: Int
    /// Calendar weekdays, 1 = Sunday ... 7 = Saturday.
    var weekdays: Set<Int>
    var routine = RoutineConfig()

    var timeText: String {
        var c = DateComponents()
        c.hour = hour
        c.minute = minute
        let d = Calendar.current.date(from: c) ?? Date()
        return d.formatted(date: .omitted, time: .shortened)
    }

    var daysText: String {
        if weekdays.count == 7 { return "Every day" }
        if weekdays == [2, 3, 4, 5, 6] { return "Weekdays" }
        if weekdays == [1, 7] { return "Weekends" }
        if weekdays.isEmpty { return "Never" }
        let symbols = Calendar.current.shortWeekdaySymbols
        let order = [2, 3, 4, 5, 6, 7, 1]
        return order.filter { weekdays.contains($0) }.map { symbols[$0 - 1] }.joined(separator: " ")
    }

    static let earlyWeek = WakePreset(name: "Early week", hour: 6, minute: 30, weekdays: [2, 3, 4, 5, 6])
    static let lateWeek = WakePreset(name: "Late week", hour: 8, minute: 30, weekdays: [2, 3, 4, 5, 6])
}

enum ScheduleMode: String, Codable, CaseIterable, Identifiable {
    case single, alternating, off
    var id: String { rawValue }
    var label: String {
        switch self {
        case .single: return "One routine"
        case .alternating: return "Alternate weekly"
        case .off: return "Off"
        }
    }
}

struct Schedule: Codable, Equatable {
    var mode: ScheduleMode = .alternating
    var primaryPresetID: UUID?
    var weekBPresetID: UUID?
    /// Any date inside a week that counts as week A.
    var weekAAnchor: Date = Date()
    /// A wake date the person chose to skip.
    var skippedWake: Date?
}

/// One morning's record, for the history tab.
struct MorningLog: Codable, Identifiable, Equatable {
    var id = UUID()
    var presetName: String
    var scheduledWake: Date
    var smartWakeAt: Date?
    var stoppedAt: Date?
    var routineStartedAt: Date?
    var lightsAt: Date?
    var squatsDoneAt: Date?
    var squatMethod: SquatMethod?
    var routineDoneAt: Date?
    var reAlarms: Int = 0
    var checkInsPlanned: Int = 0
    var checkInsAcked: Int = 0
}

/// The state of the current morning, persisted so alarm intents running in the
/// background and the UI agree on what is still owed.
struct MorningSession: Codable, Equatable {
    var logID: UUID
    var presetID: UUID
    var started: Date
    var routineDone = false
    var lightsDone = false
    var squatsDone = false
    var guardAlarmID: UUID?
    var checkInAlarmIDs: [UUID] = []
    var checkInTimes: [Date] = []
}

/// IDs of alarms Rise has scheduled for the next wake.
struct ScheduledWake: Codable, Equatable {
    var wakeDate: Date
    var presetID: UUID
    var mainAlarmID: UUID
    var backupAlarmID: UUID?
}
