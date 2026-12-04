import Foundation
import WatchConnectivity

/// Talks to the Rise watch app: sends tonight's plan, receives smart-wake triggers
/// and squat progress. Everything degrades gracefully when the watch app isn't installed.
final class PhoneConnectivity: NSObject, WCSessionDelegate, ObservableObject {
    static let shared = PhoneConnectivity()

    @MainActor @Published var isPaired = false
    @MainActor @Published var isWatchAppInstalled = false
    @MainActor @Published var isReachable = false
    @MainActor @Published var watchSquatCount = 0
    @MainActor @Published var watchSquatsDone = false
    @MainActor @Published var lastArmedWindow: Date?

    private var pendingPlan: WatchWakePlan??

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func refreshState(_ session: WCSession) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor in
            self.isPaired = paired
            self.isWatchAppInstalled = installed
            self.isReachable = reachable
        }
    }

    func sendPlan(_ plan: WatchWakePlan?) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            pendingPlan = .some(plan)
            return
        }
        var context: [String: Any] = ["sent": Date().timeIntervalSince1970]
        if let data = plan?.jsonData() { context[WCKey.plan] = data }
        try? session.updateApplicationContext(context)
    }

    func send(_ type: String, payload: Data? = nil) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        var message: [String: Any] = [WCKey.type: type]
        if let payload { message[WCKey.payload] = payload }
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil) { _ in
                session.transferUserInfo(message)
            }
        } else {
            session.transferUserInfo(message)
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        refreshState(session)
        if let pending = pendingPlan {
            pendingPlan = nil
            sendPlan(pending)
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func sessionWatchStateDidChange(_ session: WCSession) { refreshState(session) }
    func sessionReachabilityDidChange(_ session: WCSession) { refreshState(session) }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        handle(message)
        replyHandler(["ok": true])
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }

    private func handle(_ message: [String: Any]) {
        guard let type = message[WCKey.type] as? String else { return }
        let payload = message[WCKey.payload] as? Data
        Task { @MainActor in
            switch type {
            case WCKey.wakeNow:
                let t = payload.flatMap { Double.fromJSON($0) }.map { Date(timeIntervalSince1970: $0) } ?? Date()
                RiseStore.shared.reload()
                await AlarmService.shared.smartWakeTriggered(at: t)
            case WCKey.squatProgress:
                self.watchSquatCount = payload.flatMap { Int.fromJSON($0) } ?? self.watchSquatCount
            case WCKey.squatsDone:
                self.watchSquatsDone = true
            case WCKey.watchArmed:
                self.lastArmedWindow = payload.flatMap { Double.fromJSON($0) }.map { Date(timeIntervalSince1970: $0) }
            case WCKey.watchDismissed:
                RiseStore.shared.reload()
                AlarmService.shared.stopAllAlerting()
                await AlarmService.shared.handleStopped(kind: "wake", alarmID: nil)
            default:
                break
            }
        }
    }
}
