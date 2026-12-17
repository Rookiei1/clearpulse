import Foundation
import WatchConnectivity
import WatchKit

@MainActor
final class WatchSessionManager: NSObject, ObservableObject {
    @Published private(set) var payload: WatchSyncPayload?
    @Published private(set) var isReachable: Bool = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var phoneLiveWorkout: LiveWorkoutState?
    @Published private(set) var activeNavigation: WatchNavigationPayload?
    @Published var pendingRemoteWorkoutMode: ExerciseMode?
    @Published var bannerMessage: String?

    // Silent Vibration-Only Watch Alarms
    let alarmScheduler = WatchAlarmScheduler()

    private let cacheKey = "clearpulse_watch_payload_v1"
    private let navCacheKey = "clearpulse_watch_nav_v1"
    private var lastNavStepIndex: Int = -1
    private var lastPreAlertStepIndex: Int = -1

    override init() {
        super.init()
        loadCachedPayload()
        loadCachedNavigation()
        alarmScheduler.onSyncAck = { [weak self] ack in
            self?.send(.alarmSyncAck(ack))
        }
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
    }

    func requestPhoneRefresh() {
        WKInterfaceDevice.current().play(.click)
        send(.requestRefresh)
        showTransientBanner("已请求手机刷新")
    }

    func sendCheckIn(_ feeling: FeelingState) {
        WKInterfaceDevice.current().play(.success)
        let entry = WatchCheckIn(feeling: feeling, timestamp: Date(), source: .appleWatch)
        send(.submitCheckIn(entry))
        showTransientBanner("已同步体感：\(feeling.shortLabel)")
    }

    func logWaterPlusOne() {
        WKInterfaceDevice.current().play(.click)
        send(.logWaterDelta(1))
        if let cur = payload {
            let updated = WatchSyncPayload(
                generatedAt: Date(),
                readinessScore: cur.readinessScore,
                readinessLevel: cur.readinessLevel,
                headline: cur.headline,
                steps: cur.steps,
                stepsGoal: cur.stepsGoal,
                activeKcal: cur.activeKcal,
                activeKcalGoal: cur.activeKcalGoal,
                exerciseMinutes: cur.exerciseMinutes,
                exerciseMinutesGoal: cur.exerciseMinutesGoal,
                sleepMinutes: cur.sleepMinutes,
                sleepTargetMinutes: cur.sleepTargetMinutes,
                deepMinutes: cur.deepMinutes,
                remMinutes: cur.remMinutes,
                sleepEfficiency: cur.sleepEfficiency,
                restingHeartRate: cur.restingHeartRate,
                hrvSDNN: cur.hrvSDNN,
                latestHeartRate: cur.latestHeartRate,
                waterCups: min(20, cur.waterCups + 1),
                waterGoal: cur.waterGoal,
                todayPushUps: cur.todayPushUps,
                todaySquats: cur.todaySquats,
                latestWorkoutTitle: cur.latestWorkoutTitle,
                latestWorkoutSubtitle: cur.latestWorkoutSubtitle,
                latestFeeling: cur.latestFeeling
            )
            payload = updated
            saveCachedPayload(updated)
        }
        showTransientBanner("饮水 +1 已同步")
    }

    func sendLiveWorkout(_ state: LiveWorkoutState) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              session.isReachable,
              let dict = WatchBridgeMessage.liveWorkoutUpdate(state).encodedDictionary() else { return }
        session.sendMessage(dict, replyHandler: nil, errorHandler: nil)
    }

    func sendLiveWorkoutEnded(_ id: UUID) {
        send(.liveWorkoutEnded(id))
    }

    func endNavigationFromWatch() {
        WKInterfaceDevice.current().play(.click)
        activeNavigation = nil
        lastNavStepIndex = -1
        lastPreAlertStepIndex = -1
        saveCachedNavigation(nil)
        send(.navigationEnded)
        showTransientBanner("已结束导航")
    }

    func sendCompletedWorkout(_ sessionRecord: GuidedWorkoutSession) {
        WKInterfaceDevice.current().play(.success)
        send(.completedGuidedWorkout(sessionRecord))
        if let cur = payload {
            let addPush = sessionRecord.mode == .pushUps ? sessionRecord.totalReps : 0
            let addSquat = sessionRecord.mode == .squats ? sessionRecord.totalReps : 0
            let updated = WatchSyncPayload(
                generatedAt: Date(),
                readinessScore: cur.readinessScore,
                readinessLevel: cur.readinessLevel,
                headline: cur.headline,
                steps: cur.steps,
                stepsGoal: cur.stepsGoal,
                activeKcal: cur.activeKcal + Int(sessionRecord.estimatedKcal.rounded()),
                activeKcalGoal: cur.activeKcalGoal,
                exerciseMinutes: cur.exerciseMinutes + max(1, Int((sessionRecord.durationSeconds / 60.0).rounded())),
                exerciseMinutesGoal: cur.exerciseMinutesGoal,
                sleepMinutes: cur.sleepMinutes,
                sleepTargetMinutes: cur.sleepTargetMinutes,
                deepMinutes: cur.deepMinutes,
                remMinutes: cur.remMinutes,
                sleepEfficiency: cur.sleepEfficiency,
                restingHeartRate: cur.restingHeartRate,
                hrvSDNN: cur.hrvSDNN,
                latestHeartRate: cur.latestHeartRate,
                waterCups: cur.waterCups,
                waterGoal: cur.waterGoal,
                todayPushUps: cur.todayPushUps + addPush,
                todaySquats: cur.todaySquats + addSquat,
                latestWorkoutTitle: sessionRecord.mode.displayName,
                latestWorkoutSubtitle: sessionRecord.mode.trackingStyle == .reps
                    ? "\(sessionRecord.totalSets)组 · \(sessionRecord.totalReps)次"
                    : "\(sessionRecord.totalSets)组",
                latestFeeling: cur.latestFeeling
            )
            payload = updated
            saveCachedPayload(updated)
        }
        showTransientBanner("\(sessionRecord.mode.displayName)已同步至手机")
    }

    private func send(_ message: WatchBridgeMessage) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, let dict = message.encodedDictionary() else { return }
        if session.isReachable {
            session.sendMessage(dict, replyHandler: nil) { _ in
                session.transferUserInfo(dict)
            }
        } else {
            session.transferUserInfo(dict)
        }
    }

    private func applyPayload(_ newPayload: WatchSyncPayload) {
        payload = newPayload
        lastSyncedAt = newPayload.generatedAt
        saveCachedPayload(newPayload)
        if let nudge = newPayload.nudgeMessage, !nudge.isEmpty {
            WKInterfaceDevice.current().play(.notification)
            showTransientBanner(nudge)
        }
    }

    private func handleMessage(_ message: WatchBridgeMessage) {
        switch message {
        case .syncSummary(let newPayload):
            applyPayload(newPayload)
        case .phoneNudge(let text):
            WKInterfaceDevice.current().play(.notification)
            showTransientBanner(text)
        case .liveWorkoutUpdate(let live):
            phoneLiveWorkout = live
        case .liveWorkoutEnded(let id):
            if phoneLiveWorkout?.sessionId == id {
                phoneLiveWorkout = nil
            }
        case .startWorkoutRemote(let mode):
            WKInterfaceDevice.current().play(.start)
            pendingRemoteWorkoutMode = mode
        case .navigationUpdate(let nav):
            applyNavigation(nav)
        case .navigationEnded:
            activeNavigation = nil
            lastNavStepIndex = -1
            lastPreAlertStepIndex = -1
            saveCachedNavigation(nil)
            WKInterfaceDevice.current().play(.stop)
        case .alarmSync(let incomingAlarms):
            alarmScheduler.applySyncedAlarms(incomingAlarms)
            WKInterfaceDevice.current().play(.click)
            let activeCount = incomingAlarms.filter(\.isEnabled).count
            showTransientBanner("已同步 \(activeCount) 个纯震动闹钟")
        case .testWatchVibration:
            alarmScheduler.playTestVibrationBurst()
            showTransientBanner("静音试震中（不响铃）")
        case .ping, .requestRefresh, .submitCheckIn, .logWaterDelta, .completedGuidedWorkout, .alarmSyncAck:
            break
        }
    }

    private func showTransientBanner(_ text: String) {
        bannerMessage = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if self?.bannerMessage == text {
                self?.bannerMessage = nil
            }
        }
    }

    private func loadCachedPayload() {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(WatchSyncPayload.self, from: data) {
            payload = decoded
            lastSyncedAt = decoded.generatedAt
        }
    }

    private func saveCachedPayload(_ value: WatchSyncPayload) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }

    private func applyNavigation(_ nav: WatchNavigationPayload) {
        let prevDist = activeNavigation?.distanceToNextTurnMeters ?? 999
        let stepChanged = nav.stepIndex != lastNavStepIndex
        let enteredTurnZone = nav.distanceToNextTurnMeters <= 35 && prevDist > 35
        let enteredPreAlert = nav.distanceToNextTurnMeters <= 85 && nav.distanceToNextTurnMeters > 35 && lastPreAlertStepIndex != nav.stepIndex

        activeNavigation = nav
        lastNavStepIndex = nav.stepIndex
        saveCachedNavigation(nav)

        if nav.direction == .arrive && nav.distanceToNextTurnMeters <= 35 {
            WKInterfaceDevice.current().play(.success)
        } else if stepChanged || enteredTurnZone {
            WKInterfaceDevice.current().play(.directionUp)
        } else if enteredPreAlert {
            lastPreAlertStepIndex = nav.stepIndex
            WKInterfaceDevice.current().play(.click)
        }
    }

    private func loadCachedNavigation() {
        guard let data = UserDefaults.standard.data(forKey: navCacheKey) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(WatchNavigationPayload.self, from: data),
           decoded.isActive,
           Date().timeIntervalSince(decoded.updatedAt) < 3600 {
            activeNavigation = decoded
            lastNavStepIndex = decoded.stepIndex
        }
    }

    private func saveCachedNavigation(_ value: WatchNavigationPayload?) {
        guard let value else {
            UserDefaults.standard.removeObject(forKey: navCacheKey)
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value) {
            UserDefaults.standard.set(data, forKey: navCacheKey)
        }
    }

    private func applyContextDictionary(_ ctx: [String: Any]) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = ctx[WatchBridgeMessage.contextKey] as? Data,
           let decoded = try? decoder.decode(WatchSyncPayload.self, from: data) {
            applyPayload(decoded)
        }
        if let alarmData = ctx[WatchBridgeMessage.alarmsContextKey] as? Data,
           let incomingAlarms = try? decoder.decode([SilentWatchAlarm].self, from: alarmData) {
            alarmScheduler.applySyncedAlarms(incomingAlarms)
        }
        if let navData = ctx[WatchBridgeMessage.navContextKey] as? Data,
           let decodedNav = try? decoder.decode(WatchNavigationPayload.self, from: navData),
           decodedNav.isActive {
            applyNavigation(decodedNav)
        } else if ctx.keys.contains(WatchBridgeMessage.contextKey) && ctx[WatchBridgeMessage.navContextKey] == nil {
            // Navigation explicitly cleared on phone
            if activeNavigation != nil {
                activeNavigation = nil
                saveCachedNavigation(nil)
            }
        }
    }
}

extension WatchSessionManager: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let summaryData = session.receivedApplicationContext[WatchBridgeMessage.contextKey] as? Data
        let alarmsData = session.receivedApplicationContext[WatchBridgeMessage.alarmsContextKey] as? Data
        let navData = session.receivedApplicationContext[WatchBridgeMessage.navContextKey] as? Data
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.isReachable = reachable
            var restored: [String: Any] = [:]
            if let summaryData { restored[WatchBridgeMessage.contextKey] = summaryData }
            if let alarmsData { restored[WatchBridgeMessage.alarmsContextKey] = alarmsData }
            if let navData { restored[WatchBridgeMessage.navContextKey] = navData }
            self?.applyContextDictionary(restored)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.isReachable = reachable
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let summaryData = applicationContext[WatchBridgeMessage.contextKey] as? Data
        let alarmsData = applicationContext[WatchBridgeMessage.alarmsContextKey] as? Data
        let navData = applicationContext[WatchBridgeMessage.navContextKey] as? Data
        Task { @MainActor [weak self] in
            var incoming: [String: Any] = [:]
            if let summaryData { incoming[WatchBridgeMessage.contextKey] = summaryData }
            if let alarmsData { incoming[WatchBridgeMessage.alarmsContextKey] = alarmsData }
            if let navData { incoming[WatchBridgeMessage.navContextKey] = navData }
            self?.applyContextDictionary(incoming)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let decoded = WatchBridgeMessage.decode(from: message) else { return }
        Task { @MainActor [weak self] in
            self?.handleMessage(decoded)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let decoded = WatchBridgeMessage.decode(from: userInfo) else { return }
        Task { @MainActor [weak self] in
            self?.handleMessage(decoded)
        }
    }
}
