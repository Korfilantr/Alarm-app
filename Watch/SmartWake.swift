import Foundation
import WatchKit
import CoreMotion

/// Runs the smart-alarm extended runtime session over the wake window, scores
/// wrist movement in 30-second epochs and rings at the first restless epoch,
/// or at the end of the window.
@MainActor
final class SmartWake: NSObject, ObservableObject, WKExtendedRuntimeSessionDelegate {
    static let shared = SmartWake()

    enum State: Equatable {
        case idle, armed, listening, ringing, done
    }

    @Published var plan: WatchWakePlan? { didSet { savePlan() } }
    @Published var state: State = .idle
    @Published var armedFor: Date? { didSet { UserDefaults.standard.set(armedFor?.timeIntervalSince1970, forKey: "armedFor") } }
    @Published var epochs: [Int] = []
    @Published var lastMessage: String?

    private var session: WKExtendedRuntimeSession?
    private let motion = CMMotionManager()
    private var epochCount = 0
    private var epochStart = Date()
    private var listeningSince = Date()
    private var endTimer: Timer?

    override init() {
        super.init()
        plan = WatchWakePlan.fromJSON(UserDefaults.standard.data(forKey: "plan"))
        if let t = UserDefaults.standard.object(forKey: "armedFor") as? Double {
            armedFor = Date(timeIntervalSince1970: t)
        }
        if let armedFor, armedFor > Date() { state = .armed }
    }

    private func savePlan() {
        UserDefaults.standard.set(plan?.jsonData(), forKey: "plan")
    }

    var isArmedForCurrentPlan: Bool {
        guard let plan, let armedFor else { return false }
        return abs(armedFor.timeIntervalSince(plan.windowStart)) < 1 && plan.windowEnd > Date()
    }

    // MARK: Arming

    /// Schedules the session for the plan's window. Must run while the app is active.
    func armIfNeeded() {
        guard WKApplication.shared().applicationState == .active else { return }
        guard let plan, plan.isSmart else { return }
        guard state != .listening && state != .ringing else { return }
        let now = Date()
        guard plan.windowEnd > now.addingTimeInterval(60) else { return }
        guard plan.windowStart < now.addingTimeInterval(35 * 3600) else {
            lastMessage = "Window is more than 36 hours away. Open Rise again the evening before."
            return
        }
        if isArmedForCurrentPlan && session != nil { return }

        session?.invalidate()
        let s = WKExtendedRuntimeSession()
        s.delegate = self
        session = s
        if plan.windowStart > now.addingTimeInterval(5) {
            s.start(at: plan.windowStart)
            state = .armed
        } else {
            s.start() // already inside the window
            state = .listening
        }
        armedFor = plan.windowStart
        lastMessage = nil
        WatchConnectivityManager.shared.send(WCKey.watchArmed, payload: plan.windowStart.timeIntervalSince1970.jsonData())
    }

    func disarm() {
        session?.invalidate()
        session = nil
        armedFor = nil
        state = .idle
    }

    /// The system relaunched us for a scheduled session.
    func adopt(_ s: WKExtendedRuntimeSession) {
        s.delegate = self
        session = s
    }

    // MARK: Ringing

    func ring(reason: String) {
        guard state != .ringing, let s = session else { return }
        state = .ringing
        lastMessage = reason
        stopMotion()
        s.notifyUser(hapticType: .notification) { _ in 2.0 }
        WatchConnectivityManager.shared.send(WCKey.wakeNow, payload: Date().timeIntervalSince1970.jsonData(), urgent: true)
    }

    /// Stop ringing. `fromPhone` is true when the phone alarm was stopped first.
    func stopRinging(fromPhone: Bool) {
        let wasRinging = state == .ringing
        state = .done
        stopMotion()
        endTimer?.invalidate()
        session?.invalidate()
        session = nil
        armedFor = nil
        if wasRinging && !fromPhone {
            WatchConnectivityManager.shared.send(WCKey.watchDismissed, urgent: true)
        }
    }

    // MARK: Motion scoring

    private var thresholds: (delta: Double, samples: Int) {
        switch plan?.sensitivity ?? .medium {
        case .low: return (0.10, 30)
        case .medium: return (0.06, 15)
        case .high: return (0.035, 8)
        }
    }

    private func startListening() {
        state = .listening
        epochs = []
        epochCount = 0
        epochStart = Date()
        listeningSince = Date()
        if let plan {
            let remaining = plan.windowEnd.timeIntervalSinceNow
            endTimer?.invalidate()
            endTimer = Timer.scheduledTimer(withTimeInterval: max(1, remaining), repeats: false) { [weak self] _ in
                Task { @MainActor in self?.ring(reason: "Wake time reached") }
            }
        }
        guard motion.isAccelerometerAvailable else { return }
        motion.accelerometerUpdateInterval = 0.1
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let self, let a = data?.acceleration else { return }
            self.process(a)
        }
    }

    private func process(_ a: CMAcceleration) {
        let magnitude = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
        if abs(magnitude - 1.0) > thresholds.delta { epochCount += 1 }
        let now = Date()
        guard now.timeIntervalSince(epochStart) >= 30 else { return }
        epochs.append(epochCount)
        let restless = epochCount >= thresholds.samples
        epochCount = 0
        epochStart = now
        // Ignore the first minute so arming or session start doesn't count.
        if restless && now.timeIntervalSince(listeningSince) > 60 {
            ring(reason: "Restless moment detected")
        }
    }

    private func stopMotion() {
        motion.stopAccelerometerUpdates()
    }

    // MARK: WKExtendedRuntimeSessionDelegate

    nonisolated func extendedRuntimeSessionDidStart(_ s: WKExtendedRuntimeSession) {
        Task { @MainActor in
            self.session = s
            self.startListening()
        }
    }

    nonisolated func extendedRuntimeSessionWillExpire(_ s: WKExtendedRuntimeSession) {
        Task { @MainActor in
            if self.state == .listening { self.ring(reason: "Window ended") }
        }
    }

    nonisolated func extendedRuntimeSession(_ s: WKExtendedRuntimeSession,
                                            didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
                                            error: Error?) {
        Task { @MainActor in
            guard self.session === s || self.session == nil else { return }
            let wasRinging = self.state == .ringing
            self.stopMotion()
            self.endTimer?.invalidate()
            self.session = nil
            self.armedFor = nil
            if wasRinging {
                // Stopped from the system alarm screen.
                self.state = .done
                WatchConnectivityManager.shared.send(WCKey.watchDismissed, urgent: true)
            } else if self.state != .done {
                self.state = .idle
                if reason != .none && reason != .sessionInProgress {
                    self.lastMessage = "Smart alarm stopped (\(Self.describe(reason))). Open Rise to arm again."
                }
            }
        }
    }

    nonisolated static func describe(_ r: WKExtendedRuntimeSessionInvalidationReason) -> String {
        switch r {
        case .none: return "ended"
        case .sessionInProgress: return "another session running"
        case .expired: return "expired"
        case .resignedFrontmost: return "app left the screen"
        case .suppressedBySystem: return "suppressed by the system"
        case .error: return "error"
        @unknown default: return "unknown"
        }
    }
}
