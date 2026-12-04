import Foundation
import CoreMotion
import WatchKit

/// Counts squats from wrist motion and reports progress to the phone.
@MainActor
final class WatchSquats: ObservableObject {
    static let shared = WatchSquats()

    @Published var active = false
    @Published var reps = 0
    @Published var target = 15

    private let motion = CMMotionManager()
    private var detector = MotionRepDetector(strictness: .normal)

    func begin(_ request: SquatRequest) {
        target = request.target
        detector = MotionRepDetector(strictness: request.strictness)
        reps = 0
        active = true
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 50.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let m = data else { return }
            let g = m.gravity
            let u = m.userAcceleration
            let vertical = u.x * g.x + u.y * g.y + u.z * g.z
            if self.detector.add(verticalAcceleration: vertical, at: m.timestamp) {
                self.counted()
            }
        }
    }

    private func counted() {
        reps = detector.reps
        WKInterfaceDevice.current().play(.click)
        WatchConnectivityManager.shared.send(WCKey.squatProgress, payload: reps.jsonData())
        if reps >= target {
            WKInterfaceDevice.current().play(.success)
            WatchConnectivityManager.shared.send(WCKey.squatsDone, urgent: true)
            finish()
        }
    }

    func cancel() { finish() }

    private func finish() {
        motion.stopDeviceMotionUpdates()
        active = false
    }
}
