import Foundation
import WatchConnectivity

@MainActor
final class PhoneWatchBridge: NSObject, ObservableObject {
    @Published private(set) var isSupported: Bool = WCSession.isSupported()
    @Published private(set) var isPaired: Bool = false
    @Published private(set) var isWatchAppInstalled: Bool = false
    @Published private(set) var isReachable: Bool = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var lastStatusNote: String = "等待连接 Apple Watch"

    var onIncomingMessage: ((WatchBridgeMessage) -> Void)?

    private var cachedContextDict: [String: Any] = [:]

    override init() {
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
    }

    var connectionLabel: String {
        if !isSupported { return "不支持手表" }
        if !isPaired { return "未配对手表" }
        if !isWatchAppInstalled { return "手表端待安装" }
        return isReachable ? "手表已实时连通" : "手表后台同步就绪"
    }

    func pushSummary(_ payload: WatchSyncPayload) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload) else { return }

        // Persist merged state via applicationContext so Watch always gets summary + alarms even when offline.
        cachedContextDict[WatchBridgeMessage.contextKey] = data
        try? session.updateApplicationContext(cachedContextDict)

        // Also send directly when reachable for instant UI update.
        if session.isReachable, let dict = WatchBridgeMessage.syncSummary(payload).encodedDictionary() {
            session.sendMessage(dict, replyHandler: nil, errorHandler: nil)
        }
        lastSyncedAt = Date()
        lastStatusNote = session.isReachable ? "已实时推送至 Apple Watch" : "已写入手表待同步队列"
    }

    func pushAlarms(_ alarms: [SilentWatchAlarm]) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(alarms) {
            cachedContextDict[WatchBridgeMessage.alarmsContextKey] = data
            try? session.updateApplicationContext(cachedContextDict)
        }
        send(.alarmSync(alarms))
    }

    func pushNavigation(_ payload: WatchNavigationPayload?) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        if let payload {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            if let data = try? encoder.encode(payload) {
                cachedContextDict[WatchBridgeMessage.navContextKey] = data
                try? session.updateApplicationContext(cachedContextDict)
            }
            if session.isReachable, let dict = WatchBridgeMessage.navigationUpdate(payload).encodedDictionary() {
                session.sendMessage(dict, replyHandler: nil, errorHandler: nil)
            }
        } else {
            cachedContextDict.removeValue(forKey: WatchBridgeMessage.navContextKey)
            try? session.updateApplicationContext(cachedContextDict)
            send(.navigationEnded)
        }
        lastSyncedAt = Date()
    }

    func send(_ message: WatchBridgeMessage) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, let dict = message.encodedDictionary() else { return }

        if session.isReachable {
            session.sendMessage(dict, replyHandler: nil, errorHandler: nil)
        } else {
            session.transferUserInfo(dict)
        }
        lastSyncedAt = Date()
    }

    private func applyFlags(paired: Bool, installed: Bool, reachable: Bool) {
        isPaired = paired
        isWatchAppInstalled = installed
        isReachable = reachable
        if !paired {
            lastStatusNote = "尚未检测到已配对的 Apple Watch"
        } else if !installed {
            lastStatusNote = "请在 Watch App 中安装「清律」手表端"
        } else if reachable {
            lastStatusNote = "Apple Watch 在线，双端实时互通中"
        } else {
            lastStatusNote = "Apple Watch 已配对，将在唤醒时自动同步"
        }
    }
}

extension PhoneWatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.applyFlags(paired: paired, installed: installed, reachable: reachable)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.applyFlags(paired: paired, installed: installed, reachable: reachable)
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.applyFlags(paired: paired, installed: installed, reachable: reachable)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let decoded = WatchBridgeMessage.decode(from: message) else { return }
        Task { @MainActor [weak self] in
            self?.lastSyncedAt = Date()
            self?.onIncomingMessage?(decoded)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let decoded = WatchBridgeMessage.decode(from: userInfo) else { return }
        Task { @MainActor [weak self] in
            self?.lastSyncedAt = Date()
            self?.onIncomingMessage?(decoded)
        }
    }
}
