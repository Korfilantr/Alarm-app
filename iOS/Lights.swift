import Foundation
import UIKit

/// Runs one of the person's Shortcuts (for example a Vox "Lights On" shortcut).
/// iOS only lets apps run shortcuts by opening the Shortcuts app, which then
/// returns to Rise through the x-success callback.
enum Lights {
    static let callbackHost = "lights-done"

    @MainActor
    static func run(shortcut name: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        var c = URLComponents()
        c.scheme = "shortcuts"
        c.host = "x-callback-url"
        c.path = "/run-shortcut"
        c.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "x-success", value: "rise://\(callbackHost)"),
            URLQueryItem(name: "x-cancel", value: "rise://\(callbackHost)?cancelled=1"),
            URLQueryItem(name: "x-error", value: "rise://\(callbackHost)?error=1"),
        ]
        guard let url = c.url else { return false }
        return await UIApplication.shared.open(url)
    }
}
