import SwiftUI
import WatchKit

/// Watch live workout view: tap "开始" to immediately start HKWorkoutSession (real heart rate & kcal),
/// live timer, optional motion auto-counting (push-ups/squats) + Crown/tap fine tuning, mirrored to iPhone.
struct WatchWorkoutSessionView: View {
    let mode: ExerciseMode
    let autoStart: Bool
    @ObservedObject var sessionManager: WatchSessionManager
    @Environment(\.dismiss) private var dismiss

    @StateObject private var workoutEngine = WatchWorkoutEngine()
    @StateObject private var motionAssist = SquatMotionAssist()

    @State private var hasStarted: Bool = false
    @State private var isPaused: Bool = false

    @State private var sessionId = UUID()
    @State private var sessionStart = Date()
    @State private var setStart = Date()
    @State private var totalElapsedSeconds: Int = 0
    @State private var setElapsedSeconds: Int = 0

    @State private var crownReps: Double = 0
    @State private var currentReps: Int = 0
    @State private var completedSets: [ExerciseSetRecord] = []

    @State private var isResting: Bool = false
    @State private var restRemaining: Int = 0

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(mode: ExerciseMode, autoStart: Bool = false, sessionManager: WatchSessionManager) {
        self.mode = mode
        self.autoStart = autoStart
        self.sessionManager = sessionManager
    }

    private var completedTotalReps: Int {
        completedSets.reduce(0) { $0 + $1.reps }
    }

    private var totalRepsSoFar: Int {
        completedTotalReps + currentReps
    }

    private var liveKcal: Double {
        let fallback = mode.estimatedKcal(totalReps: totalRepsSoFar, durationSeconds: Double(max(1, totalElapsedSeconds)), averageWeightKg: nil)
        return max(workoutEngine.activeKcal, fallback)
    }

    private let mintAccent = Color(red: 0.10, green: 0.78, blue: 0.70)
    private let indigoAccent = Color(red: 0.45, green: 0.54, blue: 0.98)
    private let coralAccent = Color(red: 0.95, green: 0.42, blue: 0.42)

    var body: some View {
        NavigationStack {
            if !hasStarted {
                readyView
            } else {
                activeWorkoutView
            }
        }
        .onAppear {
            if autoStart && !hasStarted {
                startWorkout()
            }
        }
        .onDisappear {
            motionAssist.stop()
        }
    }

    // MARK: - Start Prompt

    private var readyView: some View {
        VStack(spacing: 12) {
            Image(systemName: mode.symbolName)
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(mintAccent)
            Text(mode.displayName)
                .font(.system(size: 18, weight: .bold))
            Text("启动后自动记录心率、时长、消耗与次数，并实时同步手机")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                startWorkout()
            } label: {
                Label("开始\(mode.displayName)", systemImage: "play.fill")
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(mintAccent)
        }
        .padding(.horizontal, 6)
    }

    // MARK: - Live Recording View

    private var activeWorkoutView: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Text(DateKeyFormatter.formatDurationSeconds(Double(totalElapsedSeconds)))
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(mintAccent)
                        .monospacedDigit()
                    Spacer()
                    HStack(spacing: 3) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(coralAccent)
                        Text(workoutEngine.liveHeartRate.map { "\(Int($0.rounded()))" } ?? "--")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    Text("\(Int(liveKcal.rounded()))千卡")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                if isResting {
                    restPanel
                } else if mode.trackingStyle == .reps {
                    repsPanel
                } else {
                    durationPanel
                }

                if mode.supportsMotionAssist && motionAssist.isAvailable && !isResting {
                    Toggle(isOn: Binding(
                        get: { motionAssist.isActive },
                        set: { enabled in
                            if enabled {
                                motionAssist.start(mode: mode) {
                                    currentReps += 1
                                    crownReps = Double(currentReps)
                                    pushLiveState()
                                }
                            } else {
                                motionAssist.stop()
                            }
                        }
                    )) {
                        Text("自动体感计次")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .tint(mintAccent)
                    .padding(.horizontal, 2)
                }

                HStack(spacing: 6) {
                    Button {
                        completeSet()
                    } label: {
                        Text("下组")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(indigoAccent)
                    .disabled(mode.trackingStyle == .reps ? currentReps == 0 : setElapsedSeconds == 0)

                    Button {
                        finishAndSync()
                    } label: {
                        Text("结束")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(mintAccent)
                }
            }
            .padding(.horizontal, 4)
        }
        .focusable(mode.trackingStyle == .reps && !isResting)
        .digitalCrownRotation(
            $crownReps,
            from: 0,
            through: 300,
            by: 1,
            sensitivity: .medium,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .onChange(of: crownReps) { _, newValue in
            let rounded = max(0, Int(newValue.rounded()))
            if rounded != currentReps {
                currentReps = rounded
                pushLiveState()
            }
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
                    WKInterfaceDevice.current().play(.start)
                }
            } else {
                setElapsedSeconds += 1
            }
            pushLiveState()
        }
    }

    private var repsPanel: some View {
        VStack(spacing: 6) {
            Button {
                currentReps += 1
                crownReps = Double(currentReps)
                WKInterfaceDevice.current().play(.click)
                pushLiveState()
            } label: {
                VStack(spacing: 2) {
                    Text("\(currentReps)")
                        .font(.system(size: 46, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                    Text("第\(completedSets.count + 1)组 · 累计 \(totalRepsSoFar) 次 · 点此+1")
                        .font(.system(size: 10))
                        .foregroundStyle(mintAccent)
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                Button("-1") {
                    currentReps = max(0, currentReps - 1)
                    crownReps = Double(currentReps)
                    pushLiveState()
                }
                .buttonStyle(.bordered)

                Button("+5") {
                    currentReps += 5
                    crownReps = Double(currentReps)
                    WKInterfaceDevice.current().play(.directionUp)
                    pushLiveState()
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var durationPanel: some View {
        VStack(spacing: 8) {
            Text(DateKeyFormatter.formatDurationSeconds(Double(setElapsedSeconds)))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()

            Button {
                isPaused.toggle()
                if isPaused { workoutEngine.pause() } else { workoutEngine.resume() }
                WKInterfaceDevice.current().play(isPaused ? .stop : .start)
            } label: {
                Label(isPaused ? "继续" : "暂停", systemImage: isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(mintAccent)
        }
    }

    private var restPanel: some View {
        VStack(spacing: 8) {
            Text("组间休息")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("\(restRemaining)s")
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .foregroundStyle(indigoAccent)
                .monospacedDigit()
            Button("跳过休息") {
                isResting = false
                restRemaining = 0
                setStart = Date()
                WKInterfaceDevice.current().play(.click)
                pushLiveState()
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }

    private func startWorkout() {
        sessionId = UUID()
        sessionStart = Date()
        setStart = sessionStart
        totalElapsedSeconds = 0
        setElapsedSeconds = 0
        hasStarted = true
        isPaused = false
        WKInterfaceDevice.current().play(.start)

        Task {
            await workoutEngine.start(mode: mode)
        }
        if mode.supportsMotionAssist && motionAssist.isAvailable {
            motionAssist.start(mode: mode) {
                currentReps += 1
                crownReps = Double(currentReps)
                pushLiveState()
            }
        }
        pushLiveState()
    }

    private func completeSet() {
        let now = Date()
        let dur = Double(max(5, setElapsedSeconds))
        completedSets.append(ExerciseSetRecord(
            setNumber: completedSets.count + 1,
            reps: mode.trackingStyle == .reps ? currentReps : 0,
            durationSeconds: dur,
            completedAt: now
        ))
        currentReps = 0
        crownReps = 0
        setElapsedSeconds = 0
        isResting = true
        restRemaining = mode.defaultRestSeconds
        setStart = now
        WKInterfaceDevice.current().play(.success)
        pushLiveState()
    }

    private func finishAndSync() {
        motionAssist.stop()
        if (mode.trackingStyle == .reps && currentReps > 0) || (mode.trackingStyle == .duration && setElapsedSeconds >= 5) {
            completeSet()
        }
        let hasValidSets = !completedSets.isEmpty
        let end = Date()
        let totalDur = Double(max(10, totalElapsedSeconds))
        let avgHR = workoutEngine.averageHeartRate
        let maxHR = workoutEngine.maxHeartRate
        let series = workoutEngine.heartRateSeries
        let kcal = liveKcal

        Task {
            await workoutEngine.end(saveToHealth: hasValidSets)
        }

        guard hasValidSets else {
            sessionManager.sendLiveWorkoutEnded(sessionId)
            dismiss()
            return
        }

        let record = GuidedWorkoutSession(
            id: sessionId,
            mode: mode,
            startDate: sessionStart,
            endDate: end,
            durationSeconds: totalDur,
            sets: completedSets,
            estimatedKcal: kcal,
            averageHeartRate: avgHR,
            maxHeartRate: maxHR,
            heartRateSeries: series,
            sourceDevice: .appleWatch
        )
        sessionManager.sendLiveWorkoutEnded(sessionId)
        sessionManager.sendCompletedWorkout(record)
        dismiss()
    }

    private func pushLiveState() {
        let state = LiveWorkoutState(
            sessionId: sessionId,
            mode: mode,
            sourceDevice: .appleWatch,
            startedAt: sessionStart,
            elapsedSeconds: totalElapsedSeconds,
            currentSetNumber: completedSets.count + 1,
            currentReps: currentReps,
            completedReps: completedTotalReps,
            completedSets: completedSets.count,
            activeKcal: liveKcal,
            liveHeartRate: workoutEngine.liveHeartRate,
            isPaused: isPaused,
            isResting: isResting,
            restRemainingSeconds: restRemaining
        )
        sessionManager.sendLiveWorkout(state)
    }
}
