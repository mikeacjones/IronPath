import Foundation
import WatchConnectivity

/// The watch end of WatchConnectivity: receives today's session from the phone and queues
/// finished workouts back to it.
@MainActor
final class PhoneConnector: NSObject {
    private let onContext: (WatchContext) -> Void

    init(onContext: @escaping (WatchContext) -> Void) {
        self.onContext = onContext
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Sent straight to the phone when it's reachable (which wakes the iPhone app), otherwise
    /// queued by the system for delivery whenever the phone app next runs. The phone ignores a
    /// result it has already saved, so falling back after a failed send can't double-log.
    func send(_ result: WatchSession) {
        guard let data = try? result.encoded() else { return }
        let payload = [WatchMessageKey.result: data]
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            session.transferUserInfo(payload)
            return
        }
        session.sendMessage(payload, replyHandler: { _ in }) { _ in
            WCSession.default.transferUserInfo(payload)
        }
    }

    private func deliver(_ data: Data?) {
        guard let data, let context = try? WatchContext.decode(data) else { return }
        onContext(context)
    }
}

extension PhoneConnector: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let data = session.receivedApplicationContext[WatchMessageKey.context] as? Data
        Task { @MainActor in self.deliver(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let data = applicationContext[WatchMessageKey.context] as? Data
        Task { @MainActor in self.deliver(data) }
    }
}
