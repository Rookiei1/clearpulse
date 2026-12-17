import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: AppStore

    private var dateSubtitle: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: Date())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerRow

                    if let live = store.liveWorkout {
                        liveWorkoutBanner(live)
                    }

                    if !store.demoModeEnabled && !store.isHealthAuthorized && !store.hasAnyHealthData {
                        onboardingCard
                    }

                    readinessCard
                    quickModesStrip
                    activityCard
                    sleepCard
                    recoveryAndSyncCard
                    latestWorkoutCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(ClearTheme.canvas.ignoresSafeArea())
            .refreshable {
                await store.refreshHealthData()
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Top Header

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(dateSubtitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ClearTheme.inkSecondary)
                HStack(spacing: 8) {
                    Text("今日")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(ClearTheme.inkPrimary)
                    if store.demoModeEnabled {
                        Text("示例")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ClearTheme.activity)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(ClearTheme.activity.opacity(0.12), in: Capsule())
                    }
                }
            }

            Spacer()

            Button {
                store.showingWatchSheet = true
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.watchBridge.isReachable ? ClearTheme.activity : ClearTheme.inkSecondary.opacity(0.45))
                        .frame(width: 7, height: 7)
                    Image(systemName: "applewatch")
                        .font(.system(size: 13, weight: .semibold))
                    Text(store.watchBridge.isReachable ? "已连通" : "手表")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(ClearTheme.inkPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(ClearTheme.cardSurface, in: Capsule())
                .overlay(Capsule().stroke(ClearTheme.cardBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                store.showingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ClearTheme.inkPrimary)
                    .frame(width: 36, height: 36)
                    .background(ClearTheme.cardSurface, in: Circle())
                    .overlay(Circle().stroke(ClearTheme.cardBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Live Watch Workout Banner

    private func liveWorkoutBanner(_ live: LiveWorkoutState) -> some View {
        ClearCard(padding: 15) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(ClearTheme.activity.opacity(0.14))
                        .frame(width: 40, height: 40)
                    Image(systemName: live.mode.symbolName)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ClearTheme.activity)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("\(live.sourceDevice.rawValue) 正在\(live.mode.displayName)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ClearTheme.inkPrimary)
                        if live.isResting {
                            Text("组间休息 \(live.restRemainingSeconds)s")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ClearTheme.sleep)
                        }
                    }
                    Text("第 \(live.currentSetNumber) 组 · 累计 \(live.totalRepsSoFar) 次 · \(DateKeyFormatter.formatDurationSeconds(Double(live.elapsedSeconds)))" + (live.liveHeartRate.map { " · \(Int($0.rounded())) bpm" } ?? ""))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .monospacedDigit()
                }
                Spacer()
            }
        }
    }

    // MARK: - Onboarding Card (Only when no data & not authorized)

    private var onboardingCard: some View {
        ClearCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "heart.text.square.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(ClearTheme.activity)
                    Text("连接 Apple Watch 健康数据")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ClearTheme.inkPrimary)
                }
                Text("仅在本机只读 Apple Health 中的运动、体能训练、心率与睡眠数据，不上传云端。授权后自动与手表双向同步。")
                    .font(.system(size: 13))
                    .foregroundStyle(ClearTheme.inkSecondary)
                    .lineSpacing(3)

                if let err = store.healthErrorMessage {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(ClearTheme.heart)
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await store.requestHealthAccessAndRefresh() }
                    } label: {
                        Text("授权读取健康数据")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(ClearTheme.activity, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.setDemoMode(true)
                    } label: {
                        Text("看示例")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ClearTheme.inkPrimary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .background(ClearTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Readiness Hero Card

    private var readinessCard: some View {
        let rep = store.report
        return ClearCard(padding: 20) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 18) {
                    readinessRing(score: rep.score)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(rep.level.rawValue)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(ClearTheme.inkPrimary)
                        Text(rep.headline)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(ClearTheme.inkSecondary)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 10) {
                    subScorePill(title: "睡眠", score: rep.sleepSubScore, tint: ClearTheme.sleep)
                    subScorePill(title: "恢复", score: rep.recoverySubScore, tint: ClearTheme.heart)
                    subScorePill(title: "负荷", score: rep.loadSubScore, tint: ClearTheme.activity)
                }
            }
        }
    }

    private func readinessRing(score: Int?) -> some View {
        let ratio = score.map { Double($0) / 100.0 } ?? 0.0
        return ZStack {
            Circle()
                .stroke(ClearTheme.subtleSurface, lineWidth: 8)
            Circle()
                .trim(from: 0, to: ratio)
                .stroke(
                    LinearGradient(
                        colors: [ClearTheme.activity, ClearTheme.sleep],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: 8, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            VStack(spacing: 1) {
                Text(score.map(String.init) ?? "—")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(ClearTheme.inkPrimary)
                    .monospacedDigit()
                Text("节律")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ClearTheme.inkSecondary)
            }
        }
        .frame(width: 76, height: 76)
    }

    private func subScorePill(title: String, score: Int?, tint: Color) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ClearTheme.inkSecondary)
            Spacer(minLength: 2)
            Text(score.map { "\($0)" } ?? "—")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(ClearTheme.inkPrimary)
                .monospacedDigit()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(ClearTheme.subtleSurface.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Featured Guided Modes Strip (Push-ups & Squats)

    private var quickModesStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderLabel(title: "专项开练", trailing: "手表与手机同步计次")

            HStack(spacing: 12) {
                featuredModeTile(
                    mode: .pushUps,
                    todayCount: store.todayPushUpsCount,
                    tint: ClearTheme.activity
                )
                featuredModeTile(
                    mode: .squats,
                    todayCount: store.todaySquatsCount,
                    tint: ClearTheme.sleep
                )
            }
        }
    }

    private func featuredModeTile(mode: ExerciseMode, todayCount: Int, tint: Color) -> some View {
        Button {
            store.openGuidedWorkout(mode: mode)
        } label: {
            ClearCard(padding: 15) {
                HStack(alignment: .top) {
                    Image(systemName: mode.symbolName)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 34, height: 34)
                        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Spacer()
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(tint)
                        .frame(width: 26, height: 26)
                        .background(tint.opacity(0.12), in: Circle())
                }
                Spacer(minLength: 12)
                Text(mode.displayName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ClearTheme.inkPrimary)
                Text(todayCount > 0 ? "今日已做 \(todayCount) 次" : "点击开始按组计次")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ClearTheme.inkSecondary)
                    .monospacedDigit()
                    .padding(.top, 2)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Activity Card

    private var activityCard: some View {
        let act = store.todayActivity
        return ClearCard {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeaderLabel(title: "今日活动", trailing: String(format: "%.1f 公里 · %d 层", act.distanceKm, act.flightsClimbed))

                activityRow(
                    title: "步数",
                    value: "\(act.steps.formatted())",
                    goal: "/ \(store.goals.dailySteps.formatted())",
                    progress: Double(act.steps) / Double(max(1, store.goals.dailySteps)),
                    tint: ClearTheme.activity
                )
                activityRow(
                    title: "活动能量",
                    value: "\(Int(act.activeEnergyKcal.rounded()))",
                    goal: "/ \(store.goals.dailyActiveKcal) 千卡",
                    progress: act.activeEnergyKcal / Double(max(1, store.goals.dailyActiveKcal)),
                    tint: ClearTheme.heart
                )
                activityRow(
                    title: "锻炼时长",
                    value: "\(Int(act.exerciseMinutes.rounded()))",
                    goal: "/ \(store.goals.dailyExerciseMinutes) 分钟",
                    progress: act.exerciseMinutes / Double(max(1, store.goals.dailyExerciseMinutes)),
                    tint: ClearTheme.sleep
                )
            }
        }
    }

    private func activityRow(title: String, value: String, goal: String, progress: Double, tint: Color) -> some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ClearTheme.inkPrimary)
                Spacer()
                Text(value)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(ClearTheme.inkPrimary)
                    .monospacedDigit()
                Text(goal)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ClearTheme.inkSecondary)
                    .monospacedDigit()
            }
            ClearProgressBar(progress: progress, tint: tint, height: 7)
        }
    }

    // MARK: - Sleep Card

    private var sleepCard: some View {
        let sleep = store.lastNightSleep
        return Button {
            store.selectedTab = .records
            store.recordsSegment = .sleep
        } label: {
            ClearCard {
                VStack(alignment: .leading, spacing: 13) {
                    SectionHeaderLabel(
                        title: "昨晚睡眠",
                        trailing: sleep.map { "\(DateKeyFormatter.formatClock($0.bedtime)) – \(DateKeyFormatter.formatClock($0.wakeTime))" } ?? "暂无记录"
                    )

                    if let sleep, sleep.totalAsleepMinutes >= 30 {
                        HStack(alignment: .firstTextBaseline) {
                            Text(DateKeyFormatter.formatHoursMinutes(sleep.totalAsleepMinutes))
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                                .foregroundStyle(ClearTheme.inkPrimary)
                                .monospacedDigit()
                            Spacer()
                            Text("效率 \(Int(sleep.efficiencyPercent.rounded()))%")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ClearTheme.sleep)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(ClearTheme.sleep.opacity(0.11), in: Capsule())
                        }

                        sleepProportionBar(sleep)

                        HStack(spacing: 14) {
                            miniSleepLegend(label: "深睡", minutes: sleep.deepMinutes, color: ClearTheme.sleepDeep)
                            miniSleepLegend(label: "核心", minutes: sleep.coreMinutes, color: ClearTheme.sleepCore)
                            miniSleepLegend(label: "REM", minutes: sleep.remMinutes, color: ClearTheme.sleepREM)
                            Spacer()
                        }
                    } else {
                        Text("佩戴 Apple Watch 入睡后，次日清晨自动汇总各睡眠阶段。")
                            .font(.system(size: 13))
                            .foregroundStyle(ClearTheme.inkSecondary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func sleepProportionBar(_ sleep: SleepNightSummary) -> some View {
        let total = max(1, sleep.deepMinutes + sleep.coreMinutes + sleep.remMinutes + sleep.awakeMinutes)
        return GeometryReader { geo in
            HStack(spacing: 2) {
                barSlice(ratio: sleep.deepMinutes / total, width: geo.size.width, color: ClearTheme.sleepDeep)
                barSlice(ratio: sleep.coreMinutes / total, width: geo.size.width, color: ClearTheme.sleepCore)
                barSlice(ratio: sleep.remMinutes / total, width: geo.size.width, color: ClearTheme.sleepREM)
                barSlice(ratio: sleep.awakeMinutes / total, width: geo.size.width, color: ClearTheme.sleepAwake)
            }
            .clipShape(Capsule())
        }
        .frame(height: 9)
    }

    @ViewBuilder
    private func barSlice(ratio: Double, width: CGFloat, color: Color) -> some View {
        if ratio > 0.01 {
            Rectangle()
                .fill(color)
                .frame(width: max(4, width * ratio - 2))
        }
    }

    private func miniSleepLegend(label: String, minutes: Double, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text("\(label) \(DateKeyFormatter.formatShortHoursMinutes(minutes))")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ClearTheme.inkSecondary)
                .monospacedDigit()
        }
    }

    // MARK: - Recovery & Bidirectional Check-in Card

    private var recoveryAndSyncCard: some View {
        let rec = store.todayRecovery
        let base = store.report.baseline

        return ClearCard {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeaderLabel(title: "恢复与体感", trailing: store.latestCheckIn.map { "体感：\($0.feeling.displayName)" })

                HStack(spacing: 12) {
                    metricBox(
                        label: "静息心率",
                        value: rec?.restingHeartRate.map { "\(Int($0.rounded()))" } ?? "—",
                        unit: "bpm",
                        delta: deltaLabel(current: rec?.restingHeartRate, baseline: base.averageRestingHeartRate, unit: ""),
                        tint: ClearTheme.heart
                    )
                    metricBox(
                        label: "HRV",
                        value: rec?.hrvSDNN.map { "\(Int($0.rounded()))" } ?? "—",
                        unit: "ms",
                        delta: deltaLabel(current: rec?.hrvSDNN, baseline: base.averageHRV, unit: ""),
                        tint: ClearTheme.activity
                    )
                }

                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(ClearTheme.sleep)
                        Text("今日饮水 \(store.waterCupsToday)/\(store.goals.waterTargetCups) 杯")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ClearTheme.inkPrimary)
                            .monospacedDigit()
                    }
                    Spacer()
                    Button {
                        store.adjustWaterCups(by: 1)
                    } label: {
                        Text("+1 杯")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ClearTheme.activity)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(ClearTheme.activity.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func metricBox(label: String, value: String, unit: String, delta: String?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ClearTheme.inkSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(ClearTheme.inkPrimary)
                    .monospacedDigit()
                Text(unit)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ClearTheme.inkSecondary)
            }
            Text(delta ?? "对比 14 天基线")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(delta == nil ? ClearTheme.inkSecondary : tint)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ClearTheme.subtleSurface.opacity(0.72), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private func deltaLabel(current: Double?, baseline: Double?, unit: String) -> String? {
        guard let cur = current, let base = baseline else { return nil }
        let diff = Int((cur - base).rounded())
        if diff == 0 { return "持平 14 天基线" }
        return diff > 0 ? "较基线 +\(diff)\(unit)" : "较基线 \(diff)\(unit)"
    }

    // MARK: - Latest Workout Summary Row

    @ViewBuilder
    private var latestWorkoutCard: some View {
        if let latestGuided = store.guidedSessions.first,
           (store.workouts.first == nil || latestGuided.startDate >= store.workouts.first!.startDate) {
            Button {
                store.selectedGuidedSessionForSheet = latestGuided
            } label: {
                ClearCard(padding: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: latestGuided.mode.symbolName)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(ClearTheme.activity)
                            .frame(width: 40, height: 40)
                            .background(ClearTheme.activity.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        VStack(alignment: .leading, spacing: 3) {
                            Text("最近训练 · \(latestGuided.mode.displayName)")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Text(latestGuided.mode.trackingStyle == .reps
                                 ? "\(latestGuided.totalSets) 组 · 共 \(latestGuided.totalReps) 次 · \(latestGuided.sourceDevice.rawValue)"
                                 : "\(latestGuided.totalSets) 组 · \(DateKeyFormatter.formatDurationSeconds(latestGuided.durationSeconds))")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(ClearTheme.inkSecondary)
                                .monospacedDigit()
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ClearTheme.inkSecondary)
                    }
                }
            }
            .buttonStyle(.plain)
        } else if let latest = store.workouts.first {
            Button {
                store.selectedWorkoutForSheet = latest
            } label: {
                ClearCard(padding: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: latest.kind.symbolName)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(ClearTheme.activity)
                            .frame(width: 40, height: 40)
                            .background(ClearTheme.activity.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        VStack(alignment: .leading, spacing: 3) {
                            Text("最近训练 · \(latest.kind.displayName)")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Text("\(Int(latest.durationMinutes.rounded())) 分钟 · \(Int(latest.activeEnergyKcal.rounded())) 千卡" + (latest.averageHeartRate.map { " · 均心率 \(Int($0.rounded()))" } ?? ""))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(ClearTheme.inkSecondary)
                                .monospacedDigit()
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ClearTheme.inkSecondary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }
}
