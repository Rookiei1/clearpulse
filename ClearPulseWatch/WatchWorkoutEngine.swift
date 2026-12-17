import Foundation
import HealthKit
import WatchKit

/// Drives real-time Apple Watch SE 2 heart rate & active energy collection during Push-ups, Squats, and other modes.
/// Gracefully degrades on watchOS Simulator or if HealthKit authorization is declined.
@MainActor
final class WatchWorkoutEngine: NSObject, ObservableObject {
    @Published private(set) var liveHeartRate: Double?
    @Published private(set) var activeKcal: Double = 0
    @Published private(set) var isRunningSession: Bool = false

    private let healthStore = HKHealthStore()
    private var workoutSession: HKWorkoutSession?
    private var workoutBuilder: HKLiveWorkoutBuilder?
    private var startedAt: Date = Date()
    private(set) var heartRateSeries: [HeartRatePoint] = []

    var averageHeartRate: Double? {
        guard !heartRateSeries.isEmpty else { return liveHeartRate }
        return heartRateSeries.map(\.bpm).reduce(0, +) / Double(heartRateSeries.count)
    }

    var maxHeartRate: Double? {
        heartRateSeries.map(\.bpm).max() ?? liveHeartRate
    }

    func start(mode: ExerciseMode) async {
        startedAt = Date()
        heartRateSeries = []
        activeKcal = 0
        liveHeartRate = nil

        guard HKHealthStore.isHealthDataAvailable() else { return }

        var readTypes: Set<HKObjectType> = []
        var shareTypes: Set<HKSampleType> = [HKObjectType.workoutType()]
        if let hr = HKObjectType.quantityType(forIdentifier: .heartRate) {
            readTypes.insert(hr)
        }
        if let energy = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) {
            readTypes.insert(energy)
            shareTypes.insert(energy)
        }

        do {
            try await healthStore.requestAuthorization(toShare: shareTypes, read: readTypes)
        } catch {
            return
        }

        let config = HKWorkoutConfiguration()
        config.activityType = mode.hkActivityType
        config.locationType = (mode == .outdoorRun || mode == .cycling || mode == .walking) ? .outdoor : .indoor

        do {
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: config)
            session.delegate = self
            builder.delegate = self

            workoutSession = session
            workoutBuilder = builder

            let now = Date()
            session.startActivity(with: now)
            try await builder.beginCollection(at: now)
            isRunningSession = true
        } catch {
            // Keep manual/motion workout recording working even if HKWorkoutSession fails (e.g. simulator).
            isRunningSession = false
        }
    }

    func pause() {
        workoutSession?.pause()
    }

    func resume() {
        workoutSession?.resume()
    }

    func end(saveToHealth: Bool) async {
        guard let session = workoutSession, let builder = workoutBuilder else {
            isRunningSession = false
            return
        }
        let endDate = Date()
        session.end()
        do {
            try await builder.endCollection(at: endDate)
            if saveToHealth {
                _ = try await builder.finishWorkout()
            } else {
                builder.discardWorkout()
            }
        } catch {
            builder.discardWorkout()
        }
        workoutSession = nil
        workoutBuilder = nil
        isRunningSession = false
    }

    private func recordHeartRate(_ bpm: Double) {
        guard bpm > 30, bpm < 230 else { return }
        liveHeartRate = bpm
        let offset = max(0, Date().timeIntervalSince(startedAt))
        heartRateSeries.append(HeartRatePoint(offsetSeconds: offset, bpm: bpm.rounded()))
        if heartRateSeries.count > 120 {
            heartRateSeries = stride(from: 0, to: heartRateSeries.count, by: 2).map { heartRateSeries[$0] }
        }
    }
}

extension WatchWorkoutEngine: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        let running = (toState == .running)
        Task { @MainActor [weak self] in
            self?.isRunningSession = running
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.isRunningSession = false
        }
    }
}

extension WatchWorkoutEngine: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        var latestHR: Double?
        var totalKcal: Double?

        if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate),
           collectedTypes.contains(hrType),
           let stats = workoutBuilder.statistics(for: hrType) {
            let unit = HKUnit.count().unitDivided(by: .minute())
            latestHR = stats.mostRecentQuantity()?.doubleValue(for: unit)
        }
        if let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
           collectedTypes.contains(energyType),
           let stats = workoutBuilder.statistics(for: energyType) {
            totalKcal = stats.sumQuantity()?.doubleValue(for: .kilocalorie())
        }

        Task { @MainActor [weak self] in
            if let hr = latestHR {
                self?.recordHeartRate(hr)
            }
            if let kcal = totalKcal {
                self?.activeKcal = kcal
            }
        }
    }
}
