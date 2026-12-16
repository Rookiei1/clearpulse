import Foundation

public enum HealthAnalyticsEngine {

    // MARK: - Sleep Stage Normalization & Night Aggregation

    /// Builds a clean sleep summary for the target wake date (window: previous day 18:00 to wakeDate 18:00).
    /// Handles overlapping samples cleanly by giving higher priority to concrete sleep stages over `.inBed`.
    public static func buildSleepNight(
        from rawSegments: [SleepStageSegment],
        wakeDate: Date,
        calendar: Calendar = .current
    ) -> SleepNightSummary {
        let startOfWakeDay = calendar.startOfDay(for: wakeDate)
        let windowStart = calendar.date(byAdding: .hour, value: -6, to: startOfWakeDay) ?? startOfWakeDay.addingTimeInterval(-21600)
        let windowEnd = calendar.date(byAdding: .hour, value: 18, to: startOfWakeDay) ?? startOfWakeDay.addingTimeInterval(64800)

        // Clamp segments into the sleep-night window.
        let clipped: [SleepStageSegment] = rawSegments.compactMap { seg in
            let s = max(seg.startDate, windowStart)
            let e = min(seg.endDate, windowEnd)
            guard e > s else { return nil }
            return SleepStageSegment(stage: seg.stage, startDate: s, endDate: e)
        }

        let inBedOnly = clipped.filter { $0.stage == .inBed }
        let stageSamples = clipped.filter { $0.stage != .inBed }

        // Resolve overlaps among concrete stages via atomic timeline intervals.
        let resolvedStages = resolveOverlappingStages(stageSamples)
        let mergedInBed = mergeIntervals(inBedOnly.map { ($0.startDate, $0.endDate) })

        var deepMin = 0.0
        var coreMin = 0.0
        var remMin = 0.0
        var awakeMin = 0.0

        for seg in resolvedStages {
            let mins = seg.durationMinutes
            switch seg.stage {
            case .deep: deepMin += mins
            case .core: coreMin += mins
            case .rem: remMin += mins
            case .awake: awakeMin += mins
            case .inBed: break
            }
        }

        let totalAsleep = deepMin + coreMin + remMin
        let inBedFromSamples = mergedInBed.reduce(0.0) { $0 + $1.1.timeIntervalSince($1.0) / 60.0 }
        let inBedTotal = max(inBedFromSamples, totalAsleep + awakeMin)

        let asleepSegments = resolvedStages.filter { $0.stage.isAsleep }
        let bedtime = asleepSegments.map(\.startDate).min() ?? mergedInBed.map(\.0).min()
        let wakeTime = asleepSegments.map(\.endDate).max() ?? mergedInBed.map(\.1).max()

        return SleepNightSummary(
            wakeDate: startOfWakeDay,
            bedtime: bedtime,
            wakeTime: wakeTime,
            totalAsleepMinutes: totalAsleep,
            inBedMinutes: inBedTotal,
            deepMinutes: deepMin,
            coreMinutes: coreMin,
            remMinutes: remMin,
            awakeMinutes: awakeMin,
            segments: resolvedStages
        )
    }

    private static func stagePriority(_ stage: SleepStageKind) -> Int {
        switch stage {
        case .deep: return 4
        case .rem: return 3
        case .core: return 2
        case .awake: return 1
        case .inBed: return 0
        }
    }

    private static func resolveOverlappingStages(_ segments: [SleepStageSegment]) -> [SleepStageSegment] {
        guard !segments.isEmpty else { return [] }
        let points = Array(Set(segments.flatMap { [$0.startDate, $0.endDate] })).sorted()
        guard points.count >= 2 else { return [] }

        var output: [SleepStageSegment] = []
        for idx in 0..<(points.count - 1) {
            let a = points[idx]
            let b = points[idx + 1]
            guard b > a else { continue }
            let mid = a.addingTimeInterval(b.timeIntervalSince(a) * 0.5)
            let covering = segments.filter { $0.startDate <= mid && $0.endDate >= mid }
            guard let winner = covering.max(by: { stagePriority($0.stage) < stagePriority($1.stage) }) else {
                continue
            }
            if let last = output.last, last.stage == winner.stage, abs(last.endDate.timeIntervalSince(a)) < 1.0 {
                output[output.count - 1] = SleepStageSegment(stage: last.stage, startDate: last.startDate, endDate: b)
            } else {
                output.append(SleepStageSegment(stage: winner.stage, startDate: a, endDate: b))
            }
        }
        return output
    }

    private static func mergeIntervals(_ intervals: [(Date, Date)]) -> [(Date, Date)] {
        let sorted = intervals.filter { $0.1 > $0.0 }.sorted { $0.0 < $1.0 }
        guard !sorted.isEmpty else { return [] }
        var merged: [(Date, Date)] = [sorted[0]]
        for item in sorted.dropFirst() {
            let last = merged[merged.count - 1]
            if item.0 <= last.1 {
                merged[merged.count - 1] = (last.0, max(last.1, item.1))
            } else {
                merged.append(item)
            }
        }
        return merged
    }

    // MARK: - Heart Rate Zones (Z1 - Z5)

    public static func computeHeartRateZones(
        samples: [HeartRatePoint],
        estimatedMaxHR: Double = 190
    ) -> [HeartRateZoneBucket] {
        guard !samples.isEmpty else { return [] }
        let sorted = samples.sorted { $0.offsetSeconds < $1.offsetSeconds }
        let maxHR = max(140, estimatedMaxHR)
        let thresholds: [(Int, String, Double, Double)] = [
            (1, "热身恢复", 0.00, 0.60),
            (2, "轻松燃脂", 0.60, 0.70),
            (3, "有氧耐力", 0.70, 0.80),
            (4, "乳酸阈值", 0.80, 0.90),
            (5, "极限冲刺", 0.90, 2.00)
        ]

        var zoneSeconds = [Int: Double](uniqueKeysWithValues: (1...5).map { ($0, 0.0) })

        for i in sorted.indices {
            let point = sorted[i]
            let dt: Double
            if i + 1 < sorted.count {
                dt = min(120, max(1, sorted[i + 1].offsetSeconds - point.offsetSeconds))
            } else if i > 0 {
                dt = min(30, max(1, point.offsetSeconds - sorted[i - 1].offsetSeconds))
            } else {
                dt = 10
            }
            let ratio = point.bpm / maxHR
            let zone: Int
            if ratio < 0.60 { zone = 1 }
            else if ratio < 0.70 { zone = 2 }
            else if ratio < 0.80 { zone = 3 }
            else if ratio < 0.90 { zone = 4 }
            else { zone = 5 }
            zoneSeconds[zone, default: 0] += dt
        }

        let totalSec = max(1, zoneSeconds.values.reduce(0, +))
        return thresholds.map { z, title, low, high in
            let sec = zoneSeconds[z, default: 0]
            let lowBpm = Int((maxHR * low).rounded())
            let highBpm = Int((maxHR * min(high, 1.0)).rounded())
            let rangeText: String
            if z == 1 {
                rangeText = "< \(highBpm) bpm"
            } else if z == 5 {
                rangeText = "≥ \(lowBpm) bpm"
            } else {
                rangeText = "\(lowBpm)-\(highBpm) bpm"
            }
            return HeartRateZoneBucket(
                zone: z,
                title: title,
                rangeLabel: rangeText,
                minutes: sec / 60.0,
                ratio: sec / totalSec
            )
        }
    }

    // MARK: - 14-Day Personal Baseline

    public static func computeBaseline(
        activities: [DailyActivitySummary],
        sleeps: [SleepNightSummary],
        recoveries: [RecoveryMetrics]
    ) -> PersonalBaseline {
        let actWindow = Array(activities.suffix(14)).filter { $0.steps > 0 || $0.activeEnergyKcal > 0 || $0.exerciseMinutes > 0 }
        let sleepWindow = Array(sleeps.suffix(14)).filter { $0.totalAsleepMinutes >= 60 }
        let recWindow = Array(recoveries.suffix(14))

        let avgSteps = mean(actWindow.map { Double($0.steps) }) ?? 0
        let avgKcal = mean(actWindow.map(\.activeEnergyKcal)) ?? 0
        let avgEx = mean(actWindow.map(\.exerciseMinutes)) ?? 0
        let avgSleep = mean(sleepWindow.map(\.totalAsleepMinutes)) ?? 0
        let avgDeepRatio = mean(sleepWindow.map(\.deepRatio)) ?? 0
        let avgRHR = mean(recWindow.compactMap(\.restingHeartRate))
        let avgHRV = mean(recWindow.compactMap(\.hrvSDNN))

        let sampleDays = max(actWindow.count, sleepWindow.count, recWindow.count)
        return PersonalBaseline(
            averageSteps: avgSteps,
            averageActiveKcal: avgKcal,
            averageExerciseMinutes: avgEx,
            averageSleepMinutes: avgSleep,
            averageDeepRatio: avgDeepRatio,
            averageRestingHeartRate: avgRHR,
            averageHRV: avgHRV,
            sampleDays: sampleDays
        )
    }

    // MARK: - Comprehensive Analysis & Insights

    public static func analyze(
        todayActivity: DailyActivitySummary,
        recentActivities: [DailyActivitySummary],
        lastSleep: SleepNightSummary?,
        recentSleeps: [SleepNightSummary],
        todayRecovery: RecoveryMetrics?,
        recentRecoveries: [RecoveryMetrics],
        workouts: [WorkoutRecord],
        guidedSessions: [GuidedWorkoutSession],
        goals: UserGoals,
        latestCheckIn: WatchCheckIn?,
        rangeDays: Int = 7,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ReadinessReport {
        let baseline = computeBaseline(activities: recentActivities, sleeps: recentSleeps, recoveries: recentRecoveries)
        let targetSleepMin = max(240, goals.sleepTargetHours * 60.0)

        // 1. Sleep Subscore (0-100)
        var sleepSub: Int?
        if let sleep = lastSleep, sleep.totalAsleepMinutes >= 60 {
            let durationScore = min(1.0, sleep.totalAsleepMinutes / targetSleepMin) * 65.0
            let efficiencyScore = min(1.0, max(0.0, (sleep.efficiencyPercent - 70.0) / 22.0)) * 20.0
            let deepBonus = min(1.0, sleep.deepRatio / 0.20) * 15.0
            sleepSub = clampInt(durationScore + efficiencyScore + deepBonus, min: 25, max: 100)
        }

        // 2. Recovery Subscore (RHR + HRV vs Personal Baseline)
        var recoverySub: Int?
        if let rec = todayRecovery, (rec.restingHeartRate != nil || rec.hrvSDNN != nil) {
            var score = 78.0
            if let rhr = rec.restingHeartRate, let baseRHR = baseline.averageRestingHeartRate, baseRHR > 30 {
                // Lower RHR than baseline means fresher recovery; higher suggests fatigue.
                let delta = baseRHR - rhr
                score += max(-18, min(14, delta * 3.0))
            }
            if let hrv = rec.hrvSDNN, let baseHRV = baseline.averageHRV, baseHRV > 10 {
                let pctDelta = (hrv - baseHRV) / baseHRV
                score += max(-20, min(16, pctDelta * 55.0))
            }
            recoverySub = clampInt(score, min: 30, max: 100)
        }

        // 3. Training Load (Current 7d vs Previous 7d)
        let startToday = calendar.startOfDay(for: now)
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -6, to: startToday) ?? now.addingTimeInterval(-6 * 86400)
        let fourteenDaysAgo = calendar.date(byAdding: .day, value: -13, to: startToday) ?? now.addingTimeInterval(-13 * 86400)

        let thisWeekHK = workouts.filter { $0.startDate >= sevenDaysAgo }
        let prevWeekHK = workouts.filter { $0.startDate >= fourteenDaysAgo && $0.startDate < sevenDaysAgo }
        let thisWeekGuided = guidedSessions.filter { $0.startDate >= sevenDaysAgo }
        let prevWeekGuided = guidedSessions.filter { $0.startDate >= fourteenDaysAgo && $0.startDate < sevenDaysAgo }

        let weeklyExercise = recentActivities.filter { $0.date >= sevenDaysAgo }.reduce(0.0) { $0 + $1.exerciseMinutes }
            + thisWeekGuided.reduce(0.0) { $0 + $1.durationSeconds / 60.0 }
        let prevWeekExercise = recentActivities.filter { $0.date >= fourteenDaysAgo && $0.date < sevenDaysAgo }.reduce(0.0) { $0 + $1.exerciseMinutes }
            + prevWeekGuided.reduce(0.0) { $0 + $1.durationSeconds / 60.0 }
        let weeklyWorkoutCount = thisWeekHK.count + thisWeekGuided.count

        let loadSub: Int?
        let loadLabel: String
        if weeklyExercise > 0 || prevWeekExercise > 0 {
            let ratio = prevWeekExercise > 15 ? (weeklyExercise / prevWeekExercise) : 1.0
            if ratio > 1.35 {
                loadSub = 68
                loadLabel = "负荷偏高 · 注意恢复"
            } else if ratio >= 0.85 {
                loadSub = 88
                loadLabel = "负荷均衡 · 稳步提升"
            } else {
                loadSub = 82
                loadLabel = "恢复节奏 · 适合进阶"
            }
        } else {
            loadSub = nil
            loadLabel = "等待记录"
        }

        // 4. Composite Readiness Score (honest nil when insufficient signals)
        var weightedSum = 0.0
        var totalWeight = 0.0
        if let s = sleepSub { weightedSum += Double(s) * 0.45; totalWeight += 0.45 }
        if let r = recoverySub { weightedSum += Double(r) * 0.35; totalWeight += 0.35 }
        if let l = loadSub { weightedSum += Double(l) * 0.20; totalWeight += 0.20 }

        let finalScore: Int?
        if totalWeight >= 0.35 {
            var raw = weightedSum / totalWeight
            if let checkIn = latestCheckIn, calendar.isDateInToday(checkIn.timestamp) {
                raw += Double(checkIn.feeling.readinessAdjustment)
            }
            finalScore = clampInt(raw, min: 25, max: 99)
        } else {
            finalScore = nil
        }

        let level: ReadinessLevel
        let headline: String
        if let s = finalScore {
            if s >= 82 {
                level = .optimal
                headline = "恢复充足，今天适合安排中等至高强度训练或冲刺组数。"
            } else if s >= 68 {
                level = .steady
                headline = "身体节律平稳，按日常运动与俯卧撑/深蹲计划推进即可。"
            } else if s >= 54 {
                level = .moderate
                headline = "恢复略低于基线，建议以轻松有氧、核心或低容量训练为主。"
            } else {
                level = .low
                headline = "近期恢复承压，今晚提早入睡，白天以散步和拉伸为主。"
            }
        } else {
            level = .collecting
            headline = "佩戴 Apple Watch 记录运动与睡眠后，这里会自动生成你的个人节律分析。"
        }

        // 5. Sleep debt over recent 7 nights
        let recentSevenSleeps = recentSleeps.filter { $0.wakeDate >= sevenDaysAgo && $0.totalAsleepMinutes >= 60 }
        let debtMinutes = recentSevenSleeps.reduce(0.0) { partial, night in
            partial + max(0, targetSleepMin - night.totalAsleepMinutes)
        }
        let sleepDebtHours = (debtMinutes / 60.0 * 10).rounded() / 10.0

        // 6. Range workout distribution (HKWorkouts + GuidedSessions unified)
        let rangeStart = calendar.date(byAdding: .day, value: -(rangeDays - 1), to: startToday) ?? sevenDaysAgo
        let rangeHK = workouts.filter { $0.startDate >= rangeStart }
        let rangeGuided = guidedSessions.filter { $0.startDate >= rangeStart }

        var buckets: [String: (symbol: String, count: Int, minutes: Double)] = [:]
        for w in rangeHK {
            let key = w.kind.displayName
            let cur = buckets[key] ?? (w.kind.symbolName, 0, 0)
            buckets[key] = (cur.symbol, cur.count + 1, cur.minutes + w.durationMinutes)
        }
        for g in rangeGuided {
            let key = g.mode.displayName
            let cur = buckets[key] ?? (g.mode.symbolName, 0, 0)
            buckets[key] = (cur.symbol, cur.count + 1, cur.minutes + g.durationSeconds / 60.0)
        }
        let totalRangeMin = max(1, buckets.values.reduce(0.0) { $0 + $1.minutes })
        let distribution = buckets
            .map { key, val in
                WorkoutDistributionItem(
                    label: key,
                    symbolName: val.symbol,
                    count: val.count,
                    minutes: val.minutes,
                    ratio: val.minutes / totalRangeMin
                )
            }
            .sorted { $0.minutes > $1.minutes }

        // 7. Featured Guided Modes stats (Push-ups & Squats always present, plus any active modes)
        let featuredModes: [ExerciseMode] = [.pushUps, .squats]
        let extraActiveModes = Array(Set(rangeGuided.map(\.mode)).subtracting(featuredModes))
            .sorted { $0.displayName < $1.displayName }
        let featuredStats: [ModeVolumeStat] = (featuredModes + extraActiveModes).map { mode in
            let matches = rangeGuided.filter { $0.mode == mode }
            let allTimeMatches = guidedSessions.filter { $0.mode == mode }
            return ModeVolumeStat(
                mode: mode,
                sessionsCount: matches.count,
                totalReps: matches.reduce(0) { $0 + $1.totalReps },
                totalSets: matches.reduce(0) { $0 + $1.totalSets },
                bestSetReps: allTimeMatches.map(\.bestSetReps).max() ?? 0,
                totalMinutes: matches.reduce(0.0) { $0 + $1.durationSeconds / 60.0 }
            )
        }

        // 8. Build up to 3 concise, calm insights
        let insights = buildConciseInsights(
            todayActivity: todayActivity,
            lastSleep: lastSleep,
            recentSleeps: recentSevenSleeps,
            todayRecovery: todayRecovery,
            baseline: baseline,
            sleepDebtHours: sleepDebtHours,
            weeklyExercise: weeklyExercise,
            prevWeekExercise: prevWeekExercise,
            featuredStats: featuredStats,
            goals: goals
        )

        return ReadinessReport(
            score: finalScore,
            level: level,
            headline: headline,
            sleepSubScore: sleepSub,
            recoverySubScore: recoverySub,
            loadSubScore: loadSub,
            sleepDebtHours: sleepDebtHours,
            weeklyExerciseMinutes: weeklyExercise,
            previousWeekExerciseMinutes: prevWeekExercise,
            weeklyWorkoutCount: weeklyWorkoutCount,
            loadStatusLabel: loadLabel,
            baseline: baseline,
            insights: insights,
            workoutDistribution: distribution,
            featuredModeStats: featuredStats
        )
    }

    private static func buildConciseInsights(
        todayActivity: DailyActivitySummary,
        lastSleep: SleepNightSummary?,
        recentSleeps: [SleepNightSummary],
        todayRecovery: RecoveryMetrics?,
        baseline: PersonalBaseline,
        sleepDebtHours: Double,
        weeklyExercise: Double,
        prevWeekExercise: Double,
        featuredStats: [ModeVolumeStat],
        goals: UserGoals
    ) -> [DailyInsight] {
        var result: [DailyInsight] = []

        // Insight 1: Sleep & sleep debt
        if let sleep = lastSleep, sleep.totalAsleepMinutes >= 60 {
            let deepPct = Int((sleep.deepRatio * 100).rounded())
            if sleepDebtHours >= 1.5 {
                result.append(DailyInsight(
                    id: "sleep-debt",
                    title: "睡眠债提醒",
                    detail: "近 7 晚累计少睡 \(String(format: "%.1f", sleepDebtHours)) 小时；昨晚深睡占比 \(deepPct)%，建议今晚提早 30 分钟休息。",
                    tone: .sleep
                ))
            } else {
                result.append(DailyInsight(
                    id: "sleep-quality",
                    title: "睡眠结构稳定",
                    detail: "昨晚睡足 \(DateKeyFormatter.formatHoursMinutes(sleep.totalAsleepMinutes))，效率 \(Int(sleep.efficiencyPercent.rounded()))%，深睡占比 \(deepPct)%。",
                    tone: .sleep
                ))
            }
        }

        // Insight 2: Recovery vs personal baseline
        if let rec = todayRecovery, let rhr = rec.restingHeartRate, let baseRHR = baseline.averageRestingHeartRate {
            let diff = Int((rhr - baseRHR).rounded())
            if diff <= -1 {
                result.append(DailyInsight(
                    id: "recovery-good",
                    title: "静息心率低于基线",
                    detail: "当前静息心率 \(Int(rhr.rounded())) bpm，较 14 天基线低 \(abs(diff)) bpm，心血管恢复状态良好。",
                    tone: .recovery
                ))
            } else if diff >= 3 {
                result.append(DailyInsight(
                    id: "recovery-high",
                    title: "静息心率略偏高",
                    detail: "当前静息心率 \(Int(rhr.rounded())) bpm，较个人基线高 \(diff) bpm，今天训练留意心率区间与补水。",
                    tone: .caution
                ))
            } else if let hrv = rec.hrvSDNN, let baseHRV = baseline.averageHRV {
                let hrvDiff = Int((hrv - baseHRV).rounded())
                let sign = hrvDiff >= 0 ? "高" : "低"
                result.append(DailyInsight(
                    id: "hrv-steady",
                    title: "心率变异性平稳",
                    detail: "最新 HRV 为 \(Int(hrv.rounded())) ms，较个人 14 天基线\(sign) \(abs(hrvDiff)) ms，自主神经节律稳定。",
                    tone: .recovery
                ))
            }
        }

        // Insight 3: Bodyweight strength (Push-ups / Squats) or weekly load trend
        let push = featuredStats.first(where: { $0.mode == .pushUps })
        let squat = featuredStats.first(where: { $0.mode == .squats })
        if let p = push, let s = squat, (p.totalReps > 0 || s.totalReps > 0) {
            result.append(DailyInsight(
                id: "strength-volume",
                title: "专项动作累积",
                detail: "本周期已完成俯卧撑 \(p.totalReps) 次（最佳单组 \(p.bestSetReps) 次）、深蹲 \(s.totalReps) 次（最佳单组 \(s.bestSetReps) 次）。",
                tone: .activity
            ))
        } else if weeklyExercise > 0 {
            let delta = Int((weeklyExercise - prevWeekExercise).rounded())
            let trendText = delta >= 0 ? "较上周增加 \(delta) 分钟" : "较上周减少 \(abs(delta)) 分钟"
            result.append(DailyInsight(
                id: "load-trend",
                title: "本周运动节奏",
                detail: "近 7 天累计锻炼 \(Int(weeklyExercise.rounded())) 分钟，\(trendText)，今日步数已完成目标的 \(Int(min(100, Double(todayActivity.steps) / Double(max(1, goals.dailySteps)) * 100)))%。",
                tone: .activity
            ))
        }

        if result.isEmpty {
            result.append(DailyInsight(
                id: "getting-started",
                title: "保持轻盈节奏",
                detail: "授权 Apple Health 或用手表完成第一组俯卧撑 / 深蹲后，这里会呈现你的个性化趋势结论。",
                tone: .activity
            ))
        }

        return Array(result.prefix(3))
    }

    // MARK: - Helpers

    private static func mean(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private static func clampInt(_ value: Double, min lower: Int, max upper: Int) -> Int {
        max(lower, min(upper, Int(value.rounded())))
    }
}
