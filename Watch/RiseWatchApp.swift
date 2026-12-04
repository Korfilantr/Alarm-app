import SwiftUI
import WatchKit
import CoreMotion

// Test build: proves a smart-alarm extended runtime session starts, receives
// accelerometer data in the background, and can ring the watch.

final class AppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        // The system relaunches us to hand over a scheduled session; we must set its delegate.
        SmartAlarm.shared.adopt(extendedRuntimeSession)
    }
}

@MainActor
final class SmartAlarm: NSObject, ObservableObject, WKExtendedRuntimeSessionDelegate {
    static let shared = SmartAlarm()

    @Published var status = "Idle"
    @Published var minutesAhead = 1
    @Published var samples = 0
    @Published var movements = 0

    private var session: WKExtendedRuntimeSession?
    private let motion = CMMotionManager()

    func schedule() {
        session?.invalidate()
        let s = WKExtendedRuntimeSession()
        s.delegate = self
        let start = Date().addingTimeInterval(TimeInterval(minutesAhead * 60))
        s.start(at: start)
        session = s
        status = "Scheduled for \(start.formatted(date: .omitted, time: .shortened))"
    }

    func adopt(_ s: WKExtendedRuntimeSession) {
        s.delegate = self
        session = s
    }

    func stop() {
        motion.stopAccelerometerUpdates()
        session?.invalidate()
        session = nil
        status = "Stopped. \(samples) samples, \(movements) movements"
    }

    // MARK: WKExtendedRuntimeSessionDelegate

    nonisolated func extendedRuntimeSessionDidStart(_ s: WKExtendedRuntimeSession) {
        Task { @MainActor in
            self.status = "Session running"
            self.samples = 0
            self.movements = 0
            self.startMotion()
            // Test: ring 60 s after the session starts.
            try? await Task.sleep(for: .seconds(60))
            self.status = "Ringing (\(self.samples) samples, \(self.movements) movements)"
            s.notifyUser(hapticType: .notification) { _ in 2.0 }
        }
    }

    nonisolated func extendedRuntimeSessionWillExpire(_ s: WKExtendedRuntimeSession) {
        Task { @MainActor in self.status = "Session about to expire" }
    }

    nonisolated func extendedRuntimeSession(_ s: WKExtendedRuntimeSession,
                                            didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
                                            error: Error?) {
        Task { @MainActor in
            self.motion.stopAccelerometerUpdates()
            self.status = "Ended: reason \(reason.rawValue) \(error?.localizedDescription ?? "")"
        }
    }

    private func startMotion() {
        guard motion.isAccelerometerAvailable else { status = "No accelerometer"; return }
        motion.accelerometerUpdateInterval = 0.1
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let self, let a = data?.acceleration else { return }
            self.samples += 1
            let magnitude = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            if abs(magnitude - 1.0) > 0.08 { self.movements += 1 }
        }
    }
}

@main
struct RiseWatchApp: App {
    @WKApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        WindowGroup { WatchContentView() }
    }
}

struct WatchContentView: View {
    @ObservedObject private var alarm = SmartAlarm.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Stepper("Start in \(alarm.minutesAhead) min", value: $alarm.minutesAhead, in: 1...60)
                Button("Schedule smart alarm") { alarm.schedule() }
                Button("Stop", role: .destructive) { alarm.stop() }
                Text(alarm.status).font(.footnote)
                Text("Samples \(alarm.samples) · moves \(alarm.movements)").font(.caption2)
            }
        }
    }
}
