import SwiftUI
import UIKit

/// Live workout session recorder: tap "开始俯卧撑 / 开始深蹲" to start recording real-time timer,
/// automatic proximity/watch-motion rep counting, live Watch heart rate, calories, cadence & sets.
struct GuidedWorkoutRecorderView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var mode: ExerciseMode
    @State private var autoStartOnAppear: Bool
    @State private var hasStarted: Bool = false
    @State private var isPaused: Bool = false

    @State private var sessionId = UUID()
    @State private var sessionStart = Date()
    @State private var setStart = Date()
    @State private var totalElapsedSeconds: Int = 0
    @State private var setElapsedSeconds: Int = 0

    @State private var currentReps: Int = 0
    @State private var weightKg: Double = 0
    @State private var completedSets: [ExerciseSetRecord] = []

    // Proximity sensor auto-count for Push-ups (place phone under chest)
    @State private var proximityAutoCount: Bool = true
    @State private var lastProximityRepDate: Date = .distantPast

    // Watch live heart rate & HR series mirrored during workout
    @State private var latestLiveHR: Double?
    @State private var hrSamples: [HeartRatePoint] = []

    // Rest timer between sets
    @State private var isResting: Bool = false
    @State private var restRemaining: Int = 0

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let proximityPublisher = NotificationCenter.default.publisher(for: UIDevice.proximityStateDidChangeNotification)

    init(initialMode: ExerciseMode, autoStart: Bool = false) {
        _mode = State(initialValue: initialMode)
        _autoStartOnAppear = State(initialValue: autoStart)
    }

    private var completedTotalReps: Int {
        completedSets.reduce(0) { $0 + $1.reps }
    }

    private var totalRepsSoFar: Int {
        completedTotalReps + currentReps
    }

    private var estimatedLiveKcal: Double {
        mode.estimatedKcal(
            totalReps: totalRepsSoFar,
            durationSeconds: Double(max(1, totalElapsedSeconds)),
            averageWeightKg: weightKg > 0 ? weightKg : nil
        )
    }

    private var liveCadencePerMin: Int {
        guard totalElapsedSeconds >= 5, totalRepsSoFar > 0 else { return 0 }
        return Int((Double(totalRepsSoFar) / (Double(totalElapsedSeconds) / 60.0)).rounded())
    }

    private var displayedHeartRate: Double? {
        if let watchLive = store.liveWorkout, watchLive.sourceDevice == .appleWatch, let hr = watchLive.liveHeartRate {
            return hr
        }
        return latestLiveHR ?? store.todayRecovery?.latestHeartRate
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !hasStarted {
                        readyToStartView
                    } else {
                        liveRecordingView
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(ClearTheme.canvas.ignoresSafeArea())
            .navigationTitle(hasStarted ? "\(mode.displayName) · 进行中" : "开始运动")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(hasStarted ? "放弃" : "关闭") {
                        cleanupSensors()
                        store.broadcastLiveWorkout(nil)
                        dismiss()
                    }
                    .foregroundStyle(ClearTheme.inkSecondary)
                }
                if hasStarted {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("结束保存") {
                            finishAndSave()
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(ClearTheme.activity)
                    }
                }
            }
            .onAppear {
                if autoStartOnAppear && !hasStarted {
                    startSession(seedDemoProgress: store.demoModeEnabled)
                }
            }
            .onDisappear {
                cleanupSensors()
            }
            .onReceive(ticker) { _ in
                guard hasStarted, !isPaused else { return }
                totalElapsedSeconds += 1
                if isResting {
                    if restRemaining > 1 {
                        restRemaining -= 1
                    } else {
                        isResting = false
                        restRemaining = 0
                        setStart = Date()
                    }
                } else {
                    setElapsedSeconds += 1
                }
                if let watchLive = store.liveWorkout, watchLive.sourceDevice == .appleWatch {
                    if let hr = watchLive.liveHeartRate {
                        latestLiveHR = hr
                        hrSamples.append(HeartRatePoint(offsetSeconds: Double(totalElapsedSeconds), bpm: hr))
                    }
                }
                syncLiveState()
            }
            .onReceive(proximityPublisher) { _ in
                guard hasStarted, !isPaused, !isResting, mode.supportsProximityAssist, proximityAutoCount else { return }
                if UIDevice.current.proximityState {
                    let now = Date()
                    if now.timeIntervalSince(lastProximityRepDate) >= 0.75 {
                        lastProximityRepDate = now
                        currentReps += 1
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        syncLiveState()
                    }
                }
            }
        }
    }

    // MARK: - Ready / Start Screen

    private var readyToStartView: some View {
        VStack(spacing: 16) {
            ClearCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeaderLabel(title: "选择运动模式", trailing: "启动即自动计时与采集数据")

                    HStack(spacing: 10) {
                        featuredStartTile(.pushUps, tint: ClearTheme.activity)
                        featuredStartTile(.squats, tint: ClearTheme.sleep)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ExerciseMode.allCases.filter { !$0.isFeatured }) { item in
                                Button {
                                    mode = item
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: item.symbolName)
                                            .font(.system(size: 12, weight: .semibold))
                                        Text(item.displayName)
                                            .font(.system(size: 12, weight: .semibold))
                                    }
                                    .foregroundStyle(mode == item ? .white : ClearTheme.inkPrimary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(
                                        mode == item ? ClearTheme.activity : ClearTheme.subtleSurface,
                                        in: Capsule()
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }

            ClearCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: mode.symbolName)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(ClearTheme.activity)
                            .frame(width: 46, height: 46)
                            .background(ClearTheme.activity.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(mode.displayName)
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Text(mode.subtitle)
                                .font(.system(size: 12))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                        Spacer()
                    }

                    if mode.supportsProximityAssist {
                        Toggle(isOn: $proximityAutoCount) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("贴近感应自动计次")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(ClearTheme.inkPrimary)
                                Text("手机平放垫上，胸口每次下压接近屏幕自动 +1")
                                    .font(.system(size: 11))
                                    .foregroundStyle(ClearTheme.inkSecondary)
                            }
                        }
                        .tint(ClearTheme.activity)
                    }

                    if mode.supportsLoadKg {
                        HStack {
                            Text("附加负重")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Spacer()
                            HStack(spacing: 10) {
                                Button {
                                    weightKg = max(0, weightKg - 2.5)
                                } label: {
                                    Image(systemName: "minus")
                                        .frame(width: 28, height: 28)
                                        .background(ClearTheme.subtleSurface, in: Circle())
                                }
                                Text(weightKg == 0 ? "自重" : String(format: "+%.1f kg", weightKg))
                                    .font(.system(size: 13, weight: .semibold))
                                    .monospacedDigit()
                                    .frame(minWidth: 64)
                                Button {
                                    weightKg = min(200, weightKg + 2.5)
                                } label: {
                                    Image(systemName: "plus")
                                        .frame(width: 28, height: 28)
                                        .background(ClearTheme.subtleSurface, in: Circle())
                                }
                            }
                            .foregroundStyle(ClearTheme.inkPrimary)
                        }
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "applewatch")
                            .font(.system(size: 12))
                            .foregroundStyle(ClearTheme.activity)
                        Text(store.watchBridge.isReachable
                             ? "手表在线：点击开始将同步联动手表采集实时心率与体感"
                             : "点击开始记录时长、次数、节奏与消耗；也可直接从手表启动")
                            .font(.system(size: 11))
                            .foregroundStyle(ClearTheme.inkSecondary)
                    }

                    Button {
                        startSession(seedDemoProgress: false)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                            Text("开始\(mode.displayName)")
                        }
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(ClearTheme.activity, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func featuredStartTile(_ item: ExerciseMode, tint: Color) -> some View {
        let selected = (mode == item)
        return Button {
            mode = item
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: item.symbolName)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(selected ? .white : tint)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.white)
                    }
                }
                Text(item.displayName)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(selected ? .white : ClearTheme.inkPrimary)
                Text(item == .pushUps ? "胸口感应 / 手表联动" : "手表体感 / 实时心率")
                    .font(.system(size: 11))
                    .foregroundStyle(selected ? .white.opacity(0.85) : ClearTheme.inkSecondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? tint : ClearTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Live Recording View (Active Workout)

    private var liveRecordingView: some View {
        VStack(spacing: 14) {
            // Top live elapsed timer & status bar
            ClearCard(padding: 18) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(isPaused ? ClearTheme.amber : ClearTheme.activity)
                                .frame(width: 8, height: 8)
                            Text(isPaused ? "已暂停" : (isResting ? "组间休息中" : "实时记录中"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                        Text(DateKeyFormatter.formatDurationSeconds(Double(totalElapsedSeconds)))
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .foregroundStyle(ClearTheme.inkPrimary)
                            .monospacedDigit()
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("第 \(completedSets.count + 1) 组")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(ClearTheme.activity)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(ClearTheme.activity.opacity(0.12), in: Capsule())
                        if mode.supportsProximityAssist && proximityAutoCount {
                            Text("靠近自动 +1 已开")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                    }
                }
            }

            // Live 3-telemetry strip: Heart Rate / Active Kcal / Cadence
            HStack(spacing: 10) {
                liveMetricBox(
                    label: "实时心率",
                    value: displayedHeartRate.map { "\(Int($0.rounded()))" } ?? "—",
                    unit: "bpm",
                    tint: ClearTheme.heart
                )
                liveMetricBox(
                    label: "实时消耗",
                    value: "\(Int(estimatedLiveKcal.rounded()))",
                    unit: "千卡",
                    tint: ClearTheme.activity
                )
                liveMetricBox(
                    label: mode.trackingStyle == .reps ? "节奏" : "本组",
                    value: mode.trackingStyle == .reps ? "\(liveCadencePerMin)" : DateKeyFormatter.formatDurationSeconds(Double(setElapsedSeconds)),
                    unit: mode.trackingStyle == .reps ? "次/分" : "",
                    tint: ClearTheme.sleep
                )
            }

            // Central huge tap-to-count surface OR rest countdown
            if isResting {
                ClearCard(padding: 22) {
                    VStack(spacing: 12) {
                        Text("组间休息倒计时")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ClearTheme.inkSecondary)
                        Text("\(restRemaining) 秒")
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                            .foregroundStyle(ClearTheme.sleep)
                            .monospacedDigit()
                        HStack(spacing: 10) {
                            Button("+15秒") { restRemaining += 15 }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(ClearTheme.subtleSurface, in: Capsule())
                            Button("立刻开始下组") {
                                isResting = false
                                restRemaining = 0
                                setStart = Date()
                                syncLiveState()
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(ClearTheme.sleep, in: Capsule())
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            } else if mode.trackingStyle == .reps {
                ClearCard(padding: 20) {
                    VStack(spacing: 14) {
                        Button {
                            guard !isPaused else { return }
                            currentReps += 1
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            syncLiveState()
                        } label: {
                            VStack(spacing: 6) {
                                Text("\(currentReps)")
                                    .font(.system(size: 72, weight: .bold, design: .rounded))
                                    .foregroundStyle(ClearTheme.inkPrimary)
                                    .monospacedDigit()
                                Text("轻点此处 +1 · 累计 \(totalRepsSoFar) 次")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(ClearTheme.activity)
                                    .monospacedDigit()
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                            .background(ClearTheme.subtleSurface.opacity(0.65), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 10) {
                            smallRepBtn("-1") {
                                currentReps = max(0, currentReps - 1)
                                syncLiveState()
                            }
                            smallRepBtn("+5") {
                                currentReps += 5
                                syncLiveState()
                            }
                            smallRepBtn("+10") {
                                currentReps += 10
                                syncLiveState()
                            }
                        }
                    }
                }
            }

            // Bottom 3 clean controls
            HStack(spacing: 10) {
                Button {
                    isPaused.toggle()
                    syncLiveState()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isPaused ? "play.fill" : "pause.fill")
                        Text(isPaused ? "继续" : "暂停")
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ClearTheme.inkPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(ClearTheme.cardSurface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(ClearTheme.cardBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    completeCurrentSet()
                } label: {
                    Text("记入本组")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(ClearTheme.sleep, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(mode.trackingStyle == .reps ? currentReps == 0 : setElapsedSeconds == 0)
                .opacity((mode.trackingStyle == .reps ? currentReps == 0 : setElapsedSeconds == 0) ? 0.45 : 1)
            }

            if !completedSets.isEmpty {
                ClearCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeaderLabel(title: "已记录分组", trailing: "共 \(completedSets.count) 组")
                        ForEach(completedSets) { set in
                            HStack {
                                Text("第 \(set.setNumber) 组")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(ClearTheme.inkPrimary)
                                Spacer()
                                Text(mode.trackingStyle == .reps ? "\(set.reps) 次" : DateKeyFormatter.formatDurationSeconds(set.durationSeconds))
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(ClearTheme.activity)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
    }

    private func liveMetricBox(label: String, value: String, unit: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ClearTheme.inkSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                    .monospacedDigit()
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ClearTheme.inkSecondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ClearTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ClearTheme.cardBorder, lineWidth: 1))
    }

    private func smallRepBtn(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(ClearTheme.inkPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(ClearTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    private func startSession(seedDemoProgress: Bool) {
        sessionId = UUID()
        sessionStart = Date()
        setStart = sessionStart
        hasStarted = true
        isPaused = false

        if seedDemoProgress {
            // For deterministic demo screenshots: show an active session in progress.
            totalElapsedSeconds = 148
            setElapsedSeconds = 36
            completedSets = [
                ExerciseSetRecord(setNumber: 1, reps: 20, durationSeconds: 48, completedAt: sessionStart.addingTimeInterval(-95))
            ]
            currentReps = 16
            latestLiveHR = 128
        } else {
            totalElapsedSeconds = 0
            setElapsedSeconds = 0
            completedSets = []
            currentReps = 0
            latestLiveHR = store.todayRecovery?.latestHeartRate
            store.notifyWatchStartWorkout(mode)
        }

        if mode.supportsProximityAssist && proximityAutoCount {
            UIDevice.current.isProximityMonitoringEnabled = true
        }
        syncLiveState()
    }

    private func cleanupSensors() {
        UIDevice.current.isProximityMonitoringEnabled = false
    }

    private func completeCurrentSet() {
        let now = Date()
        let dur = Double(max(5, setElapsedSeconds))
        completedSets.append(ExerciseSetRecord(
            setNumber: completedSets.count + 1,
            reps: mode.trackingStyle == .reps ? currentReps : 0,
            durationSeconds: dur,
            weightKg: weightKg > 0 ? weightKg : nil,
            completedAt: now
        ))
        currentReps = 0
        setElapsedSeconds = 0
        isResting = true
        restRemaining = mode.defaultRestSeconds
        setStart = now
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        syncLiveState()
    }

    private func finishAndSave() {
        cleanupSensors()
        if (mode.trackingStyle == .reps && currentReps > 0) || (mode.trackingStyle == .duration && setElapsedSeconds >= 5) {
            completeCurrentSet()
        }
        guard !completedSets.isEmpty else {
            store.broadcastLiveWorkout(nil)
            dismiss()
            return
        }
        let end = Date()
        let totalDur = Double(max(10, totalElapsedSeconds))
        let avgHR: Double? = hrSamples.isEmpty ? latestLiveHR : (hrSamples.map(\.bpm).reduce(0, +) / Double(hrSamples.count))
        let maxHR: Double? = hrSamples.map(\.bpm).max() ?? latestLiveHR

        let session = GuidedWorkoutSession(
            id: sessionId,
            mode: mode,
            startDate: sessionStart,
            endDate: end,
            durationSeconds: totalDur,
            sets: completedSets,
            estimatedKcal: estimatedLiveKcal,
            averageHeartRate: avgHR,
            maxHeartRate: maxHR,
            heartRateSeries: hrSamples,
            sourceDevice: .iPhone
        )
        store.saveGuidedSession(session)
        dismiss()
    }

    private func syncLiveState() {
        let live = LiveWorkoutState(
            sessionId: sessionId,
            mode: mode,
            sourceDevice: .iPhone,
            startedAt: sessionStart,
            elapsedSeconds: totalElapsedSeconds,
            currentSetNumber: completedSets.count + 1,
            currentReps: currentReps,
            completedReps: completedTotalReps,
            completedSets: completedSets.count,
            activeKcal: estimatedLiveKcal,
            liveHeartRate: displayedHeartRate,
            isPaused: isPaused,
            isResting: isResting,
            restRemainingSeconds: restRemaining
        )
        store.broadcastLiveWorkout(live)
    }
}
