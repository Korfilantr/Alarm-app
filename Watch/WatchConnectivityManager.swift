import Foundation
import WatchConnectivity

final class WatchConnectivityManager: NSObject, WCSessionDelegate {
    static let shared = WatchConnectivityManager()

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ type: String, payload: Data? = nil, urgent: Bool = false) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        var message: [String: Any] = [WCKey.type: type]
        if let payload { message[WCKey.payload] = payload }
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil) { _ in
                if urgent { session.transferUserInfo(message) }
            }
        } else if urgent {
            session.transferUserInfo(message)
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        if !context.isEmpty { apply(context: context) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        apply(context: applicationContext)
    }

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

    private func apply(context: [String: Any]) {
        let plan = WatchWakePlan.fromJSON(context[WCKey.plan] as? Data)
        Task { @MainActor in
            let engine = SmartWake.shared
            if engine.plan != plan {
                engine.plan = plan
                if plan == nil { engine.disarm() } else { engine.armIfNeeded() }
            }
        }
    }

    private func handle(_ message: [String: Any]) {
        guard let type = message[WCKey.type] as? String else { return }
        let payload = message[WCKey.payload] as? Data
        Task { @MainActor in
            switch type {
            case WCKey.stopRinging:
                if SmartWake.shared.state == .ringing || SmartWake.shared.state == .listening {
                    SmartWake.shared.stopRinging(fromPhone: true)
                }
            case WCKey.startSquats:
                if let req = SquatRequest.fromJSON(payload) { WatchSquats.shared.begin(req) }
            case WCKey.cancelSquats:
                WatchSquats.shared.cancel()
            default:
                break
            }
        }
    }
}
