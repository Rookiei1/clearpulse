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

    // Interactive Watch Pet state & summon trigger
    @Published var petState: WatchPetState = WatchPetState()
    @Published var activePetAnimation: WatchPetAction = .idle
    @Published var petAnimationProgress: Double = 0
    @Published var petSummonNonce: Int = 0

    // Silent Vibration-Only Watch Alarms
    let alarmScheduler = WatchAlarmScheduler()

    private let cacheKey = "clearpulse_watch_payload_v1"
    private let petCacheKey = "clearpulse_watch_pet_v1"
    private var lastNavStepIndex: Int = -1
    private var petAnimResetTask: Task<Void, Never>?

    override init() {
        super.init()
        loadCachedPayload()
        loadCachedPet()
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
        send(.navigationEnded)
        showTransientBanner("已同步手机结束导航")
    }

    // MARK: - Interactive Watch Pet Actions

    func performWatchPetAction(_ action: WatchPetAction) {
        let updated = petState.applying(action, at: Date())
        petState = updated
        saveCachedPet(updated)
        playPetAnimation(action)
        switch action {
        case .eat: WKInterfaceDevice.current().play(.success)
        case .play, .summon: WKInterfaceDevice.current().play(.notification)
        case .pet, .sleep, .wake, .idle: WKInterfaceDevice.current().play(.click)
        }
        send(.petStateSync(updated))
        showTransientBanner(action.statusCaption)
    }

    func sendHeartbeatToPhone() {
        send(.watchHeartbeat(Date()))
    }

    private func applyPetCommand(_ cmd: WatchPetCommand) {
        petState = cmd.state
        saveCachedPet(cmd.state)
        playPetAnimation(cmd.action)
        if cmd.summonToWatch {
            petSummonNonce += 1
            WKInterfaceDevice.current().play(.notification)
            showTransientBanner("\(cmd.state.name)：\(cmd.action.statusCaption)")
        } else if cmd.action != .idle {
            WKInterfaceDevice.current().play(cmd.action == .eat ? .success : .click)
            showTransientBanner(cmd.action.statusCaption)
        }
    }

    private func playPetAnimation(_ action: WatchPetAction) {
        petAnimResetTask?.cancel()
        activePetAnimation = action
        petAnimationProgress = 0
        if action == .sleep {
            return
        }
        petAnimResetTask = Task { [weak self] in
            for step in 1...18 {
                try? await Task.sleep(nanoseconds: 180_000_000)
                if Task.isCancelled { return }
                self?.petAnimationProgress = Double(step) / 18.0
            }
            if !Task.isCancelled {
                self?.activePetAnimation = (self?.petState.isSleeping == true) ? .sleep : .idle
                self?.petAnimationProgress = 0
            }
        }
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
            let stepped = (nav.stepIndex != lastNavStepIndex) || (nav.distanceToNextTurnMeters <= 40 && activeNavigation?.distanceToNextTurnMeters ?? 999 > 40)
            activeNavigation = nav
            lastNavStepIndex = nav.stepIndex
            if stepped {
                WKInterfaceDevice.current().play(.directionUp)
            }
        case .navigationEnded:
            activeNavigation = nil
            lastNavStepIndex = -1
            WKInterfaceDevice.current().play(.stop)
        case .petCommand(let cmd):
            applyPetCommand(cmd)
        case .alarmSync(let incomingAlarms):
            alarmScheduler.applySyncedAlarms(incomingAlarms)
            WKInterfaceDevice.current().play(.click)
            let activeCount = incomingAlarms.filter(\.isEnabled).count
            showTransientBanner("已同步 \(activeCount) 个纯震动闹钟")
        case .testWatchVibration:
            alarmScheduler.playTestVibrationBurst()
            showTransientBanner("静音试震中（不响铃）")
        case .ping, .requestRefresh, .submitCheckIn, .logWaterDelta, .completedGuidedWorkout, .petStateSync, .alarmSyncAck, .watchHeartbeat:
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

    private func loadCachedPet() {
        guard let data = UserDefaults.standard.data(forKey: petCacheKey) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(WatchPetState.self, from: data) {
            petState = decoded.decayed(to: Date())
            activePetAnimation = petState.isSleeping ? .sleep : .idle
        }
    }

    private func saveCachedPet(_ value: WatchPetState) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value) {
            UserDefaults.standard.set(data, forKey: petCacheKey)
        }
    }

    private func applyContextDictionary(_ ctx: [String: Any]) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = ctx[WatchBridgeMessage.contextKey] as? Data,
           let decoded = try? decoder.decode(WatchSyncPayload.self, from: data) {
            applyPayload(decoded)
        }
        if let petData = ctx[WatchBridgeMessage.petContextKey] as? Data,
           let cmd = try? decoder.decode(WatchPetCommand.self, from: petData) {
            applyPetCommand(cmd)
        }
        if let alarmData = ctx[WatchBridgeMessage.alarmsContextKey] as? Data,
           let incomingAlarms = try? decoder.decode([SilentWatchAlarm].self, from: alarmData) {
            alarmScheduler.applySyncedAlarms(incomingAlarms)
        }
    }
}

extension WatchSessionManager: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let summaryData = session.receivedApplicationContext[WatchBridgeMessage.contextKey] as? Data
        let petData = session.receivedApplicationContext[WatchBridgeMessage.petContextKey] as? Data
        let alarmsData = session.receivedApplicationContext[WatchBridgeMessage.alarmsContextKey] as? Data
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.isReachable = reachable
            var restored: [String: Any] = [:]
            if let summaryData { restored[WatchBridgeMessage.contextKey] = summaryData }
            if let petData { restored[WatchBridgeMessage.petContextKey] = petData }
            if let alarmsData { restored[WatchBridgeMessage.alarmsContextKey] = alarmsData }
            self?.applyContextDictionary(restored)
            if reachable {
                self?.sendHeartbeatToPhone()
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.isReachable = reachable
            if reachable {
                self?.sendHeartbeatToPhone()
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let summaryData = applicationContext[WatchBridgeMessage.contextKey] as? Data
        let petData = applicationContext[WatchBridgeMessage.petContextKey] as? Data
        let alarmsData = applicationContext[WatchBridgeMessage.alarmsContextKey] as? Data
        Task { @MainActor [weak self] in
            var incoming: [String: Any] = [:]
            if let summaryData { incoming[WatchBridgeMessage.contextKey] = summaryData }
            if let petData { incoming[WatchBridgeMessage.petContextKey] = petData }
            if let alarmsData { incoming[WatchBridgeMessage.alarmsContextKey] = alarmsData }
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
