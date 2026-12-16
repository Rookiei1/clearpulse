import Charts
import SwiftUI

private enum ActivityChartMetric: String, CaseIterable {
    case steps = "步数"
    case energy = "千卡"
    case exercise = "锻炼"
}

private enum UnifiedRecordFilter: String, CaseIterable {
    case all = "全部"
    case pushUps = "俯卧撑"
    case squats = "深蹲"
    case watchWorkouts = "手表体能"
}

private enum UnifiedWorkoutRow: Identifiable {
    case hk(WorkoutRecord)
    case guided(GuidedWorkoutSession)

    var id: String {
        switch self {
        case .hk(let w): return "hk-\(w.id.uuidString)"
        case .guided(let g): return "gd-\(g.id.uuidString)"
        }
    }

    var date: Date {
        switch self {
        case .hk(let w): return w.startDate
        case .guided(let g): return g.startDate
        }
    }
}

struct RecordsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var chartMetric: ActivityChartMetric = .steps
    @State private var filter: UnifiedRecordFilter = .all
    @State private var selectedSleepIndex: Int = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    topBar

                    if store.recordsSegment == .workouts {
                        workoutsContent
                    } else {
                        sleepContent
                    }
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

    // MARK: - Top Segmented Header

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("记录")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(ClearTheme.inkPrimary)
                Spacer()
                if store.recordsSegment == .workouts {
                    Button {
                        store.openGuidedWorkout(mode: .pushUps)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .bold))
                            Text("开练")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(ClearTheme.activity, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Picker("记录分类", selection: $store.recordsSegment) {
                ForEach(RecordsSegment.allCases, id: \.self) { seg in
                    Text(seg.rawValue).tag(seg)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: - Workouts Section

    private var workoutsContent: some View {
        VStack(spacing: 16) {
            quickModeLaunchCard
            weeklyActivityChartCard
            unifiedWorkoutListCard
        }
    }

    private var quickModeLaunchCard: some View {
        ClearCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeaderLabel(title: "运动模式", trailing: "支持组次记录与手表联动")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach([ExerciseMode.pushUps, .squats, .plank, .pullUps, .crunches, .jumpRope, .outdoorRun, .hiit]) { mode in
                            Button {
                                store.openGuidedWorkout(mode: mode)
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: mode.symbolName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(mode.isFeatured ? .white : ClearTheme.activity)
                                    Text(mode.displayName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(mode.isFeatured ? .white : ClearTheme.inkPrimary)
                                }
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9)
                                .background(
                                    mode.isFeatured ? ClearTheme.activity : ClearTheme.subtleSurface,
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var weeklyActivityChartCard: some View {
        let sevenDays = Array(store.activities.suffix(7))

        return ClearCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("近 7 天活动")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ClearTheme.inkPrimary)
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach(ActivityChartMetric.allCases, id: \.self) { m in
                            Button {
                                chartMetric = m
                            } label: {
                                Text(m.rawValue)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(chartMetric == m ? .white : ClearTheme.inkSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(
                                        chartMetric == m ? ClearTheme.activity : ClearTheme.subtleSurface,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if sevenDays.isEmpty {
                    Text("暂无最近 7 天活动记录。")
                        .font(.system(size: 13))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .padding(.vertical, 24)
                } else {
                    Chart(sevenDays) { item in
                        BarMark(
                            x: .value("日期", DateKeyFormatter.formatShortDay(item.date)),
                            y: .value(chartMetric.rawValue, metricValue(for: item))
                        )
                        .foregroundStyle(metricTint.gradient)
                        .cornerRadius(6)
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                            AxisGridLine().foregroundStyle(ClearTheme.cardBorder)
                            AxisValueLabel()
                                .font(.system(size: 10))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                    }
                    .chartXAxis {
                        AxisMarks { value in
                            AxisValueLabel()
                                .font(.system(size: 11))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                    }
                    .frame(height: 150)
                }
            }
        }
    }

    private func metricValue(for item: DailyActivitySummary) -> Double {
        switch chartMetric {
        case .steps: return Double(item.steps)
        case .energy: return item.activeEnergyKcal
        case .exercise: return item.exerciseMinutes
        }
    }

    private var metricTint: Color {
        switch chartMetric {
        case .steps: return ClearTheme.activity
        case .energy: return ClearTheme.heart
        case .exercise: return ClearTheme.sleep
        }
    }

    private var filteredRows: [UnifiedWorkoutRow] {
        var rows: [UnifiedWorkoutRow] = []
        switch filter {
        case .all:
            rows = store.workouts.map(UnifiedWorkoutRow.hk) + store.guidedSessions.map(UnifiedWorkoutRow.guided)
        case .pushUps:
            rows = store.guidedSessions.filter { $0.mode == .pushUps }.map(UnifiedWorkoutRow.guided)
        case .squats:
            rows = store.guidedSessions.filter { $0.mode == .squats }.map(UnifiedWorkoutRow.guided)
        case .watchWorkouts:
            rows = store.workouts.map(UnifiedWorkoutRow.hk)
        }
        return rows.sorted { $0.date > $1.date }
    }

    private var unifiedWorkoutListCard: some View {
        ClearCard {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeaderLabel(title: "全部运动记录", trailing: "共 \(filteredRows.count) 条")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(UnifiedRecordFilter.allCases, id: \.self) { f in
                            Button {
                                filter = f
                            } label: {
                                Text(f.rawValue)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(filter == f ? ClearTheme.activity : ClearTheme.inkSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        filter == f ? ClearTheme.activity.opacity(0.12) : ClearTheme.subtleSurface,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if filteredRows.isEmpty {
                    Text("还没有匹配的运动记录。佩戴手表运动或点击上方「俯卧撑 / 深蹲」即可开始记录。")
                        .font(.system(size: 13))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .padding(.vertical, 14)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(filteredRows.prefix(25).enumerated()), id: \.element.id) { index, row in
                            if index > 0 {
                                Divider()
                                    .overlay(ClearTheme.cardBorder)
                                    .padding(.vertical, 10)
                            }
                            workoutRowView(row)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func workoutRowView(_ row: UnifiedWorkoutRow) -> some View {
        switch row {
        case .hk(let w):
            Button {
                store.selectedWorkoutForSheet = w
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: w.kind.symbolName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ClearTheme.activity)
                        .frame(width: 38, height: 38)
                        .background(ClearTheme.activity.opacity(0.11), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(w.kind.displayName)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Text(DateKeyFormatter.formatShortDay(w.startDate))
                                .font(.system(size: 12))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                        HStack(spacing: 8) {
                            Text("\(Int(w.durationMinutes.rounded())) 分钟")
                            Text("·")
                            Text("\(Int(w.activeEnergyKcal.rounded())) 千卡")
                            if let km = w.distanceKm {
                                Text("·")
                                Text(String(format: "%.2f km", km))
                            }
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .monospacedDigit()
                    }
                    Spacer()
                    if let hr = w.averageHeartRate {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(Int(hr.rounded()))")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(ClearTheme.heart)
                                .monospacedDigit()
                            Text("均心率")
                                .font(.system(size: 10))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ClearTheme.inkSecondary.opacity(0.7))
                }
            }
            .buttonStyle(.plain)

        case .guided(let g):
            Button {
                store.selectedGuidedSessionForSheet = g
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: g.mode.symbolName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ClearTheme.sleep)
                        .frame(width: 38, height: 38)
                        .background(ClearTheme.sleep.opacity(0.11), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(g.mode.displayName)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Text(DateKeyFormatter.formatShortDay(g.startDate))
                                .font(.system(size: 12))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                        Text("\(g.totalSets) 组 · \(DateKeyFormatter.formatDurationSeconds(g.durationSeconds)) · \(g.sourceDevice.rawValue)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ClearTheme.inkSecondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        if g.mode.trackingStyle == .reps {
                            Text("\(g.totalReps) 次")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(ClearTheme.sleep)
                                .monospacedDigit()
                            Text("最佳 \(g.bestSetReps)")
                                .font(.system(size: 10))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        } else {
                            Text("\(Int((g.totalSetDurationSeconds).rounded())) 秒")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(ClearTheme.sleep)
                                .monospacedDigit()
                            Text("有效保持")
                                .font(.system(size: 10))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ClearTheme.inkSecondary.opacity(0.7))
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Sleep Section

    private var sleepContent: some View {
        let recentSeven = Array(store.sleeps.suffix(7).reversed())
        let activeNight: SleepNightSummary? = recentSeven.indices.contains(selectedSleepIndex) ? recentSeven[selectedSleepIndex] : recentSeven.first

        return VStack(spacing: 16) {
            if !recentSeven.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(recentSeven.enumerated()), id: \.element.id) { idx, night in
                            Button {
                                selectedSleepIndex = idx
                            } label: {
                                VStack(spacing: 2) {
                                    Text(idx == 0 ? "昨晚" : DateKeyFormatter.formatShortDay(night.wakeDate))
                                        .font(.system(size: 12, weight: .semibold))
                                    Text(night.totalAsleepMinutes >= 30 ? DateKeyFormatter.formatShortHoursMinutes(night.totalAsleepMinutes) : "—")
                                        .font(.system(size: 10, weight: .medium))
                                        .monospacedDigit()
                                }
                                .foregroundStyle(selectedSleepIndex == idx ? .white : ClearTheme.inkPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    selectedSleepIndex == idx ? ClearTheme.sleep : ClearTheme.cardSurface,
                                    in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .stroke(ClearTheme.cardBorder, lineWidth: selectedSleepIndex == idx ? 0 : 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let night = activeNight, night.totalAsleepMinutes >= 30 {
                sleepNightDetailCard(night)
            } else {
                ClearCard {
                    Text("所选日期暂无完整睡眠记录。佩戴 Apple Watch SE 2 开启「睡眠专注」入睡即可自动记录深睡、核心与 REM 阶段。")
                        .font(.system(size: 13))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .lineSpacing(3)
                }
            }

            sleepSevenDayTrendCard
        }
    }

    private func sleepNightDetailCard(_ night: SleepNightSummary) -> some View {
        ClearCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("总睡眠时长")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ClearTheme.inkSecondary)
                        Text(DateKeyFormatter.formatHoursMinutes(night.totalAsleepMinutes))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(ClearTheme.inkPrimary)
                            .monospacedDigit()
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("入睡 – 起床")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ClearTheme.inkSecondary)
                        Text("\(DateKeyFormatter.formatClock(night.bedtime)) – \(DateKeyFormatter.formatClock(night.wakeTime))")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(ClearTheme.inkPrimary)
                            .monospacedDigit()
                    }
                }

                if !night.segments.isEmpty {
                    Chart(night.segments) { seg in
                        BarMark(
                            xStart: .value("开始", seg.startDate),
                            xEnd: .value("结束", seg.endDate),
                            y: .value("阶段", seg.stage.shortName)
                        )
                        .foregroundStyle(ClearTheme.color(for: seg.stage))
                        .cornerRadius(4)
                    }
                    .chartYScale(domain: ["清醒", "REM", "核心", "深睡"])
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                            AxisValueLabel(format: Date.FormatStyle.dateTime.hour().minute())
                                .font(.system(size: 10))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { _ in
                            AxisValueLabel()
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                    }
                    .frame(height: 148)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    sleepMetricTile("深度睡眠", DateKeyFormatter.formatHoursMinutes(night.deepMinutes), "\(Int((night.deepRatio * 100).rounded()))%", ClearTheme.sleepDeep)
                    sleepMetricTile("核心睡眠", DateKeyFormatter.formatHoursMinutes(night.coreMinutes), "\(Int((night.coreRatio * 100).rounded()))%", ClearTheme.sleepCore)
                    sleepMetricTile("快速眼动 REM", DateKeyFormatter.formatHoursMinutes(night.remMinutes), "\(Int((night.remRatio * 100).rounded()))%", ClearTheme.sleepREM)
                    sleepMetricTile("睡眠效率", "\(Int(night.efficiencyPercent.rounded()))%", "清醒 \(Int(night.awakeMinutes.rounded())) 分钟", ClearTheme.sleepAwake)
                }
            }
        }
    }

    private func sleepMetricTile(_ title: String, _ value: String, _ detail: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ClearTheme.inkSecondary)
            }
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(ClearTheme.inkPrimary)
                .monospacedDigit()
            Text(detail)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ClearTheme.inkSecondary)
                .monospacedDigit()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ClearTheme.subtleSurface.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var sleepSevenDayTrendCard: some View {
        let seven = Array(store.sleeps.suffix(7))
        let targetHours = store.goals.sleepTargetHours
        return ClearCard {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeaderLabel(title: "近 7 晚时长趋势", trailing: String(format: "目标 %.1f 小时", targetHours))

                if seven.isEmpty {
                    Text("暂无趋势数据。")
                        .font(.system(size: 13))
                        .foregroundStyle(ClearTheme.inkSecondary)
                } else {
                    Chart {
                        ForEach(seven) { night in
                            BarMark(
                                x: .value("日期", DateKeyFormatter.formatShortDay(night.wakeDate)),
                                y: .value("小时", night.totalAsleepMinutes / 60.0)
                            )
                            .foregroundStyle(ClearTheme.sleep.gradient)
                            .cornerRadius(6)
                        }
                        RuleMark(y: .value("目标", targetHours))
                            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                            .foregroundStyle(ClearTheme.inkSecondary.opacity(0.6))
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                            AxisGridLine().foregroundStyle(ClearTheme.cardBorder)
                            AxisValueLabel()
                                .font(.system(size: 10))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                    }
                    .frame(height: 150)
                }
            }
        }
    }
}
