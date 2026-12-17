import CoreLocation
import Foundation
import HealthKit
import SwiftUI

enum RootTab: String, CaseIterable {
    case today
    case records
    case navigation
    case watch
    case analytics
}

enum RecordsSegment: String, CaseIterable {
    case workouts = "运动"
    case sleep = "睡眠"
}

enum WatchHubSegment: String, CaseIterable {
    case locator = "防丢定位"
    case pet = "手表宠物"
    case alarm = "震动闹钟"
}

@MainActor
final class AppStore: ObservableObject {
    @Published var selectedTab: RootTab = .today
    @Published var recordsSegment: RecordsSegment = .workouts
    @Published var watchHubSegment: WatchHubSegment = .locator
    @Published var analyticsRangeDays: Int = 7

    @Published var goals: UserGoals
    @Published var demoModeEnabled: Bool
    @Published var isHealthAuthorized: Bool = false
    @Published var isLoading: Bool = false
    @Published var healthErrorMessage: String?

    @Published var activities: [DailyActivitySummary] = []
    @Published var sleeps: [SleepNightSummary] = []
    @Published var recoveries: [RecoveryMetrics] = []
    @Published var workouts: [WorkoutRecord] = []
    @Published var guidedSessions: [GuidedWorkoutSession] = []
    @Published var checkIns: [WatchCheckIn] = []
    @Published var waterCupsToday: Int = 0

    // Live workout mirrored from Watch or started on iPhone
    @Published var liveWorkout: LiveWorkoutState?

    // Interactive Watch Pet state & live phone preview animation
    @Published var petState: WatchPetState
    @Published var activePetAnimation: WatchPetAction = .idle
    @Published var petAnimationProgress: Double = 0
    @Published var petStatusFeedback: String?

    // Sheet routing (also supports deterministic screenshot launch arguments)
    @Published var showingSettings: Bool = false
    @Published var showingWatchSheet: Bool = false
    @Published var showingGuidedRecorder: Bool = false
    @Published var initialGuidedMode: ExerciseMode = .pushUps
    @Published var autoStartGuidedRecorder: Bool = false
    @Published var selectedWorkoutForSheet: WorkoutRecord?
    @Published var selectedGuidedSessionForSheet: GuidedWorkoutSession?

    let watchBridge: PhoneWatchBridge
    let navigationManager: NavigationManager
    let watchGuardManager: WatchGuardManager
    let silentAlarmManager: SilentAlarmManager
    private let healthKit = HealthKitManager()
    private let localStore: LocalDataStore
    private var localState: PersistedLocalState
    private var petAnimTask: Task<Void, Never>?

    init(
        inMemory: Bool = false,
        launchArguments: [String] = ProcessInfo.processInfo.arguments
    ) {
        let useInMemory = inMemory || launchArguments.contains("-ClearPulseInMemory")
        let store = LocalDataStore(inMemory: useInMemory)
        let loaded = store.load()
        self.localStore = store
        self.localState = loaded
        self.goals = loaded.goals
        self.demoModeEnabled = loaded.demoModeEnabled || launchArguments.contains("-ClearPulseDemo")
        self.guidedSessions = loaded.guidedSessions.sorted { $0.startDate > $1.startDate }
        self.checkIns = loaded.checkIns.sorted { $0.timestamp > $1.timestamp }
        self.waterCupsToday = loaded.waterByDayKey[DateKeyFormatter.dayKey(for: Date())] ?? 0
        self.petState = loaded.petState.decayed(to: Date())
        self.watchBridge = PhoneWatchBridge()
        self.navigationManager = NavigationManager()
        self.watchGuardManager = WatchGuardManager()
        self.silentAlarmManager = SilentAlarmManager()

        watchBridge.onIncomingMessage = { [weak self] message in
            self?.handleWatchMessage(message)
        }
        watchBridge.onReachabilityChanged = { [weak self] paired, installed, reachable in
            self?.watchGuardManager.handleWatchReachabilityChanged(
                isPaired: paired,
                isInstalled: installed,
                isReachable: reachable
            )
        }
        navigationManager.onSyncToWatch = { [weak self] payload in
            self?.watchBridge.send(.navigationUpdate(payload))
        }
        navigationManager.onNavigationEnded = { [weak self] in
            self?.watchBridge.send(.navigationEnded)
        }
        watchGuardManager.onPinsChanged = { [weak self] pins, enabled in
            guard let self else { return }
            self.localState.disconnectPins = pins
            self.localState.watchGuardEnabled = enabled
            self.persistLocalState()
        }
        silentAlarmManager.onAlarmsChanged = { [weak self] alarms in
            guard let self else { return }
            self.localState.silentAlarms = alarms
            self.persistLocalState()
        }
        silentAlarmManager.onPushAlarmsToWatch = { [weak self] alarms in
            self?.watchBridge.pushAlarms(alarms)
        }
        silentAlarmManager.onTestWatchVibration = { [weak self] in
            self?.watchBridge.send(.testWatchVibration)
        }

        watchGuardManager.restore(pins: loaded.disconnectPins, enabled: loaded.watchGuardEnabled)
        silentAlarmManager.restore(alarms: loaded.silentAlarms)

        applyLaunchArguments(launchArguments)

        if demoModeEnabled {
            loadDemoDataset()
            watchGuardManager.loadDemoPinIfEmpty()
            silentAlarmManager.loadDemoAlarmsIfEmpty()
        } else {
            Task {
                await checkInitialHealthStatusAndRefresh()
            }
        }
    }

    // MARK: - Computed Summaries

    var todayActivity: DailyActivitySummary {
        activities.last ?? DailyActivitySummary(date: Date())
    }

    var lastNightSleep: SleepNightSummary? {
        sleeps.reversed().first(where: { $0.totalAsleepMinutes >= 30 }) ?? sleeps.last
    }

    var todayRecovery: RecoveryMetrics? {
        recoveries.reversed().first(where: { $0.restingHeartRate != nil || $0.hrvSDNN != nil || $0.latestHeartRate != nil }) ?? recoveries.last
    }

    var latestCheckIn: WatchCheckIn? {
        checkIns.first
    }

    var todayPushUpsCount: Int {
        guidedSessions
            .filter { $0.mode == .pushUps && Calendar.current.isDateInToday($0.startDate) }
            .reduce(0) { $0 + $1.totalReps }
    }

    var todaySquatsCount: Int {
        guidedSessions
            .filter { $0.mode == .squats && Calendar.current.isDateInToday($0.startDate) }
            .reduce(0) { $0 + $1.totalReps }
    }

    var report: ReadinessReport {
        HealthAnalyticsEngine.analyze(
            todayActivity: todayActivity,
            recentActivities: activities,
            lastSleep: lastNightSleep,
            recentSleeps: sleeps,
            todayRecovery: todayRecovery,
            recentRecoveries: recoveries,
            workouts: workouts,
            guidedSessions: guidedSessions,
            goals: goals,
            latestCheckIn: latestCheckIn,
            rangeDays: analyticsRangeDays
        )
    }

    var preferredColorScheme: ColorScheme? {
        switch goals.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var hasAnyHealthData: Bool {
        activities.contains(where: { $0.steps > 0 || $0.activeEnergyKcal > 0 })
            || sleeps.contains(where: { $0.totalAsleepMinutes > 0 })
            || !workouts.isEmpty
            || !guidedSessions.isEmpty
    }

    // MARK: - HealthKit & Refresh

    func checkInitialHealthStatusAndRefresh() async {
        guard !demoModeEnabled else {
            loadDemoDataset()
            return
        }
        guard healthKit.isAvailable else { return }
        let status = await healthKit.authorizationRequestStatus()
        if status == .unnecessary {
            isHealthAuthorized = true
            await refreshHealthData()
            setupBackgroundObservers()
        }
    }

    func requestHealthAccessAndRefresh() async {
        guard healthKit.isAvailable else {
            healthErrorMessage = "当前设备不支持 Apple Health。"
            return
        }
        isLoading = true
        healthErrorMessage = nil
        do {
            try await healthKit.requestAuthorization()
            isHealthAuthorized = true
            demoModeEnabled = false
            persistLocalState()
            await refreshHealthData()
            setupBackgroundObservers()
        } catch {
            healthErrorMessage = "未能完成健康权限授权：\(error.localizedDescription)"
        }
        isLoading = false
    }

    func refreshHealthData() async {
        if demoModeEnabled {
            loadDemoDataset()
            syncSummaryToWatch()
            return
        }
        guard healthKit.isAvailable else { return }
        isLoading = true
        let snapshot = await healthKit.fetchSnapshot(days: 30)
        activities = snapshot.activities
        sleeps = snapshot.sleeps
        recoveries = snapshot.recoveries
        workouts = snapshot.workouts
        isLoading = false
        syncSummaryToWatch()
    }

    private func setupBackgroundObservers() {
        healthKit.enableBackgroundObservers { [weak self] in
            Task { @MainActor [weak self] in
                await self?.refreshHealthData()
            }
        }
    }

    func setDemoMode(_ enabled: Bool) {
        demoModeEnabled = enabled
        persistLocalState()
        if enabled {
            loadDemoDataset()
            watchGuardManager.loadDemoPinIfEmpty()
            silentAlarmManager.loadDemoAlarmsIfEmpty()
            syncSummaryToWatch()
        } else {
            activities = []
            sleeps = []
            recoveries = []
            workouts = []
            guidedSessions = localState.guidedSessions.sorted { $0.startDate > $1.startDate }
            checkIns = localState.checkIns.sorted { $0.timestamp > $1.timestamp }
            waterCupsToday = localState.waterByDayKey[DateKeyFormatter.dayKey(for: Date())] ?? 0
            Task { await checkInitialHealthStatusAndRefresh() }
        }
    }

    private func loadDemoDataset() {
        let data = SampleDataProvider.makeDataset()
        activities = data.activities
        sleeps = data.sleeps
        recoveries = data.recoveries
        workouts = data.workouts
        // Merge any newly recorded guided sessions on top of demo sessions
        let merged = Dictionary(grouping: data.guidedSessions + localState.guidedSessions, by: \.id)
            .compactMap(\.value.first)
            .sorted { $0.startDate > $1.startDate }
        guidedSessions = merged
        checkIns = (localState.checkIns + data.checkIns).sorted { $0.timestamp > $1.timestamp }
        waterCupsToday = max(data.waterCupsToday, localState.waterByDayKey[DateKeyFormatter.dayKey(for: Date())] ?? 0)
    }

    // MARK: - User Actions & Guided Workouts (Push-ups / Squats / More)

    func updateGoals(_ updated: UserGoals) {
        goals = updated
        persistLocalState()
        syncSummaryToWatch()
    }

    func recordCheckIn(_ feeling: FeelingState, source: WorkoutSourceDevice = .iPhone) {
        let entry = WatchCheckIn(feeling: feeling, timestamp: Date(), source: source)
        checkIns.insert(entry, at: 0)
        localState.checkIns.insert(entry, at: 0)
        if localState.checkIns.count > 60 {
            localState.checkIns = Array(localState.checkIns.prefix(60))
        }
        persistLocalState()
        syncSummaryToWatch()
    }

    func adjustWaterCups(by delta: Int) {
        let next = max(0, min(20, waterCupsToday + delta))
        waterCupsToday = next
        let key = DateKeyFormatter.dayKey(for: Date())
        localState.waterByDayKey[key] = next
        persistLocalState()
        syncSummaryToWatch()
    }

    func saveGuidedSession(_ session: GuidedWorkoutSession) {
        if !guidedSessions.contains(where: { $0.id == session.id }) {
            guidedSessions.insert(session, at: 0)
            guidedSessions.sort { $0.startDate > $1.startDate }
        }
        if !localState.guidedSessions.contains(where: { $0.id == session.id }) {
            localState.guidedSessions.insert(session, at: 0)
            localState.guidedSessions.sort { $0.startDate > $1.startDate }
        }
        liveWorkout = nil
        persistLocalState()
        watchBridge.send(.liveWorkoutEnded(session.id))
        syncSummaryToWatch()
    }

    func deleteGuidedSession(id: UUID) {
        guidedSessions.removeAll { $0.id == id }
        localState.guidedSessions.removeAll { $0.id == id }
        persistLocalState()
        syncSummaryToWatch()
    }

    func broadcastLiveWorkout(_ state: LiveWorkoutState?) {
        liveWorkout = state
        if let state {
            watchBridge.send(.liveWorkoutUpdate(state))
        }
    }

    func openGuidedWorkout(mode: ExerciseMode = .pushUps, autoStart: Bool = false) {
        initialGuidedMode = mode
        autoStartGuidedRecorder = autoStart
        showingGuidedRecorder = true
    }

    func notifyWatchStartWorkout(_ mode: ExerciseMode) {
        watchBridge.send(.startWorkoutRemote(mode))
    }

    // MARK: - Watch Pet Actions & Summon

    func selectPetSpecies(_ species: WatchPetSpecies) {
        var updated = petState.decayed(to: Date())
        updated.species = species
        updated.name = species.defaultName
        updated.lastUpdatedAt = Date()
        petState = updated
        localState.petState = updated
        persistLocalState()
        playPhonePetAnimation(.summon)
        watchBridge.pushPetCommand(WatchPetCommand(state: updated, action: .summon, summonToWatch: true))
        petStatusFeedback = "已切换为\(species.displayName)「\(updated.name)」并同步至手表"
    }

    func summonPetToWatch() {
        let updated = petState.applying(.summon, at: Date())
        petState = updated
        localState.petState = updated
        persistLocalState()
        playPhonePetAnimation(.summon)
        watchBridge.pushPetCommand(WatchPetCommand(state: updated, action: .summon, summonToWatch: true))
        petStatusFeedback = watchBridge.isReachable
            ? "已在 Apple Watch 调出「\(updated.name)」！"
            : "已发送召唤指令，抬腕打开手表「清律」立刻现身！"
    }

    func interactWithPet(_ action: WatchPetAction) {
        let updated = petState.applying(action, at: Date())
        petState = updated
        localState.petState = updated
        persistLocalState()
        playPhonePetAnimation(action)
        let food = action == .eat ? updated.species.favoriteFoodLabel : nil
        watchBridge.pushPetCommand(WatchPetCommand(state: updated, action: action, summonToWatch: true, foodLabel: food))
        petStatusFeedback = "\(updated.name)：\(action.statusCaption)"
    }

    private func playPhonePetAnimation(_ action: WatchPetAction) {
        petAnimTask?.cancel()
        activePetAnimation = action
        petAnimationProgress = 0
        if action == .sleep {
            return
        }
        petAnimTask = Task { [weak self] in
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

    // MARK: - Find Watch -> Jump into Navigation Tab

    func navigateToWatchPin(_ pin: WatchDisconnectPin) {
        selectedTab = .navigation
        let place = PlaceSearchItem(
            name: "Apple Watch 断连位置",
            subtitle: "\(pin.addressTitle)（\(pin.precisionBadge)）",
            coordinate: CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
        )
        Task {
            await navigationManager.selectDestinationAndPlan(place)
        }
    }

    // MARK: - Bidirectional Watch Sync

    func syncSummaryToWatch(nudge: String? = nil) {
        let currentReport = report
        let sleep = lastNightSleep
        let recovery = todayRecovery

        let latestTitle: String?
        let latestSub: String?
        if let topGuided = guidedSessions.first,
           (workouts.first == nil || topGuided.startDate >= workouts.first!.startDate) {
            latestTitle = topGuided.mode.displayName
            if topGuided.mode.trackingStyle == .reps {
                latestSub = "\(topGuided.totalSets) 组 · 共 \(topGuided.totalReps) 次"
            } else {
                latestSub = "\(topGuided.totalSets) 组 · \(DateKeyFormatter.formatDurationSeconds(topGuided.durationSeconds))"
            }
        } else if let topHK = workouts.first {
            latestTitle = topHK.kind.displayName
            latestSub = "\(Int(topHK.durationMinutes.rounded())) 分钟 · \(Int(topHK.activeEnergyKcal.rounded())) 千卡"
        } else {
            latestTitle = nil
            latestSub = nil
        }

        let payload = WatchSyncPayload(
            readinessScore: currentReport.score,
            readinessLevel: currentReport.level.rawValue,
            headline: currentReport.headline,
            steps: todayActivity.steps,
            stepsGoal: goals.dailySteps,
            activeKcal: Int(todayActivity.activeEnergyKcal.rounded()),
            activeKcalGoal: goals.dailyActiveKcal,
            exerciseMinutes: Int(todayActivity.exerciseMinutes.rounded()),
            exerciseMinutesGoal: goals.dailyExerciseMinutes,
            sleepMinutes: sleep?.totalAsleepMinutes ?? 0,
            sleepTargetMinutes: goals.sleepTargetHours * 60.0,
            deepMinutes: sleep?.deepMinutes ?? 0,
            remMinutes: sleep?.remMinutes ?? 0,
            sleepEfficiency: sleep?.efficiencyPercent ?? 0,
            restingHeartRate: recovery?.restingHeartRate,
            hrvSDNN: recovery?.hrvSDNN,
            latestHeartRate: recovery?.latestHeartRate,
            waterCups: waterCupsToday,
            waterGoal: goals.waterTargetCups,
            todayPushUps: todayPushUpsCount,
            todaySquats: todaySquatsCount,
            latestWorkoutTitle: latestTitle,
            latestWorkoutSubtitle: latestSub,
            latestFeeling: latestCheckIn?.feeling,
            nudgeMessage: nudge
        )
        watchBridge.pushSummary(payload)
        if let nudge {
            watchBridge.send(.phoneNudge(nudge))
        }
    }

    private func handleWatchMessage(_ message: WatchBridgeMessage) {
        switch message {
        case .requestRefresh:
            Task { await refreshHealthData() }
        case .submitCheckIn(let checkIn):
            recordCheckIn(checkIn.feeling, source: checkIn.source)
        case .logWaterDelta(let delta):
            adjustWaterCups(by: delta)
        case .liveWorkoutUpdate(let live):
            liveWorkout = live
        case .liveWorkoutEnded(let id):
            if liveWorkout?.sessionId == id {
                liveWorkout = nil
            }
        case .completedGuidedWorkout(let session):
            saveGuidedSession(session)
        case .ping:
            syncSummaryToWatch()
        case .startWorkoutRemote(let mode):
            openGuidedWorkout(mode: mode, autoStart: true)
        case .navigationEnded:
            navigationManager.stopNavigation(notifyWatch: false)
        case .petStateSync(let incomingPet):
            petState = incomingPet
            localState.petState = incomingPet
            persistLocalState()
            playPhonePetAnimation(incomingPet.lastAction)
            petStatusFeedback = "手表端互动同步：\(incomingPet.name) \(incomingPet.lastAction.statusCaption)"
        case .alarmSyncAck(let ack):
            silentAlarmManager.handleWatchAck(ack)
        case .watchHeartbeat:
            watchGuardManager.recordWatchHeartbeat()
        case .navigationUpdate, .syncSummary, .phoneNudge, .petCommand, .alarmSync, .testWatchVibration:
            break
        }
    }

    private func persistLocalState() {
        localState.goals = goals
        localState.demoModeEnabled = demoModeEnabled
        localState.petState = petState
        localStore.save(localState)
    }

    private func applyLaunchArguments(_ args: [String]) {
        if let tabIdx = args.firstIndex(of: "-ClearPulseTab"), tabIdx + 1 < args.count {
            if let tab = RootTab(rawValue: args[tabIdx + 1]) {
                selectedTab = tab
            }
        }
        if let segIdx = args.firstIndex(of: "-ClearPulseRecordsSegment"), segIdx + 1 < args.count {
            if args[segIdx + 1] == "sleep" {
                recordsSegment = .sleep
            } else {
                recordsSegment = .workouts
            }
        }
        if let wSegIdx = args.firstIndex(of: "-ClearPulseWatchSegment"), wSegIdx + 1 < args.count {
            switch args[wSegIdx + 1] {
            case "pet": watchHubSegment = .pet
            case "alarm": watchHubSegment = .alarm
            default: watchHubSegment = .locator
            }
        }
        if args.contains("-ClearPulseOpenGuided") {
            showingGuidedRecorder = true
            initialGuidedMode = .pushUps
            autoStartGuidedRecorder = args.contains("-ClearPulseGuidedActive")
        }
        if args.contains("-ClearPulseDemoNav") {
            navigationManager.startDemoNavigation(autoBegin: true)
        }
        if args.contains("-ClearPulseOpenSettings") {
            showingSettings = true
        }
    }
}
