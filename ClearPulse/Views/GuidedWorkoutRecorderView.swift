import SwiftUI

struct GuidedWorkoutRecorderView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var mode: ExerciseMode
    @State private var sessionId = UUID()
    @State private var sessionStart = Date()
    @State private var setStart = Date()

    @State private var currentReps: Int = 0
    @State private var weightKg: Double = 0
    @State private var completedSets: [ExerciseSetRecord] = []

    // Duration mode timer
    @State private var isTimerRunning: Bool = false
    @State private var setElapsedSeconds: Int = 0

    // Rest timer between sets
    @State private var isResting: Bool = false
    @State private var restRemaining: Int = 0

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(initialMode: ExerciseMode) {
        _mode = State(initialValue: initialMode)
    }

    private var completedTotalReps: Int {
        completedSets.reduce(0) { $0 + $1.reps }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    modeSelectorStrip
                    activeCounterCard
                    if isResting {
                        restCountdownCard
                    }
                    if !completedSets.isEmpty {
                        completedSetsCard
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(ClearTheme.canvas.ignoresSafeArea())
            .navigationTitle("专项训练记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        store.broadcastLiveWorkout(nil)
                        dismiss()
                    }
                    .foregroundStyle(ClearTheme.inkSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("结束保存") {
                        finishAndSave()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(canSave ? ClearTheme.activity : ClearTheme.inkSecondary)
                    .disabled(!canSave)
                }
            }
            .onReceive(ticker) { _ in
                if isResting {
                    if restRemaining > 1 {
                        restRemaining -= 1
                        syncLiveState()
                    } else {
                        isResting = false
                        restRemaining = 0
                        setStart = Date()
                        syncLiveState()
                    }
                } else if isTimerRunning {
                    setElapsedSeconds += 1
                }
            }
        }
    }

    private var canSave: Bool {
        !completedSets.isEmpty || currentReps > 0 || setElapsedSeconds >= 5
    }

    // MARK: - Mode Picker

    private var modeSelectorStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeaderLabel(title: "选择运动模式", trailing: "优先内置俯卧撑 / 深蹲")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ExerciseMode.allCases) { item in
                        Button {
                            guard completedSets.isEmpty && currentReps == 0 && setElapsedSeconds == 0 else { return }
                            mode = item
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: item.symbolName)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(item.displayName)
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(mode == item ? .white : ClearTheme.inkPrimary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background(
                                mode == item ? ClearTheme.activity : ClearTheme.cardSurface,
                                in: Capsule()
                            )
                            .overlay(Capsule().stroke(ClearTheme.cardBorder, lineWidth: mode == item ? 0 : 1))
                            .opacity((!completedSets.isEmpty || currentReps > 0 || setElapsedSeconds > 0) && mode != item ? 0.45 : 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Main Counter / Timer Card

    private var activeCounterCard: some View {
        ClearCard(padding: 22) {
            VStack(spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(mode.displayName)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(ClearTheme.inkPrimary)
                        Text(mode.subtitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ClearTheme.inkSecondary)
                    }
                    Spacer()
                    Text("第 \(completedSets.count + 1) 组")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ClearTheme.activity)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(ClearTheme.activity.opacity(0.12), in: Capsule())
                }

                if mode.trackingStyle == .reps {
                    repsInteractionBody
                } else {
                    durationInteractionBody
                }

                if mode.supportsLoadKg {
                    HStack {
                        Text("附加负重")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ClearTheme.inkSecondary)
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
                                .foregroundStyle(ClearTheme.inkPrimary)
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
                    .padding(.top, 4)
                }

                Button {
                    completeCurrentSet()
                } label: {
                    Text(mode.trackingStyle == .reps ? "完成本组并进入休息" : "记入本组")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            (mode.trackingStyle == .reps ? currentReps > 0 : setElapsedSeconds > 0)
                                ? ClearTheme.activity
                                : ClearTheme.inkSecondary.opacity(0.35),
                            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(mode.trackingStyle == .reps ? currentReps == 0 : setElapsedSeconds == 0)
            }
        }
    }

    private var repsInteractionBody: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text("\(currentReps)")
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .foregroundStyle(ClearTheme.inkPrimary)
                    .monospacedDigit()
                Text("本组次数 · 本次累计 \(completedTotalReps + currentReps) 次")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ClearTheme.inkSecondary)
                    .monospacedDigit()
            }
            .padding(.vertical, 6)

            HStack(spacing: 10) {
                Button {
                    currentReps = max(0, currentReps - 1)
                    syncLiveState()
                } label: {
                    Text("-1")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(ClearTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)

                ForEach(mode.defaultQuickIncrements, id: \.self) { step in
                    Button {
                        isResting = false
                        restRemaining = 0
                        currentReps += step
                        syncLiveState()
                    } label: {
                        Text("+\(step)")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(step == mode.defaultQuickIncrements.first ? .white : ClearTheme.activity)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                step == mode.defaultQuickIncrements.first ? ClearTheme.activity : ClearTheme.activity.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var durationInteractionBody: some View {
        VStack(spacing: 16) {
            Text(DateKeyFormatter.formatDurationSeconds(Double(setElapsedSeconds)))
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .foregroundStyle(ClearTheme.inkPrimary)
                .monospacedDigit()
                .padding(.vertical, 8)

            HStack(spacing: 12) {
                Button {
                    isResting = false
                    isTimerRunning.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isTimerRunning ? "pause.fill" : "play.fill")
                        Text(isTimerRunning ? "暂停" : (setElapsedSeconds > 0 ? "继续" : "开始计时"))
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(ClearTheme.sleep, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    isTimerRunning = false
                    setElapsedSeconds = 0
                } label: {
                    Text("清零")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(ClearTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Rest Countdown Card

    private var restCountdownCard: some View {
        ClearCard(padding: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("组间休息倒计时")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ClearTheme.inkSecondary)
                    Text("\(restRemaining) 秒")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(ClearTheme.sleep)
                        .monospacedDigit()
                }
                Spacer()
                Button("+15秒") {
                    restRemaining += 15
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ClearTheme.inkPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(ClearTheme.subtleSurface, in: Capsule())

                Button("跳过") {
                    isResting = false
                    restRemaining = 0
                    setStart = Date()
                    syncLiveState()
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ClearTheme.sleep)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(ClearTheme.sleep.opacity(0.12), in: Capsule())
            }
        }
    }

    // MARK: - Completed Sets List

    private var completedSetsCard: some View {
        ClearCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeaderLabel(title: "已完成组数", trailing: "共 \(completedSets.count) 组")
                ForEach(completedSets) { set in
                    HStack {
                        Text("第 \(set.setNumber) 组")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ClearTheme.inkPrimary)
                        if let kg = set.weightKg, kg > 0 {
                            Text(String(format: "+%.1f kg", kg))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                        Spacer()
                        Text(mode.trackingStyle == .reps ? "\(set.reps) 次" : DateKeyFormatter.formatDurationSeconds(set.durationSeconds))
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(ClearTheme.activity)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }

    // MARK: - Actions

    private func completeCurrentSet() {
        let now = Date()
        let setDuration = mode.trackingStyle == .reps
            ? max(10, now.timeIntervalSince(setStart))
            : Double(max(1, setElapsedSeconds))
        let record = ExerciseSetRecord(
            setNumber: completedSets.count + 1,
            reps: mode.trackingStyle == .reps ? currentReps : 0,
            durationSeconds: setDuration,
            weightKg: weightKg > 0 ? weightKg : nil,
            completedAt: now
        )
        completedSets.append(record)
        currentReps = 0
        setElapsedSeconds = 0
        isTimerRunning = false
        isResting = true
        restRemaining = mode.defaultRestSeconds
        setStart = now
        syncLiveState()
    }

    private func finishAndSave() {
        if (mode.trackingStyle == .reps && currentReps > 0) || (mode.trackingStyle == .duration && setElapsedSeconds >= 5) {
            completeCurrentSet()
        }
        guard !completedSets.isEmpty else {
            dismiss()
            return
        }
        let end = Date()
        let totalDur = max(completedSets.reduce(0) { $0 + $1.durationSeconds }, end.timeIntervalSince(sessionStart))
        let session = GuidedWorkoutSession(
            id: sessionId,
            mode: mode,
            startDate: sessionStart,
            endDate: end,
            durationSeconds: totalDur,
            sets: completedSets,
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
            currentSetNumber: completedSets.count + 1,
            currentReps: currentReps,
            completedReps: completedTotalReps,
            completedSets: completedSets.count,
            isResting: isResting,
            restRemainingSeconds: restRemaining
        )
        store.broadcastLiveWorkout(live)
    }
}
