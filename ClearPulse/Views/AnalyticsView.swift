import Charts
import SwiftUI

struct AnalyticsView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerRow
                    insightsCard
                    featuredStrengthCard
                    sleepTrendCard
                    loadAndDistributionCard
                    personalBaselineCard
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

    private var headerRow: some View {
        HStack(alignment: .center) {
            Text("分析")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(ClearTheme.inkPrimary)
            Spacer()
            HStack(spacing: 4) {
                rangeButton(days: 7, label: "7 天")
                rangeButton(days: 30, label: "30 天")
            }
            .padding(3)
            .background(ClearTheme.cardSurface, in: Capsule())
            .overlay(Capsule().stroke(ClearTheme.cardBorder, lineWidth: 1))
        }
    }

    private func rangeButton(days: Int, label: String) -> some View {
        Button {
            store.analyticsRangeDays = days
        } label: {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(store.analyticsRangeDays == days ? .white : ClearTheme.inkSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    store.analyticsRangeDays == days ? ClearTheme.activity : Color.clear,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Core Insights (Max 3 calm cards)

    private var insightsCard: some View {
        let rep = store.report
        return ClearCard {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeaderLabel(title: "核心洞察", trailing: "基于个人 14 天基线")

                VStack(spacing: 12) {
                    ForEach(rep.insights) { insight in
                        HStack(alignment: .top, spacing: 12) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(ClearTheme.color(for: insight.tone))
                                .frame(width: 3.5)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(insight.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(ClearTheme.inkPrimary)
                                Text(insight.detail)
                                    .font(.system(size: 13))
                                    .foregroundStyle(ClearTheme.inkSecondary)
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(ClearTheme.subtleSurface.opacity(0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - Push-ups & Squats Progress

    private var featuredStrengthCard: some View {
        let stats = store.report.featuredModeStats.prefix(2)
        return ClearCard {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeaderLabel(title: "俯卧撑 & 深蹲累计", trailing: "近 \(store.analyticsRangeDays) 天")

                HStack(spacing: 12) {
                    ForEach(Array(stats)) { stat in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: stat.mode.symbolName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(stat.mode == .pushUps ? ClearTheme.activity : ClearTheme.sleep)
                                Text(stat.mode.displayName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(ClearTheme.inkPrimary)
                            }
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text("\(stat.totalReps)")
                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                                    .foregroundStyle(ClearTheme.inkPrimary)
                                    .monospacedDigit()
                                Text("次")
                                    .font(.system(size: 12))
                                    .foregroundStyle(ClearTheme.inkSecondary)
                            }
                            Text("\(stat.totalSets) 组 · 单组最佳 \(stat.bestSetReps) 次")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(ClearTheme.inkSecondary)
                                .monospacedDigit()
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ClearTheme.subtleSurface.opacity(0.72), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - Sleep & Recovery Trend

    private var sleepTrendCard: some View {
        let windowSleeps = Array(store.sleeps.suffix(store.analyticsRangeDays))
        let rep = store.report

        return ClearCard {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeaderLabel(
                    title: "睡眠趋势",
                    trailing: rep.sleepDebtHours > 0 ? String(format: "7天睡眠债 %.1f 小时", rep.sleepDebtHours) : "睡眠充沛"
                )

                if windowSleeps.isEmpty {
                    Text("积累睡眠数据后将展示连续曲线。")
                        .font(.system(size: 13))
                        .foregroundStyle(ClearTheme.inkSecondary)
                } else {
                    Chart {
                        ForEach(windowSleeps) { night in
                            LineMark(
                                x: .value("日期", night.wakeDate),
                                y: .value("小时", night.totalAsleepMinutes / 60.0)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(ClearTheme.sleep)
                            .lineStyle(StrokeStyle(lineWidth: 2.2))

                            AreaMark(
                                x: .value("日期", night.wakeDate),
                                y: .value("小时", night.totalAsleepMinutes / 60.0)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [ClearTheme.sleep.opacity(0.20), ClearTheme.sleep.opacity(0.01)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }
                        RuleMark(y: .value("目标", store.goals.sleepTargetHours))
                            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                            .foregroundStyle(ClearTheme.inkSecondary.opacity(0.55))
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                            AxisGridLine().foregroundStyle(ClearTheme.cardBorder)
                            AxisValueLabel()
                                .font(.system(size: 10))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                    }
                    .frame(height: 155)
                }
            }
        }
    }

    // MARK: - Training Load & Workout Distribution

    private var loadAndDistributionCard: some View {
        let rep = store.report
        let delta = Int((rep.weeklyExerciseMinutes - rep.previousWeekExerciseMinutes).rounded())
        let deltaStr = delta >= 0 ? "+\(delta) 分钟" : "\(delta) 分钟"

        return ClearCard {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeaderLabel(title: "训练负荷与分布", trailing: rep.loadStatusLabel)

                HStack(spacing: 12) {
                    loadStatTile("近 7 天锻炼", "\(Int(rep.weeklyExerciseMinutes.rounded())) 分钟", "较上周 \(deltaStr)")
                    loadStatTile("训练次数", "\(rep.weeklyWorkoutCount) 次", "手表 + 专项记录")
                }

                if !rep.workoutDistribution.isEmpty {
                    VStack(spacing: 10) {
                        ForEach(rep.workoutDistribution.prefix(5)) { item in
                            VStack(spacing: 5) {
                                HStack {
                                    Image(systemName: item.symbolName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(ClearTheme.activity)
                                    Text(item.label)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(ClearTheme.inkPrimary)
                                    Spacer()
                                    Text("\(item.count) 次 · \(Int(item.minutes.rounded())) 分钟")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(ClearTheme.inkSecondary)
                                        .monospacedDigit()
                                }
                                ClearProgressBar(progress: item.ratio, tint: ClearTheme.activity, height: 6)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    private func loadStatTile(_ title: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ClearTheme.inkSecondary)
            Text(value)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundStyle(ClearTheme.inkPrimary)
                .monospacedDigit()
            Text(sub)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ClearTheme.activity)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ClearTheme.subtleSurface.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - 14-Day Personal Baseline

    private var personalBaselineCard: some View {
        let b = store.report.baseline
        return ClearCard {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeaderLabel(title: "14 天个人基线", trailing: b.sampleDays > 0 ? "样本 \(b.sampleDays) 天" : "等待积累")

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    baselineCell("均日步数", b.averageSteps > 0 ? "\(Int(b.averageSteps.rounded()).formatted())" : "—")
                    baselineCell("均晚睡眠", b.averageSleepMinutes > 0 ? DateKeyFormatter.formatShortHoursMinutes(b.averageSleepMinutes) : "—")
                    baselineCell("静息心率", b.averageRestingHeartRate.map { "\(Int($0.rounded())) bpm" } ?? "—")
                    baselineCell("HRV 基线", b.averageHRV.map { "\(Int($0.rounded())) ms" } ?? "—")
                }
            }
        }
    }

    private func baselineCell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ClearTheme.inkSecondary)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(ClearTheme.inkPrimary)
                .monospacedDigit()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ClearTheme.subtleSurface.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
