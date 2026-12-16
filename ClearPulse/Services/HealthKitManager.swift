import Foundation
import HealthKit

struct HealthSnapshot: Sendable {
    let activities: [DailyActivitySummary]
    let sleeps: [SleepNightSummary]
    let recoveries: [RecoveryMetrics]
    let workouts: [WorkoutRecord]
}

final class HealthKitManager {
    private let store = HKHealthStore()
    private var observerQueries: [HKObserverQuery] = []

    var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKObjectType.workoutType()]
        let quantities: [HKQuantityTypeIdentifier] = [
            .stepCount,
            .activeEnergyBurned,
            .basalEnergyBurned,
            .appleExerciseTime,
            .appleStandTime,
            .distanceWalkingRunning,
            .flightsClimbed,
            .heartRate,
            .restingHeartRate,
            .heartRateVariabilitySDNN,
            .walkingHeartRateAverage,
            .vo2Max,
            .respiratoryRate
        ]
        for id in quantities {
            if let q = HKObjectType.quantityType(forIdentifier: id) {
                types.insert(q)
            }
        }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            types.insert(sleep)
        }
        return types
    }

    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: [], read: readTypes)
    }

    func authorizationRequestStatus() async -> HKAuthorizationRequestStatus {
        guard isAvailable else { return .unknown }
        return await withCheckedContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: [], read: readTypes) { status, _ in
                continuation.resume(returning: status)
            }
        }
    }

    func enableBackgroundObservers(onChange: @escaping @Sendable () -> Void) {
        guard isAvailable else { return }
        stopObservers()

        let watchList: [HKSampleType?] = [
            HKObjectType.workoutType(),
            HKObjectType.categoryType(forIdentifier: .sleepAnalysis),
            HKObjectType.quantityType(forIdentifier: .stepCount),
            HKObjectType.quantityType(forIdentifier: .activeEnergyBurned),
            HKObjectType.quantityType(forIdentifier: .restingHeartRate)
        ]

        for sampleType in watchList.compactMap({ $0 }) {
            let query = HKObserverQuery(sampleType: sampleType, predicate: nil) { _, completionHandler, error in
                if error == nil {
                    onChange()
                }
                completionHandler()
            }
            store.execute(query)
            observerQueries.append(query)
            store.enableBackgroundDelivery(for: sampleType, frequency: .immediate) { _, _ in }
        }
    }

    func stopObservers() {
        for q in observerQueries {
            store.stop(q)
        }
        observerQueries.removeAll()
    }

    func fetchSnapshot(days: Int = 30, now: Date = Date()) async -> HealthSnapshot {
        guard isAvailable else {
            return HealthSnapshot(activities: [], sleeps: [], recoveries: [], workouts: [])
        }
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        let startDate = calendar.date(byAdding: .day, value: -(days - 1), to: todayStart) ?? now.addingTimeInterval(-Double(days) * 86400)

        async let activitiesTask = fetchDailyActivities(startDate: startDate, endDate: now, days: days, calendar: calendar)
        async let sleepsTask = fetchSleeps(startDate: startDate, endDate: now, days: days, calendar: calendar)
        async let recoveriesTask = fetchRecoveries(startDate: startDate, endDate: now, days: days, calendar: calendar)
        async let workoutsTask = fetchWorkouts(startDate: startDate, endDate: now)

        return await HealthSnapshot(
            activities: activitiesTask,
            sleeps: sleepsTask,
            recoveries: recoveriesTask,
            workouts: workoutsTask
        )
    }

    // MARK: - Daily Activities

    private func fetchDailyActivities(startDate: Date, endDate: Date, days: Int, calendar: Calendar) async -> [DailyActivitySummary] {
        async let stepsMap = fetchDailySums(.stepCount, unit: .count(), start: startDate, end: endDate, calendar: calendar)
        async let activeMap = fetchDailySums(.activeEnergyBurned, unit: .kilocalorie(), start: startDate, end: endDate, calendar: calendar)
        async let basalMap = fetchDailySums(.basalEnergyBurned, unit: .kilocalorie(), start: startDate, end: endDate, calendar: calendar)
        async let exerciseMap = fetchDailySums(.appleExerciseTime, unit: .minute(), start: startDate, end: endDate, calendar: calendar)
        async let standMap = fetchDailySums(.appleStandTime, unit: .minute(), start: startDate, end: endDate, calendar: calendar)
        async let distanceMap = fetchDailySums(.distanceWalkingRunning, unit: .meterUnit(with: .kilo), start: startDate, end: endDate, calendar: calendar)
        async let flightsMap = fetchDailySums(.flightsClimbed, unit: .count(), start: startDate, end: endDate, calendar: calendar)

        let (s, a, b, e, st, d, fl) = await (stepsMap, activeMap, basalMap, exerciseMap, standMap, distanceMap, flightsMap)

        var output: [DailyActivitySummary] = []
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: startDate) else { continue }
            let key = DateKeyFormatter.dayKey(for: day, calendar: calendar)
            output.append(DailyActivitySummary(
                date: day,
                steps: Int((s[key] ?? 0).rounded()),
                activeEnergyKcal: a[key] ?? 0,
                basalEnergyKcal: b[key] ?? 0,
                exerciseMinutes: e[key] ?? 0,
                standMinutes: st[key] ?? 0,
                distanceKm: d[key] ?? 0,
                flightsClimbed: Int((fl[key] ?? 0).rounded())
            ))
        }
        return output
    }

    private func fetchDailySums(
        _ identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        end: Date,
        calendar: Calendar
    ) async -> [String: Double] {
        guard let quantityType = HKObjectType.quantityType(forIdentifier: identifier) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let interval = DateComponents(day: 1)

        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: quantityType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum,
                anchorDate: start,
                intervalComponents: interval
            )
            query.initialResultsHandler = { _, results, _ in
                var map: [String: Double] = [:]
                results?.enumerateStatistics(from: start, to: end) { stats, _ in
                    if let sum = stats.sumQuantity()?.doubleValue(for: unit) {
                        map[DateKeyFormatter.dayKey(for: stats.startDate, calendar: calendar)] = sum
                    }
                }
                continuation.resume(returning: map)
            }
            self.store.execute(query)
        }
    }

    // MARK: - Sleep Stages

    private func fetchSleeps(startDate: Date, endDate: Date, days: Int, calendar: Calendar) async -> [SleepNightSummary] {
        guard let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return [] }
        let queryStart = calendar.date(byAdding: .hour, value: -12, to: startDate) ?? startDate
        let predicate = HKQuery.predicateForSamples(withStart: queryStart, end: endDate, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        let rawSamples: [HKCategorySample] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: sleepType, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, _ in
                continuation.resume(returning: (samples as? [HKCategorySample]) ?? [])
            }
            self.store.execute(query)
        }

        let segments: [SleepStageSegment] = rawSamples.compactMap { sample in
            guard let kind = mapSleepValue(sample.value) else { return nil }
            return SleepStageSegment(stage: kind, startDate: sample.startDate, endDate: sample.endDate)
        }

        var output: [SleepNightSummary] = []
        for offset in 0..<days {
            guard let wakeDay = calendar.date(byAdding: .day, value: offset, to: startDate) else { continue }
            let summary = HealthAnalyticsEngine.buildSleepNight(from: segments, wakeDate: wakeDay, calendar: calendar)
            output.append(summary)
        }
        return output
    }

    private func mapSleepValue(_ value: Int) -> SleepStageKind? {
        guard let val = HKCategoryValueSleepAnalysis(rawValue: value) else { return nil }
        switch val {
        case .inBed: return .inBed
        case .awake: return .awake
        case .asleepDeep: return .deep
        case .asleepREM: return .rem
        case .asleepCore, .asleepUnspecified: return .core
        @unknown default: return .core
        }
    }

    // MARK: - Recovery Vitals

    private func fetchRecoveries(startDate: Date, endDate: Date, days: Int, calendar: Calendar) async -> [RecoveryMetrics] {
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())
        let vo2Unit = HKUnit.literUnit(with: .milli).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))

        async let rhrMap = fetchDailyAverages(.restingHeartRate, unit: bpmUnit, start: startDate, end: endDate, calendar: calendar)
        async let hrvMap = fetchDailyAverages(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), start: startDate, end: endDate, calendar: calendar)
        async let walkHRMap = fetchDailyAverages(.walkingHeartRateAverage, unit: bpmUnit, start: startDate, end: endDate, calendar: calendar)
        async let vo2Map = fetchDailyAverages(.vo2Max, unit: vo2Unit, start: startDate, end: endDate, calendar: calendar)
        async let respMap = fetchDailyAverages(.respiratoryRate, unit: bpmUnit, start: startDate, end: endDate, calendar: calendar)
        async let latestHR = fetchLatestSample(.heartRate, unit: bpmUnit)

        let (rhr, hrv, walkHR, vo2, resp, latest) = await (rhrMap, hrvMap, walkHRMap, vo2Map, respMap, latestHR)

        var output: [RecoveryMetrics] = []
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: startDate) else { continue }
            let key = DateKeyFormatter.dayKey(for: day, calendar: calendar)
            let isLastDay = (offset == days - 1)
            output.append(RecoveryMetrics(
                date: day,
                restingHeartRate: rhr[key],
                hrvSDNN: hrv[key],
                walkingHeartRateAverage: walkHR[key],
                vo2Max: vo2[key],
                respiratoryRate: resp[key],
                latestHeartRate: isLastDay ? latest?.value : nil,
                latestHeartRateDate: isLastDay ? latest?.date : nil
            ))
        }
        return output
    }

    private func fetchDailyAverages(
        _ identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        end: Date,
        calendar: Calendar
    ) async -> [String: Double] {
        guard let quantityType = HKObjectType.quantityType(forIdentifier: identifier) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let interval = DateComponents(day: 1)

        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: quantityType,
                quantitySamplePredicate: predicate,
                options: .discreteAverage,
                anchorDate: start,
                intervalComponents: interval
            )
            query.initialResultsHandler = { _, results, _ in
                var map: [String: Double] = [:]
                results?.enumerateStatistics(from: start, to: end) { stats, _ in
                    if let avg = stats.averageQuantity()?.doubleValue(for: unit) {
                        map[DateKeyFormatter.dayKey(for: stats.startDate, calendar: calendar)] = avg
                    }
                }
                continuation.resume(returning: map)
            }
            self.store.execute(query)
        }
    }

    private func fetchLatestSample(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit) async -> (value: Double, date: Date)? {
        guard let quantityType = HKObjectType.quantityType(forIdentifier: identifier) else { return nil }
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: quantityType, predicate: nil, limit: 1, sortDescriptors: [sort]) { _, samples, _ in
                if let sample = samples?.first as? HKQuantitySample {
                    continuation.resume(returning: (sample.quantity.doubleValue(for: unit), sample.endDate))
                } else {
                    continuation.resume(returning: nil)
                }
            }
            self.store.execute(query)
        }
    }

    // MARK: - Workouts & Heart Rate Series

    private func fetchWorkouts(startDate: Date, endDate: Date) async -> [WorkoutRecord] {
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)

        let hkWorkouts: [HKWorkout] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: predicate, limit: 60, sortDescriptors: [sort]) { _, samples, _ in
                continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            self.store.execute(query)
        }

        var records: [WorkoutRecord] = []
        records.reserveCapacity(hkWorkouts.count)

        for (index, w) in hkWorkouts.enumerated() {
            let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)
            let kcal = energyType.flatMap { w.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .kilocalorie()) } ?? 0
            let distKm = w.totalDistance.map { $0.doubleValue(for: .meterUnit(with: .kilo)) }
            let elevation = (w.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter())
            let isIndoor = w.metadata?[HKMetadataKeyIndoorWorkout] as? Bool

            // Fetch detailed HR samples for the 15 most recent workouts to keep loading fast and responsive.
            var hrSeries: [HeartRatePoint] = []
            var avgHR: Double?
            var maxHR: Double?
            var minHR: Double?
            var zones: [HeartRateZoneBucket] = []

            if index < 15 {
                let series = await fetchWorkoutHeartRateSeries(workout: w)
                hrSeries = downsample(series, maxCount: 64)
                if !series.isEmpty {
                    let bpms = series.map(\.bpm)
                    avgHR = bpms.reduce(0, +) / Double(bpms.count)
                    maxHR = bpms.max()
                    minHR = bpms.min()
                    zones = HealthAnalyticsEngine.computeHeartRateZones(samples: series)
                }
            } else if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate),
                      let stats = w.statistics(for: hrType) {
                let bpmUnit = HKUnit.count().unitDivided(by: .minute())
                avgHR = stats.averageQuantity()?.doubleValue(for: bpmUnit)
                maxHR = stats.maximumQuantity()?.doubleValue(for: bpmUnit)
                minHR = stats.minimumQuantity()?.doubleValue(for: bpmUnit)
            }

            records.append(WorkoutRecord(
                id: w.uuid,
                kind: WorkoutKind.from(hkType: w.workoutActivityType),
                startDate: w.startDate,
                endDate: w.endDate,
                durationSeconds: w.duration,
                activeEnergyKcal: kcal,
                distanceKm: (distKm ?? 0) > 0.01 ? distKm : nil,
                elevationGainMeters: elevation,
                isIndoor: isIndoor,
                averageHeartRate: avgHR,
                maxHeartRate: maxHR,
                minHeartRate: minHR,
                heartRateSeries: hrSeries,
                heartRateZones: zones,
                sourceName: w.sourceRevision.source.name
            ))
        }
        return records
    }

    private func fetchWorkoutHeartRateSeries(workout: HKWorkout) async -> [HeartRatePoint] {
        guard let hrType = HKObjectType.quantityType(forIdentifier: .heartRate) else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate, options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: hrType, predicate: predicate, limit: 1200, sortDescriptors: [sort]) { _, samples, _ in
                let points = ((samples as? [HKQuantitySample]) ?? []).map { sample in
                    HeartRatePoint(
                        offsetSeconds: max(0, sample.startDate.timeIntervalSince(workout.startDate)),
                        bpm: sample.quantity.doubleValue(for: bpmUnit)
                    )
                }
                continuation.resume(returning: points)
            }
            self.store.execute(query)
        }
    }

    private func downsample(_ points: [HeartRatePoint], maxCount: Int) -> [HeartRatePoint] {
        guard points.count > maxCount, maxCount > 2 else { return points }
        let strideStep = Double(points.count - 1) / Double(maxCount - 1)
        var result: [HeartRatePoint] = []
        result.reserveCapacity(maxCount)
        for i in 0..<maxCount {
            let idx = min(points.count - 1, Int((Double(i) * strideStep).rounded()))
            result.append(points[idx])
        }
        return result
    }
}
