import Charts
import SwiftUI

struct WorkoutDetailView: View {
    let workout: WorkoutRecord
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                headerCard
                metricsGridCard
                if !workout.heartRateSeries.isEmpty {
                    heartRateChartCard
                }
                if !workout.heartRateZones.isEmpty {
                    heartRateZonesCard
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(ClearTheme.canvas.ignoresSafeArea())
        .navigationTitle(workout.kind.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") { dismiss() }
                    .fontWeight(.semibold)
            }
        }
    }

    private var headerCard: some View {
        ClearCard {
            HStack(spacing: 14) {
                Image(systemName: workout.kind.symbolName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(ClearTheme.activity)
                    .frame(width: 48, height: 48)
                    .background(ClearTheme.activity.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(workout.kind.displayName)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(ClearTheme.inkPrimary)
                    Text("\(DateKeyFormatter.formatShortDay(workout.startDate)) \(DateKeyFormatter.formatClock(workout.startDate)) – \(DateKeyFormatter.formatClock(workout.endDate)) · \(workout.sourceName)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .monospacedDigit()
                }
                Spacer()
            }
        }
    }

    private var metricsGridCard: some View {
        ClearCard {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                detailCell(title: "总时长", value: DateKeyFormatter.formatDurationSeconds(workout.durationSeconds), tint: ClearTheme.inkPrimary)
                detailCell(title: "活动消耗", value: "\(Int(workout.activeEnergyKcal.rounded())) 千卡", tint: ClearTheme.heart)

                if let km = workout.distanceKm {
                    detailCell(title: "总距离", value: String(format: "%.2f 公里", km), tint: ClearTheme.activity)
                }
                if let pace = workout.formattedPace {
                    detailCell(title: "平均配速", value: pace, tint: ClearTheme.activity)
                }
                if let avg = workout.averageHeartRate {
                    detailCell(title: "平均心率", value: "\(Int(avg.rounded())) bpm", tint: ClearTheme.heart)
                }
                if let maxHR = workout.maxHeartRate {
                    detailCell(title: "最高心率", value: "\(Int(maxHR.rounded())) bpm", tint: ClearTheme.heart)
                }
                if let elev = workout.elevationGainMeters, elev > 1 {
                    detailCell(title: "累计爬升", value: "\(Int(elev.rounded())) 米", tint: ClearTheme.sleep)
                }
            }
        }
    }

    private func detailCell(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ClearTheme.inkSecondary)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .monospacedDigit()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ClearTheme.subtleSurface.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var heartRateChartCard: some View {
        ClearCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeaderLabel(
                    title: "心率曲线",
                    trailing: workout.minHeartRate.flatMap { mn in
                        workout.maxHeartRate.map { mx in "\(Int(mn.rounded())) – \(Int(mx.rounded())) bpm" }
                    }
                )
                Chart(workout.heartRateSeries) { point in
                    LineMark(
                        x: .value("分钟", point.offsetSeconds / 60.0),
                        y: .value("心率", point.bpm)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(ClearTheme.heart)
                    .lineStyle(StrokeStyle(lineWidth: 2.2))

                    AreaMark(
                        x: .value("分钟", point.offsetSeconds / 60.0),
                        y: .value("心率", point.bpm)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [ClearTheme.heart.opacity(0.22), ClearTheme.heart.opacity(0.01)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxisLabel("分钟", alignment: .trailing)
                .frame(height: 165)
            }
        }
    }

    private var heartRateZonesCard: some View {
        ClearCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeaderLabel(title: "心率区间分布")
                ForEach(workout.heartRateZones) { bucket in
                    VStack(spacing: 5) {
                        HStack {
                            Text("Z\(bucket.zone) \(bucket.title)")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Text(bucket.rangeLabel)
                                .font(.system(size: 11))
                                .foregroundStyle(ClearTheme.inkSecondary)
                            Spacer()
                            Text(String(format: "%.1f 分钟 · %d%%", bucket.minutes, Int((bucket.ratio * 100).rounded())))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(ClearTheme.inkSecondary)
                                .monospacedDigit()
                        }
                        ClearProgressBar(progress: bucket.ratio, tint: ClearTheme.color(for: bucket.zone), height: 6)
                    }
                }
            }
        }
    }
}

// MARK: - Guided Exercise Session Detail (Push-ups, Squats, etc.)

struct GuidedSessionDetailView: View {
    let session: GuidedWorkoutSession
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ClearCard {
                    HStack(spacing: 14) {
                        Image(systemName: session.mode.symbolName)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(ClearTheme.sleep)
                            .frame(width: 48, height: 48)
                            .background(ClearTheme.sleep.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(session.mode.displayName)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Text("\(DateKeyFormatter.formatShortDay(session.startDate)) \(DateKeyFormatter.formatClock(session.startDate)) · 来源：\(session.sourceDevice.rawValue)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                        Spacer()
                    }
                }

                ClearCard {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        if session.mode.trackingStyle == .reps {
                            statBox("总次数", "\(session.totalReps) 次", ClearTheme.activity)
                            statBox("最佳单组", "\(session.bestSetReps) 次", ClearTheme.sleep)
                        } else {
                            statBox("有效时长", DateKeyFormatter.formatDurationSeconds(session.totalSetDurationSeconds), ClearTheme.activity)
                            statBox("最长单组", DateKeyFormatter.formatDurationSeconds(session.sets.map(\.durationSeconds).max() ?? 0), ClearTheme.sleep)
                        }
                        statBox("总用时", DateKeyFormatter.formatDurationSeconds(session.durationSeconds), ClearTheme.inkPrimary)
                        statBox("活动消耗", "\(Int(session.estimatedKcal.rounded())) 千卡", ClearTheme.heart)
                        if let avgHR = session.averageHeartRate {
                            statBox("平均心率", "\(Int(avgHR.rounded())) bpm", ClearTheme.heart)
                        }
                        if let rpm = session.repsPerMinute {
                            statBox("平均节奏", "\(Int(rpm.rounded())) 次/分", ClearTheme.activity)
                        } else if let maxHR = session.maxHeartRate {
                            statBox("最高心率", "\(Int(maxHR.rounded())) bpm", ClearTheme.heart)
                        }
                    }
                }

                if !session.heartRateSeries.isEmpty {
                    ClearCard {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderLabel(
                                title: "训练心率曲线",
                                trailing: session.maxHeartRate.map { "峰值 \(Int($0.rounded())) bpm" }
                            )
                            Chart(session.heartRateSeries) { point in
                                LineMark(
                                    x: .value("分钟", point.offsetSeconds / 60.0),
                                    y: .value("心率", point.bpm)
                                )
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(ClearTheme.heart)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                            }
                            .chartYScale(domain: .automatic(includesZero: false))
                            .frame(height: 130)
                        }
                    }
                }

                if !session.sets.isEmpty {
                    ClearCard {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeaderLabel(title: "逐组表现")

                            Chart(session.sets) { set in
                                BarMark(
                                    x: .value("组", "第\(set.setNumber)组"),
                                    y: .value(
                                        session.mode.trackingStyle == .reps ? "次数" : "秒",
                                        session.mode.trackingStyle == .reps ? Double(set.reps) : set.durationSeconds
                                    )
                                )
                                .foregroundStyle(ClearTheme.sleep.gradient)
                                .cornerRadius(6)
                            }
                            .frame(height: 140)

                            VStack(spacing: 8) {
                                ForEach(session.sets) { set in
                                    HStack {
                                        Text("第 \(set.setNumber) 组")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(ClearTheme.inkPrimary)
                                        if let kg = set.weightKg, kg > 0 {
                                            Text(String(format: "负重 %.1f kg", kg))
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(ClearTheme.activity)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(ClearTheme.activity.opacity(0.11), in: Capsule())
                                        }
                                        Spacer()
                                        if session.mode.trackingStyle == .reps {
                                            Text("\(set.reps) 次")
                                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                                .foregroundStyle(ClearTheme.inkPrimary)
                                                .monospacedDigit()
                                        } else {
                                            Text(DateKeyFormatter.formatDurationSeconds(set.durationSeconds))
                                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                                .foregroundStyle(ClearTheme.inkPrimary)
                                                .monospacedDigit()
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }
                }

                Button(role: .destructive) {
                    store.deleteGuidedSession(id: session.id)
                    dismiss()
                } label: {
                    Text("删除这条训练记录")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ClearTheme.heart)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(ClearTheme.heart.opacity(0.10), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(ClearTheme.canvas.ignoresSafeArea())
        .navigationTitle(session.mode.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") { dismiss() }
                    .fontWeight(.semibold)
            }
        }
    }

    private func statBox(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ClearTheme.inkSecondary)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .monospacedDigit()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ClearTheme.subtleSurface.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
