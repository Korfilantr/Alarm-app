import Foundation

// Types shared by the iPhone app and the watch app.

enum Sensitivity: String, Codable, CaseIterable, Identifiable {
    case low, medium, high
    var id: String { rawValue }
    var label: String {
        switch self {
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }
    var detail: String {
        switch self {
        case .low: return "Only clear tossing and turning"
        case .medium: return "Shifts and restless moments"
        case .high: return "Small wrist movements count"
        }
    }
}

enum Strictness: String, Codable, CaseIterable, Identifiable {
    case easy, normal, strict
    var id: String { rawValue }
    var label: String {
        switch self {
        case .easy: return "Easy"
        case .normal: return "Normal"
        case .strict: return "Strict"
        }
    }
}

/// Tonight's smart-wake plan, sent from the phone to the watch.
struct WatchWakePlan: Codable, Equatable {
    var windowStart: Date
    var windowEnd: Date
    var sensitivity: Sensitivity
    var presetName: String

    var isSmart: Bool { windowEnd.timeIntervalSince(windowStart) >= 60 }
}

/// Message keys for WatchConnectivity.
enum WCKey {
    static let type = "type"
    static let payload = "payload"

    // phone -> watch
    static let plan = "plan"                 // applicationContext: WatchWakePlan JSON
    static let stopRinging = "stopRinging"   // message: stop the watch alarm
    static let startSquats = "startSquats"   // message: payload SquatRequest JSON
    static let cancelSquats = "cancelSquats"

    // watch -> phone
    static let wakeNow = "wakeNow"           // message/userInfo: payload Date (timeIntervalSince1970)
    static let squatProgress = "squatProgress" // message: payload Int
    static let squatsDone = "squatsDone"     // message/userInfo
    static let watchArmed = "watchArmed"     // userInfo: payload Date window start
    static let watchDismissed = "watchDismissed"
}

struct SquatRequest: Codable {
    var target: Int
    var strictness: Strictness
}

extension Encodable {
    func jsonData() -> Data? { try? JSONEncoder().encode(self) }
}

extension Decodable {
    static func fromJSON(_ data: Data?) -> Self? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}
