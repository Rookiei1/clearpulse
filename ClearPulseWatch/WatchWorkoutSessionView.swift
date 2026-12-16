import SwiftUI
import WatchKit

struct WatchWorkoutSessionView: View {
    let mode: ExerciseMode
    @ObservedObject var sessionManager: WatchSessionManager
    @Environment(\.dismiss) private var dismiss

    @StateObject private var motionAssist = SquatMotionAssist()

    @State private var sessionId = UUID()
    @State private var sessionStart = Date()
    @State private var setStart = Date()

    @State private var crownReps: Double = 0
    @State private var currentReps: Int = 0
    @State private var completedSets: [ExerciseSetRecord] = []

    @State private var isTimerRunning: Bool = false
    @State private var setElapsedSeconds: Int = 0

    @State private var isResting: Bool = false
    @State private var restRemaining: Int = 0

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var completedTotalReps: Int {
        completedSets.reduce(0) { $0 + $1.reps }
    }

    private let mintAccent = Color(red: 0.10, green: 0.78, blue: 0.70)
    private let indigoAccent = Color(red: 0.45, green: 0.54, blue: 0.98)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    HStack {
                        Image(systemName: mode.symbolName)
                            .foregroundStyle(mintAccent)
                        Text(mode.displayName)
                            .font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Text("第\(completedSets.count + 1)组")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(mintAccent)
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
                                    motionAssist.start {
                                        currentReps += 1
                                        crownReps = Double(currentReps)
                                        pushLiveState()
                                    }
                                } else {
                                    motionAssist.stop()
                                }
                            }
                        )) {
                            Text("体感计次")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .tint(mintAccent)
                        .padding(.horizontal, 4)
                    }

                    HStack(spacing: 6) {
                        Button {
                            completeSet()
                        } label: {
                            Text("下组")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(indigoAccent)
                        .disabled(mode.trackingStyle == .reps ? currentReps == 0 : setElapsedSeconds == 0)

                        Button {
                            finishAndSync()
                        } label: {
                            Text("完成")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(mintAccent)
                        .disabled(completedSets.isEmpty && currentReps == 0 && setElapsedSeconds < 5)
                    }
                }
                .padding(.horizontal, 4)
            }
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
            if isResting {
                if restRemaining > 1 {
                    restRemaining -= 1
                    pushLiveState()
                } else {
                    isResting = false
                    restRemaining = 0
                    setStart = Date()
                    WKInterfaceDevice.current().play(.start)
                    pushLiveState()
                }
            } else if isTimerRunning {
                setElapsedSeconds += 1
            }
        }
        .onDisappear {
            motionAssist.stop()
        }
    }

    private var repsPanel: some View {
        VStack(spacing: 8) {
            Text("\(currentReps)")
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()

            Text("累计 \(completedTotalReps + currentReps) 次 · 旋表冠可调")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .monospacedDigit()

            HStack(spacing: 6) {
                Button {
                    currentReps = max(0, currentReps - 1)
                    crownReps = Double(currentReps)
                    WKInterfaceDevice.current().play(.click)
                    pushLiveState()
                } label: {
                    Text("-1")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    currentReps += 1
                    crownReps = Double(currentReps)
                    WKInterfaceDevice.current().play(.click)
                    pushLiveState()
                } label: {
                    Text("+1")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(mintAccent)

                Button {
                    currentReps += 5
                    crownReps = Double(currentReps)
                    WKInterfaceDevice.current().play(.directionUp)
                    pushLiveState()
                } label: {
                    Text("+5")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var durationPanel: some View {
        VStack(spacing: 8) {
            Text(DateKeyFormatter.formatDurationSeconds(Double(setElapsedSeconds)))
                .font(.system(size: 36, weight: .bold, design: .rounded))
                .monospacedDigit()

            Button {
                isTimerRunning.toggle()
                WKInterfaceDevice.current().play(isTimerRunning ? .start : .stop)
            } label: {
                Label(isTimerRunning ? "暂停" : "开始", systemImage: isTimerRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(mintAccent)
        }
    }

    private var restPanel: some View {
        VStack(spacing: 8) {
            Text("组间休息")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Text("\(restRemaining)s")
                .font(.system(size: 40, weight: .bold, design: .rounded))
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
        .padding(.vertical, 6)
    }

    private func completeSet() {
        let now = Date()
        let dur = mode.trackingStyle == .reps
            ? max(10, now.timeIntervalSince(setStart))
            : Double(max(1, setElapsedSeconds))
        completedSets.append(ExerciseSetRecord(
            setNumber: completedSets.count + 1,
            reps: mode.trackingStyle == .reps ? currentReps : 0,
            durationSeconds: dur,
            completedAt: now
        ))
        currentReps = 0
        crownReps = 0
        setElapsedSeconds = 0
        isTimerRunning = false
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
        guard !completedSets.isEmpty else {
            sessionManager.sendLiveWorkoutEnded(sessionId)
            dismiss()
            return
        }
        let end = Date()
        let totalDur = max(completedSets.reduce(0) { $0 + $1.durationSeconds }, end.timeIntervalSince(sessionStart))
        let record = GuidedWorkoutSession(
            id: sessionId,
            mode: mode,
            startDate: sessionStart,
            endDate: end,
            durationSeconds: totalDur,
            sets: completedSets,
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
            currentSetNumber: completedSets.count + 1,
            currentReps: currentReps,
            completedReps: completedTotalReps,
            completedSets: completedSets.count,
            isResting: isResting,
            restRemainingSeconds: restRemaining
        )
        sessionManager.sendLiveWorkout(state)
    }
}
