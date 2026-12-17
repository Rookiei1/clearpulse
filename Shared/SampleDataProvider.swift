import Foundation

public struct SampleDataset: Sendable {
    public let activities: [DailyActivitySummary]
    public let sleeps: [SleepNightSummary]
    public let recoveries: [RecoveryMetrics]
    public let workouts: [WorkoutRecord]
    public let guidedSessions: [GuidedWorkoutSession]
    public let checkIns: [WatchCheckIn]
    public let waterCupsToday: Int
}

public enum SampleDataProvider {
    /// Generates a coherent, realistic 30-day dataset for UI preview, demo toggle, and automated simulator screenshots.
    public static func makeDataset(referenceDate: Date = Date(), calendar: Calendar = .current) -> SampleDataset {
        let today = calendar.startOfDay(for: referenceDate)

        var activities: [DailyActivitySummary] = []
        var sleeps: [SleepNightSummary] = []
        var recoveries: [RecoveryMetrics] = []
        var workouts: [WorkoutRecord] = []
        var guidedSessions: [GuidedWorkoutSession] = []

        for offset in stride(from: -29, through: 0, by: 1) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let seed = abs(offset * 17 + 23)
            let isToday = (offset == 0)
            let isActiveDay = (seed % 3 != 0) || isToday

            let steps = isToday ? 8640 : (isActiveDay ? 7800 + (seed % 7) * 620 : 4900 + (seed % 5) * 410)
            let activeKcal = isToday ? 512 : Double(isActiveDay ? 430 + (seed % 6) * 48 : 260 + (seed % 4) * 35)
            let exMin = isToday ? 42 : Double(isActiveDay ? 32 + (seed % 5) * 9 : 14 + (seed % 3) * 5)
            let standMin = isToday ? 660 : Double(540 + (seed % 5) * 35)
            let distKm = Double(steps) * 0.00074
            let flights = isToday ? 9 : 4 + (seed % 8)

            activities.append(DailyActivitySummary(
                date: day,
                steps: steps,
                activeEnergyKcal: activeKcal,
                basalEnergyKcal: 1580,
                exerciseMinutes: exMin,
                standMinutes: standMin,
                distanceKm: (distKm * 100).rounded() / 100,
                flightsClimbed: flights
            ))

            // Build realistic multi-stage sleep night
            let sleepStartHour = isToday ? 23 : (22 + (seed % 2))
            let sleepStartMin = isToday ? 12 : ((seed * 13) % 50)
            let prevDay = calendar.date(byAdding: .day, value: -1, to: day) ?? day
            let bedtime = calendar.date(bySettingHour: sleepStartHour, minute: sleepStartMin, second: 0, of: prevDay) ?? day.addingTimeInterval(-28800)
            let totalDurationMin: Double = isToday ? 468 : Double(405 + (seed % 6) * 18) // ~7h48m last night
            let segments = makeSleepSegments(bedtime: bedtime, totalMinutes: totalDurationMin, seed: seed)
            sleeps.append(HealthAnalyticsEngine.buildSleepNight(from: segments, wakeDate: day, calendar: calendar))

            // Recovery vitals
            let rhr = isToday ? 56.0 : Double(57 + (seed % 5) - 1)
            let hrv = isToday ? 64.0 : Double(52 + (seed % 9) * 2)
            let latestHRTime = calendar.date(bySettingHour: 18, minute: 20, second: 0, of: day) ?? referenceDate
            recoveries.append(RecoveryMetrics(
                date: day,
                restingHeartRate: rhr,
                hrvSDNN: hrv,
                walkingHeartRateAverage: 92 + Double(seed % 6),
                vo2Max: 46.8 + Double(30 + offset) * 0.03,
                respiratoryRate: 14.2 + Double(seed % 4) * 0.2,
                latestHeartRate: isToday ? 68 : Double(65 + seed % 10),
                latestHeartRateDate: isToday ? min(referenceDate, latestHRTime) : latestHRTime
            ))

            // HealthKit workouts across recent days
            if offset == 0 {
                workouts.append(makeSampleWorkout(
                    kind: .running,
                    day: day,
                    hour: 7,
                    minute: 25,
                    durationMinutes: 34,
                    kcal: 342,
                    distanceKm: 5.42,
                    elevation: 38,
                    baseHR: 148,
                    peakHR: 171
                ))
            } else if offset == -2 {
                workouts.append(makeSampleWorkout(
                    kind: .badminton,
                    day: day,
                    hour: 19,
                    minute: 30,
                    durationMinutes: 52,
                    kcal: 418,
                    distanceKm: nil,
                    elevation: nil,
                    baseHR: 139,
                    peakHR: 168
                ))
            } else if offset == -4 {
                workouts.append(makeSampleWorkout(
                    kind: .cycling,
                    day: day,
                    hour: 17,
                    minute: 15,
                    durationMinutes: 46,
                    kcal: 386,
                    distanceKm: 15.8,
                    elevation: 112,
                    baseHR: 136,
                    peakHR: 162
                ))
            } else if offset == -6 {
                workouts.append(makeSampleWorkout(
                    kind: .running,
                    day: day,
                    hour: 7,
                    minute: 40,
                    durationMinutes: 29,
                    kcal: 295,
                    distanceKm: 4.85,
                    elevation: 24,
                    baseHR: 145,
                    peakHR: 166
                ))
            } else if offset == -9 {
                workouts.append(makeSampleWorkout(
                    kind: .swimming,
                    day: day,
                    hour: 20,
                    minute: 0,
                    durationMinutes: 35,
                    kcal: 320,
                    distanceKm: 1.2,
                    elevation: nil,
                    baseHR: 132,
                    peakHR: 154
                ))
            }

            // Guided Push-up & Squat sessions
            if offset == 0 {
                guidedSessions.append(makeSampleGuided(
                    mode: .pushUps,
                    day: day,
                    hour: 12,
                    minute: 15,
                    repList: [22, 20, 20, 18],
                    weightKg: nil,
                    source: .appleWatch
                ))
                guidedSessions.append(makeSampleGuided(
                    mode: .squats,
                    day: day,
                    hour: 18,
                    minute: 10,
                    repList: [25, 25, 22],
                    weightKg: nil,
                    source: .appleWatch
                ))
            } else if offset == -1 {
                guidedSessions.append(makeSampleGuided(
                    mode: .squats,
                    day: day,
                    hour: 20,
                    minute: 15,
                    repList: [20, 20, 20, 20],
                    weightKg: 10,
                    source: .appleWatch
                ))
            } else if offset == -3 {
                guidedSessions.append(makeSampleGuided(
                    mode: .pushUps,
                    day: day,
                    hour: 18,
                    minute: 45,
                    repList: [20, 18, 18, 16],
                    weightKg: nil,
                    source: .iPhone
                ))
            } else if offset == -5 {
                guidedSessions.append(makeSampleGuided(
                    mode: .plank,
                    day: day,
                    hour: 21,
                    minute: 10,
                    repList: [60, 60, 50],
                    weightKg: nil,
                    source: .appleWatch,
                    isDurationSecondsPerSet: true
                ))
                guidedSessions.append(makeSampleGuided(
                    mode: .pushUps,
                    day: day,
                    hour: 21,
                    minute: 25,
                    repList: [18, 18, 16],
                    weightKg: nil,
                    source: .appleWatch
                ))
            }
        }

        let checkIns = [
            WatchCheckIn(
                feeling: .energized,
                timestamp: calendar.date(bySettingHour: 8, minute: 30, second: 0, of: today) ?? referenceDate,
                source: .appleWatch
            )
        ]

        return SampleDataset(
            activities: activities,
            sleeps: sleeps,
            recoveries: recoveries,
            workouts: workouts.sorted { $0.startDate > $1.startDate },
            guidedSessions: guidedSessions.sorted { $0.startDate > $1.startDate },
            checkIns: checkIns,
            waterCupsToday: 5
        )
    }

    private static func makeSleepSegments(bedtime: Date, totalMinutes: Double, seed: Int) -> [SleepStageSegment] {
        // 4 realistic ~90-115 min sleep cycles: Core -> Deep -> Core -> REM -> brief Awake
        let pattern: [(SleepStageKind, Double)] = [
            (.core, 0.08),
            (.deep, 0.12),
            (.core, 0.10),
            (.rem, 0.06),
            (.awake, 0.015),
            (.core, 0.11),
            (.deep, 0.09),
            (.core, 0.11),
            (.rem, 0.085),
            (.awake, 0.015),
            (.core, 0.10),
            (.rem, 0.085),
            (.core, 0.03)
        ]
        var cursor = bedtime
        var segments: [SleepStageSegment] = [
            SleepStageSegment(stage: .inBed, startDate: bedtime.addingTimeInterval(-480), endDate: bedtime.addingTimeInterval(totalMinutes * 60 + 360))
        ]
        for (idx, item) in pattern.enumerated() {
            let jitter = 1.0 + Double(((seed + idx * 5) % 7) - 3) * 0.03
            let sec = max(180, totalMinutes * 60 * item.1 * jitter)
            let next = cursor.addingTimeInterval(sec)
            segments.append(SleepStageSegment(stage: item.0, startDate: cursor, endDate: next))
            cursor = next
        }
        return segments
    }

    private static func makeSampleWorkout(
        kind: WorkoutKind,
        day: Date,
        hour: Int,
        minute: Int,
        durationMinutes: Double,
        kcal: Double,
        distanceKm: Double?,
        elevation: Double?,
        baseHR: Double,
        peakHR: Double
    ) -> WorkoutRecord {
        let start = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        let durSec = durationMinutes * 60
        let end = start.addingTimeInterval(durSec)

        var points: [HeartRatePoint] = []
        let steps = 42
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let warmup = min(1.0, t / 0.18)
            let cooldown = t > 0.88 ? max(0.75, 1.0 - (t - 0.88) * 1.8) : 1.0
            let wave = sin(t * .pi * 5.0) * 7.5 + cos(t * .pi * 2.0) * 5.0
            let bpm = min(peakHR, max(98, (108 + (baseHR - 108) * warmup + wave) * cooldown))
            points.append(HeartRatePoint(offsetSeconds: t * durSec, bpm: bpm.rounded()))
        }
        let bpms = points.map(\.bpm)
        let avg = bpms.reduce(0, +) / Double(bpms.count)
        let zones = HealthAnalyticsEngine.computeHeartRateZones(samples: points)

        return WorkoutRecord(
            kind: kind,
            startDate: start,
            endDate: end,
            durationSeconds: durSec,
            activeEnergyKcal: kcal,
            distanceKm: distanceKm,
            elevationGainMeters: elevation,
            isIndoor: kind == .badminton || kind == .swimming,
            averageHeartRate: avg.rounded(),
            maxHeartRate: bpms.max(),
            minHeartRate: bpms.min(),
            heartRateSeries: points,
            heartRateZones: zones,
            sourceName: "Apple Watch SE"
        )
    }

    private static func makeSampleGuided(
        mode: ExerciseMode,
        day: Date,
        hour: Int,
        minute: Int,
        repList: [Int],
        weightKg: Double?,
        source: WorkoutSourceDevice,
        isDurationSecondsPerSet: Bool = false
    ) -> GuidedWorkoutSession {
        let start = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        var cursor = start
        var sets: [ExerciseSetRecord] = []
        for (i, val) in repList.enumerated() {
            let setDur = isDurationSecondsPerSet ? Double(val) : Double(max(25, val * 2))
            cursor = cursor.addingTimeInterval(setDur)
            sets.append(ExerciseSetRecord(
                setNumber: i + 1,
                reps: isDurationSecondsPerSet ? 0 : val,
                durationSeconds: setDur,
                weightKg: weightKg,
                completedAt: cursor
            ))
            cursor = cursor.addingTimeInterval(55)
        }
        let totalDur = max(60, cursor.timeIntervalSince(start))
        var hrPoints: [HeartRatePoint] = []
        let count = 24
        for i in 0...count {
            let t = Double(i) / Double(count)
            let bpm = (102.0 + 36.0 * sin(t * .pi * 3.0).magnitude + 12.0 * t).rounded()
            hrPoints.append(HeartRatePoint(offsetSeconds: t * totalDur, bpm: bpm))
        }
        let avgHR = (hrPoints.map(\.bpm).reduce(0, +) / Double(hrPoints.count)).rounded()
        let maxHR = hrPoints.map(\.bpm).max()
        return GuidedWorkoutSession(
            mode: mode,
            startDate: start,
            endDate: cursor,
            durationSeconds: totalDur,
            sets: sets,
            averageHeartRate: avgHR,
            maxHeartRate: maxHR,
            heartRateSeries: hrPoints,
            sourceDevice: source
        )
    }
}
