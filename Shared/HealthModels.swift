import Foundation
#if canImport(HealthKit)
import HealthKit
#endif

// MARK: - Activity & Workouts (HealthKit)

public struct DailyActivitySummary: Identifiable, Codable, Hashable, Sendable {
    public var id: String { dateKey }
    public let date: Date
    public let dateKey: String
    public var steps: Int
    public var activeEnergyKcal: Double
    public var basalEnergyKcal: Double
    public var exerciseMinutes: Double
    public var standMinutes: Double
    public var distanceKm: Double
    public var flightsClimbed: Int

    public init(
        date: Date,
        steps: Int = 0,
        activeEnergyKcal: Double = 0,
        basalEnergyKcal: Double = 0,
        exerciseMinutes: Double = 0,
        standMinutes: Double = 0,
        distanceKm: Double = 0,
        flightsClimbed: Int = 0
    ) {
        self.date = Calendar.current.startOfDay(for: date)
        self.dateKey = DateKeyFormatter.dayKey(for: date)
        self.steps = steps
        self.activeEnergyKcal = activeEnergyKcal
        self.basalEnergyKcal = basalEnergyKcal
        self.exerciseMinutes = exerciseMinutes
        self.standMinutes = standMinutes
        self.distanceKm = distanceKm
        self.flightsClimbed = flightsClimbed
    }
}

public enum WorkoutKind: String, Codable, Hashable, CaseIterable, Sendable {
    case running
    case walking
    case cycling
    case swimming
    case strength
    case hiit
    case core
    case yoga
    case badminton
    case basketball
    case tennis
    case soccer
    case hiking
    case jumpRope
    case rowing
    case elliptical
    case stairClimbing
    case pilates
    case cooldown
    case other

    public var displayName: String {
        switch self {
        case .running: return "跑步"
        case .walking: return "健走"
        case .cycling: return "骑行"
        case .swimming: return "游泳"
        case .strength: return "力量训练"
        case .hiit: return "高强度间歇"
        case .core: return "核心训练"
        case .yoga: return "瑜伽"
        case .badminton: return "羽毛球"
        case .basketball: return "篮球"
        case .tennis: return "网球"
        case .soccer: return "足球"
        case .hiking: return "徒步登山"
        case .jumpRope: return "跳绳"
        case .rowing: return "划船机"
        case .elliptical: return "椭圆机"
        case .stairClimbing: return "爬楼梯"
        case .pilates: return "普拉提"
        case .cooldown: return "拉伸放松"
        case .other: return "体能训练"
        }
    }

    public var symbolName: String {
        switch self {
        case .running: return "figure.run"
        case .walking: return "figure.walk"
        case .cycling: return "figure.outdoor.cycle"
        case .swimming: return "figure.pool.swim"
        case .strength: return "dumbbell.fill"
        case .hiit: return "flame.fill"
        case .core: return "figure.core.training"
        case .yoga: return "figure.yoga"
        case .badminton: return "figure.badminton"
        case .basketball: return "figure.basketball"
        case .tennis: return "figure.tennis"
        case .soccer: return "figure.soccer"
        case .hiking: return "figure.hiking"
        case .jumpRope: return "figure.jumprope"
        case .rowing: return "figure.rower"
        case .elliptical: return "figure.elliptical"
        case .stairClimbing: return "figure.stair.stepper"
        case .pilates: return "figure.pilates"
        case .cooldown: return "figure.cooldown"
        case .other: return "figure.mixed.cardio"
        }
    }

    public var supportsPace: Bool {
        switch self {
        case .running, .walking, .hiking: return true
        default: return false
        }
    }

    #if canImport(HealthKit)
    public static func from(hkType: HKWorkoutActivityType) -> WorkoutKind {
        switch hkType {
        case .running: return .running
        case .walking: return .walking
        case .cycling: return .cycling
        case .swimming: return .swimming
        case .traditionalStrengthTraining, .functionalStrengthTraining: return .strength
        case .highIntensityIntervalTraining, .crossTraining, .mixedCardio: return .hiit
        case .coreTraining: return .core
        case .yoga, .mindAndBody, .flexibility: return .yoga
        case .badminton: return .badminton
        case .basketball: return .basketball
        case .tennis, .tableTennis: return .tennis
        case .soccer: return .soccer
        case .hiking: return .hiking
        case .jumpRope: return .jumpRope
        case .rowing: return .rowing
        case .elliptical: return .elliptical
        case .stairClimbing, .stairs: return .stairClimbing
        case .pilates: return .pilates
        case .cooldown: return .cooldown
        default: return .other
        }
    }
    #endif
}

public struct HeartRatePoint: Identifiable, Codable, Hashable, Sendable {
    public var id: Double { offsetSeconds }
    public let offsetSeconds: Double
    public let bpm: Double

    public init(offsetSeconds: Double, bpm: Double) {
        self.offsetSeconds = offsetSeconds
        self.bpm = bpm
    }
}

public struct HeartRateZoneBucket: Identifiable, Codable, Hashable, Sendable {
    public var id: Int { zone }
    public let zone: Int          // 1...5
    public let title: String
    public let rangeLabel: String
    public let minutes: Double
    public let ratio: Double

    public init(zone: Int, title: String, rangeLabel: String, minutes: Double, ratio: Double) {
        self.zone = zone
        self.title = title
        self.rangeLabel = rangeLabel
        self.minutes = minutes
        self.ratio = ratio
    }
}

public struct WorkoutRecord: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let kind: WorkoutKind
    public let startDate: Date
    public let endDate: Date
    public let durationSeconds: Double
    public let activeEnergyKcal: Double
    public let distanceKm: Double?
    public let elevationGainMeters: Double?
    public let isIndoor: Bool?
    public let averageHeartRate: Double?
    public let maxHeartRate: Double?
    public let minHeartRate: Double?
    public let heartRateSeries: [HeartRatePoint]
    public let heartRateZones: [HeartRateZoneBucket]
    public let sourceName: String

    public init(
        id: UUID = UUID(),
        kind: WorkoutKind,
        startDate: Date,
        endDate: Date,
        durationSeconds: Double,
        activeEnergyKcal: Double,
        distanceKm: Double? = nil,
        elevationGainMeters: Double? = nil,
        isIndoor: Bool? = nil,
        averageHeartRate: Double? = nil,
        maxHeartRate: Double? = nil,
        minHeartRate: Double? = nil,
        heartRateSeries: [HeartRatePoint] = [],
        heartRateZones: [HeartRateZoneBucket] = [],
        sourceName: String = "Apple Watch"
    ) {
        self.id = id
        self.kind = kind
        self.startDate = startDate
        self.endDate = endDate
        self.durationSeconds = durationSeconds
        self.activeEnergyKcal = activeEnergyKcal
        self.distanceKm = distanceKm
        self.elevationGainMeters = elevationGainMeters
        self.isIndoor = isIndoor
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.minHeartRate = minHeartRate
        self.heartRateSeries = heartRateSeries
        self.heartRateZones = heartRateZones
        self.sourceName = sourceName
    }

    public var durationMinutes: Double { durationSeconds / 60.0 }

    public var formattedPace: String? {
        guard kind.supportsPace, let km = distanceKm, km >= 0.05, durationSeconds > 0 else {
            return nil
        }
        let secPerKm = Int((durationSeconds / km).rounded())
        let m = secPerKm / 60
        let s = secPerKm % 60
        return String(format: "%d'%02d\"/km", m, s)
    }
}

// MARK: - Guided Exercise Modes (Push-ups, Squats, & More)

public enum ExerciseTrackingStyle: String, Codable, Hashable, Sendable {
    case reps      // e.g. push-ups, squats, pull-ups, crunches
    case duration  // e.g. plank, rope, outdoor run, HIIT
}

public enum ExerciseMode: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
    case pushUps
    case squats
    case plank
    case pullUps
    case crunches
    case jumpRope
    case outdoorRun
    case indoorRun
    case walking
    case cycling
    case strengthCircuit
    case hiit

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pushUps: return "俯卧撑"
        case .squats: return "深蹲"
        case .plank: return "平板支撑"
        case .pullUps: return "引体向上"
        case .crunches: return "卷腹"
        case .jumpRope: return "跳绳"
        case .outdoorRun: return "户外跑步"
        case .indoorRun: return "室内跑步"
        case .walking: return "健走"
        case .cycling: return "骑行"
        case .strengthCircuit: return "综合力量"
        case .hiit: return "HIIT 燃脂"
        }
    }

    public var subtitle: String {
        switch self {
        case .pushUps: return "胸肩臂自重 · 按组计次"
        case .squats: return "下肢核心 · 组次 / 体感辅助"
        case .plank: return "核心耐力 · 逐组计时"
        case .pullUps: return "背部力量 · 按组计次"
        case .crunches: return "腹肌雕刻 · 按组计次"
        case .jumpRope: return "心肺燃脂 · 计次 / 计时"
        case .outdoorRun: return "有氧耐力 · 计时记录"
        case .indoorRun: return "跑步机 · 计时记录"
        case .walking: return "轻松恢复 · 计时记录"
        case .cycling: return "低冲击有氧 · 计时记录"
        case .strengthCircuit: return "多肌群循环 · 组次记录"
        case .hiit: return "高效间歇 · 逐组计时"
        }
    }

    public var symbolName: String {
        switch self {
        case .pushUps: return "figure.strengthtraining.functional"
        case .squats: return "figure.strengthtraining.traditional"
        case .plank: return "figure.core.training"
        case .pullUps: return "figure.play"
        case .crunches: return "figure.flexibility"
        case .jumpRope: return "figure.jumprope"
        case .outdoorRun: return "figure.run"
        case .indoorRun: return "figure.run.treadmill"
        case .walking: return "figure.walk"
        case .cycling: return "figure.outdoor.cycle"
        case .strengthCircuit: return "dumbbell.fill"
        case .hiit: return "flame.fill"
        }
    }

    public var trackingStyle: ExerciseTrackingStyle {
        switch self {
        case .pushUps, .squats, .pullUps, .crunches, .jumpRope, .strengthCircuit:
            return .reps
        case .plank, .outdoorRun, .indoorRun, .walking, .cycling, .hiit:
            return .duration
        }
    }

    /// Priority featured modes pinned cleanly at the top.
    public var isFeatured: Bool {
        self == .pushUps || self == .squats
    }

    public var supportsMotionAssist: Bool {
        self == .squats || self == .pushUps
    }

    public var supportsProximityAssist: Bool {
        self == .pushUps
    }

    #if canImport(HealthKit)
    public var hkActivityType: HKWorkoutActivityType {
        switch self {
        case .pushUps, .squats, .pullUps, .crunches, .plank, .strengthCircuit:
            return .functionalStrengthTraining
        case .jumpRope:
            return .jumpRope
        case .outdoorRun, .indoorRun:
            return .running
        case .walking:
            return .walking
        case .cycling:
            return .cycling
        case .hiit:
            return .highIntensityIntervalTraining
        }
    }
    #endif

    public var supportsLoadKg: Bool {
        self == .squats || self == .pushUps || self == .pullUps || self == .strengthCircuit
    }

    public var defaultQuickIncrements: [Int] {
        switch self {
        case .pushUps: return [1, 5, 10]
        case .squats: return [1, 5, 10]
        case .pullUps: return [1, 3, 5]
        case .crunches: return [5, 10, 15]
        case .jumpRope: return [20, 50, 100]
        case .strengthCircuit: return [1, 5, 10]
        default: return [1, 5, 10]
        }
    }

    public var defaultRestSeconds: Int {
        switch self {
        case .pushUps, .squats, .pullUps, .strengthCircuit: return 60
        case .plank, .crunches, .jumpRope: return 45
        default: return 60
        }
    }

    /// Rough conservative kcal estimate per rep or per minute for local tracking summaries.
    public func estimatedKcal(totalReps: Int, durationSeconds: Double, averageWeightKg: Double?) -> Double {
        let loadFactor = 1.0 + min(0.8, (averageWeightKg ?? 0) / 60.0)
        switch self {
        case .pushUps:
            return max(Double(totalReps) * 0.42 * loadFactor, durationSeconds / 60.0 * 4.5)
        case .squats:
            return max(Double(totalReps) * 0.48 * loadFactor, durationSeconds / 60.0 * 5.0)
        case .pullUps:
            return max(Double(totalReps) * 0.95 * loadFactor, durationSeconds / 60.0 * 5.2)
        case .crunches:
            return max(Double(totalReps) * 0.25, durationSeconds / 60.0 * 3.8)
        case .jumpRope:
            return max(Double(totalReps) * 0.12, durationSeconds / 60.0 * 10.5)
        case .plank:
            return durationSeconds / 60.0 * 4.2
        case .outdoorRun, .indoorRun:
            return durationSeconds / 60.0 * 9.5
        case .walking:
            return durationSeconds / 60.0 * 4.2
        case .cycling:
            return durationSeconds / 60.0 * 7.8
        case .strengthCircuit:
            return durationSeconds / 60.0 * 6.5 * loadFactor
        case .hiit:
            return durationSeconds / 60.0 * 9.8
        }
    }
}

public struct ExerciseSetRecord: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let setNumber: Int
    public let reps: Int
    public let durationSeconds: Double
    public let weightKg: Double?
    public let completedAt: Date

    public init(
        id: UUID = UUID(),
        setNumber: Int,
        reps: Int,
        durationSeconds: Double,
        weightKg: Double? = nil,
        completedAt: Date = Date()
    ) {
        self.id = id
        self.setNumber = setNumber
        self.reps = reps
        self.durationSeconds = durationSeconds
        self.weightKg = weightKg
        self.completedAt = completedAt
    }
}

public enum WorkoutSourceDevice: String, Codable, Hashable, Sendable {
    case appleWatch = "Apple Watch"
    case iPhone = "iPhone"
}

public struct GuidedWorkoutSession: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let mode: ExerciseMode
    public let startDate: Date
    public let endDate: Date
    public let durationSeconds: Double
    public let sets: [ExerciseSetRecord]
    public let estimatedKcal: Double
    public let averageHeartRate: Double?
    public let maxHeartRate: Double?
    public let heartRateSeries: [HeartRatePoint]
    public let sourceDevice: WorkoutSourceDevice
    public let note: String?

    public init(
        id: UUID = UUID(),
        mode: ExerciseMode,
        startDate: Date,
        endDate: Date,
        durationSeconds: Double,
        sets: [ExerciseSetRecord],
        estimatedKcal: Double? = nil,
        averageHeartRate: Double? = nil,
        maxHeartRate: Double? = nil,
        heartRateSeries: [HeartRatePoint] = [],
        sourceDevice: WorkoutSourceDevice,
        note: String? = nil
    ) {
        self.id = id
        self.mode = mode
        self.startDate = startDate
        self.endDate = endDate
        self.durationSeconds = max(1, durationSeconds)
        self.sets = sets
        let reps = sets.reduce(0) { $0 + $1.reps }
        let weights = sets.compactMap(\.weightKg)
        let avgWeight = weights.isEmpty ? nil : weights.reduce(0, +) / Double(weights.count)
        self.estimatedKcal = estimatedKcal ?? mode.estimatedKcal(totalReps: reps, durationSeconds: durationSeconds, averageWeightKg: avgWeight)
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.heartRateSeries = heartRateSeries
        self.sourceDevice = sourceDevice
        self.note = note
    }

    public var totalReps: Int { sets.reduce(0) { $0 + $1.reps } }
    public var totalSets: Int { sets.count }
    public var bestSetReps: Int { sets.map(\.reps).max() ?? 0 }
    public var totalSetDurationSeconds: Double { sets.reduce(0) { $0 + $1.durationSeconds } }
    public var repsPerMinute: Double? {
        guard mode.trackingStyle == .reps, totalReps > 0, durationSeconds >= 10 else { return nil }
        return Double(totalReps) / (durationSeconds / 60.0)
    }
}

/// Real-time workout progress mirrored between Apple Watch and iPhone while exercising.
public struct LiveWorkoutState: Codable, Hashable, Sendable {
    public let sessionId: UUID
    public let mode: ExerciseMode
    public let sourceDevice: WorkoutSourceDevice
    public let startedAt: Date
    public let elapsedSeconds: Int
    public let currentSetNumber: Int
    public let currentReps: Int
    public let completedReps: Int
    public let completedSets: Int
    public let activeKcal: Double
    public let liveHeartRate: Double?
    public let isPaused: Bool
    public let isResting: Bool
    public let restRemainingSeconds: Int
    public let updatedAt: Date

    public init(
        sessionId: UUID,
        mode: ExerciseMode,
        sourceDevice: WorkoutSourceDevice,
        startedAt: Date,
        elapsedSeconds: Int = 0,
        currentSetNumber: Int,
        currentReps: Int,
        completedReps: Int,
        completedSets: Int,
        activeKcal: Double = 0,
        liveHeartRate: Double? = nil,
        isPaused: Bool = false,
        isResting: Bool,
        restRemainingSeconds: Int,
        updatedAt: Date = Date()
    ) {
        self.sessionId = sessionId
        self.mode = mode
        self.sourceDevice = sourceDevice
        self.startedAt = startedAt
        self.elapsedSeconds = elapsedSeconds
        self.currentSetNumber = currentSetNumber
        self.currentReps = currentReps
        self.completedReps = completedReps
        self.completedSets = completedSets
        self.activeKcal = activeKcal
        self.liveHeartRate = liveHeartRate
        self.isPaused = isPaused
        self.isResting = isResting
        self.restRemainingSeconds = restRemainingSeconds
        self.updatedAt = updatedAt
    }

    public var totalRepsSoFar: Int { completedReps + currentReps }
}

// MARK: - Sleep

public enum SleepStageKind: String, Codable, Hashable, CaseIterable, Sendable {
    case awake
    case rem
    case core
    case deep
    case inBed

    public var displayName: String {
        switch self {
        case .awake: return "清醒"
        case .rem: return "快速眼动"
        case .core: return "核心睡眠"
        case .deep: return "深度睡眠"
        case .inBed: return "卧床"
        }
    }

    public var shortName: String {
        switch self {
        case .awake: return "清醒"
        case .rem: return "REM"
        case .core: return "核心"
        case .deep: return "深睡"
        case .inBed: return "卧床"
        }
    }

    public var isAsleep: Bool {
        switch self {
        case .rem, .core, .deep: return true
        case .awake, .inBed: return false
        }
    }

    /// Vertical lane order for sleep stage timeline chart (0 = bottom Deep, 3 = top Awake).
    public var chartTrackIndex: Int {
        switch self {
        case .deep: return 0
        case .core: return 1
        case .rem: return 2
        case .awake: return 3
        case .inBed: return 1
        }
    }
}

public struct SleepStageSegment: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let stage: SleepStageKind
    public let startDate: Date
    public let endDate: Date

    public init(id: UUID = UUID(), stage: SleepStageKind, startDate: Date, endDate: Date) {
        self.id = id
        self.stage = stage
        self.startDate = startDate
        self.endDate = endDate
    }

    public var durationMinutes: Double {
        max(0, endDate.timeIntervalSince(startDate) / 60.0)
    }
}

public struct SleepNightSummary: Identifiable, Codable, Hashable, Sendable {
    public var id: String { dateKey }
    public let wakeDate: Date
    public let dateKey: String
    public let bedtime: Date?
    public let wakeTime: Date?
    public let totalAsleepMinutes: Double
    public let inBedMinutes: Double
    public let deepMinutes: Double
    public let coreMinutes: Double
    public let remMinutes: Double
    public let awakeMinutes: Double
    public let segments: [SleepStageSegment]

    public init(
        wakeDate: Date,
        bedtime: Date?,
        wakeTime: Date?,
        totalAsleepMinutes: Double,
        inBedMinutes: Double,
        deepMinutes: Double,
        coreMinutes: Double,
        remMinutes: Double,
        awakeMinutes: Double,
        segments: [SleepStageSegment]
    ) {
        self.wakeDate = Calendar.current.startOfDay(for: wakeDate)
        self.dateKey = DateKeyFormatter.dayKey(for: wakeDate)
        self.bedtime = bedtime
        self.wakeTime = wakeTime
        self.totalAsleepMinutes = totalAsleepMinutes
        self.inBedMinutes = inBedMinutes
        self.deepMinutes = deepMinutes
        self.coreMinutes = coreMinutes
        self.remMinutes = remMinutes
        self.awakeMinutes = awakeMinutes
        self.segments = segments
    }

    public var efficiencyPercent: Double {
        let denominator = max(inBedMinutes, totalAsleepMinutes + awakeMinutes)
        guard denominator > 0 else { return 0 }
        return min(100, (totalAsleepMinutes / denominator) * 100.0)
    }

    public var deepRatio: Double {
        totalAsleepMinutes > 0 ? deepMinutes / totalAsleepMinutes : 0
    }

    public var remRatio: Double {
        totalAsleepMinutes > 0 ? remMinutes / totalAsleepMinutes : 0
    }

    public var coreRatio: Double {
        totalAsleepMinutes > 0 ? coreMinutes / totalAsleepMinutes : 0
    }
}

// MARK: - Recovery & Vitals

public struct RecoveryMetrics: Identifiable, Codable, Hashable, Sendable {
    public var id: String { dateKey }
    public let date: Date
    public let dateKey: String
    public var restingHeartRate: Double?
    public var hrvSDNN: Double?
    public var walkingHeartRateAverage: Double?
    public var vo2Max: Double?
    public var respiratoryRate: Double?
    public var latestHeartRate: Double?
    public var latestHeartRateDate: Date?

    public init(
        date: Date,
        restingHeartRate: Double? = nil,
        hrvSDNN: Double? = nil,
        walkingHeartRateAverage: Double? = nil,
        vo2Max: Double? = nil,
        respiratoryRate: Double? = nil,
        latestHeartRate: Double? = nil,
        latestHeartRateDate: Date? = nil
    ) {
        self.date = Calendar.current.startOfDay(for: date)
        self.dateKey = DateKeyFormatter.dayKey(for: date)
        self.restingHeartRate = restingHeartRate
        self.hrvSDNN = hrvSDNN
        self.walkingHeartRateAverage = walkingHeartRateAverage
        self.vo2Max = vo2Max
        self.respiratoryRate = respiratoryRate
        self.latestHeartRate = latestHeartRate
        self.latestHeartRateDate = latestHeartRateDate
    }
}

// MARK: - Analytics & Insights

public struct PersonalBaseline: Codable, Hashable, Sendable {
    public let averageSteps: Double
    public let averageActiveKcal: Double
    public let averageExerciseMinutes: Double
    public let averageSleepMinutes: Double
    public let averageDeepRatio: Double
    public let averageRestingHeartRate: Double?
    public let averageHRV: Double?
    public let sampleDays: Int

    public init(
        averageSteps: Double = 0,
        averageActiveKcal: Double = 0,
        averageExerciseMinutes: Double = 0,
        averageSleepMinutes: Double = 0,
        averageDeepRatio: Double = 0,
        averageRestingHeartRate: Double? = nil,
        averageHRV: Double? = nil,
        sampleDays: Int = 0
    ) {
        self.averageSteps = averageSteps
        self.averageActiveKcal = averageActiveKcal
        self.averageExerciseMinutes = averageExerciseMinutes
        self.averageSleepMinutes = averageSleepMinutes
        self.averageDeepRatio = averageDeepRatio
        self.averageRestingHeartRate = averageRestingHeartRate
        self.averageHRV = averageHRV
        self.sampleDays = sampleDays
    }
}

public enum InsightTone: String, Codable, Hashable, Sendable {
    case activity
    case sleep
    case recovery
    case caution
}

public struct DailyInsight: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let tone: InsightTone

    public init(id: String, title: String, detail: String, tone: InsightTone) {
        self.id = id
        self.title = title
        self.detail = detail
        self.tone = tone
    }
}

public enum ReadinessLevel: String, Codable, Hashable, Sendable {
    case optimal = "状态充沛"
    case steady = "节奏平稳"
    case moderate = "适度恢复"
    case low = "建议休息"
    case collecting = "数据积累中"
}

public struct ModeVolumeStat: Identifiable, Codable, Hashable, Sendable {
    public var id: String { mode.rawValue }
    public let mode: ExerciseMode
    public let sessionsCount: Int
    public let totalReps: Int
    public let totalSets: Int
    public let bestSetReps: Int
    public let totalMinutes: Double

    public init(
        mode: ExerciseMode,
        sessionsCount: Int,
        totalReps: Int,
        totalSets: Int,
        bestSetReps: Int,
        totalMinutes: Double
    ) {
        self.mode = mode
        self.sessionsCount = sessionsCount
        self.totalReps = totalReps
        self.totalSets = totalSets
        self.bestSetReps = bestSetReps
        self.totalMinutes = totalMinutes
    }
}

public struct WorkoutDistributionItem: Identifiable, Codable, Hashable, Sendable {
    public var id: String { label }
    public let label: String
    public let symbolName: String
    public let count: Int
    public let minutes: Double
    public let ratio: Double

    public init(label: String, symbolName: String, count: Int, minutes: Double, ratio: Double) {
        self.label = label
        self.symbolName = symbolName
        self.count = count
        self.minutes = minutes
        self.ratio = ratio
    }
}

public struct ReadinessReport: Codable, Hashable, Sendable {
    public let score: Int?
    public let level: ReadinessLevel
    public let headline: String
    public let sleepSubScore: Int?
    public let recoverySubScore: Int?
    public let loadSubScore: Int?
    public let sleepDebtHours: Double
    public let weeklyExerciseMinutes: Double
    public let previousWeekExerciseMinutes: Double
    public let weeklyWorkoutCount: Int
    public let loadStatusLabel: String
    public let baseline: PersonalBaseline
    public let insights: [DailyInsight]
    public let workoutDistribution: [WorkoutDistributionItem]
    public let featuredModeStats: [ModeVolumeStat]

    public init(
        score: Int?,
        level: ReadinessLevel,
        headline: String,
        sleepSubScore: Int?,
        recoverySubScore: Int?,
        loadSubScore: Int?,
        sleepDebtHours: Double,
        weeklyExerciseMinutes: Double,
        previousWeekExerciseMinutes: Double,
        weeklyWorkoutCount: Int,
        loadStatusLabel: String,
        baseline: PersonalBaseline,
        insights: [DailyInsight],
        workoutDistribution: [WorkoutDistributionItem],
        featuredModeStats: [ModeVolumeStat]
    ) {
        self.score = score
        self.level = level
        self.headline = headline
        self.sleepSubScore = sleepSubScore
        self.recoverySubScore = recoverySubScore
        self.loadSubScore = loadSubScore
        self.sleepDebtHours = sleepDebtHours
        self.weeklyExerciseMinutes = weeklyExerciseMinutes
        self.previousWeekExerciseMinutes = previousWeekExerciseMinutes
        self.weeklyWorkoutCount = weeklyWorkoutCount
        self.loadStatusLabel = loadStatusLabel
        self.baseline = baseline
        self.insights = insights
        self.workoutDistribution = workoutDistribution
        self.featuredModeStats = featuredModeStats
    }
}

// MARK: - Goals, Check-in & WatchConnectivity

public enum AppAppearance: String, Codable, Hashable, CaseIterable, Sendable {
    case system
    case light
    case dark

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "清爽浅色"
        case .dark: return "静谧深色"
        }
    }
}

public struct UserGoals: Codable, Hashable, Sendable {
    public var dailySteps: Int
    public var dailyActiveKcal: Int
    public var dailyExerciseMinutes: Int
    public var sleepTargetHours: Double
    public var waterTargetCups: Int
    public var appearance: AppAppearance

    public init(
        dailySteps: Int = 8000,
        dailyActiveKcal: Int = 450,
        dailyExerciseMinutes: Int = 30,
        sleepTargetHours: Double = 7.5,
        waterTargetCups: Int = 8,
        appearance: AppAppearance = .light
    ) {
        self.dailySteps = dailySteps
        self.dailyActiveKcal = dailyActiveKcal
        self.dailyExerciseMinutes = dailyExerciseMinutes
        self.sleepTargetHours = sleepTargetHours
        self.waterTargetCups = waterTargetCups
        self.appearance = appearance
    }
}

public enum FeelingState: String, Codable, Hashable, CaseIterable, Sendable {
    case energized
    case steady
    case tired
    case recover

    public var displayName: String {
        switch self {
        case .energized: return "精力充沛"
        case .steady: return "状态平稳"
        case .tired: return "有些疲惫"
        case .recover: return "需要恢复"
        }
    }

    public var shortLabel: String {
        switch self {
        case .energized: return "充沛"
        case .steady: return "平稳"
        case .tired: return "偏累"
        case .recover: return "恢复"
        }
    }

    public var symbolName: String {
        switch self {
        case .energized: return "sun.max.fill"
        case .steady: return "circle.circle.fill"
        case .tired: return "cloud.fill"
        case .recover: return "moon.zzz.fill"
        }
    }

    public var readinessAdjustment: Int {
        switch self {
        case .energized: return 4
        case .steady: return 0
        case .tired: return -5
        case .recover: return -9
        }
    }
}

public struct WatchCheckIn: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let feeling: FeelingState
    public let timestamp: Date
    public let source: WorkoutSourceDevice

    public init(
        id: UUID = UUID(),
        feeling: FeelingState,
        timestamp: Date = Date(),
        source: WorkoutSourceDevice = .appleWatch
    ) {
        self.id = id
        self.feeling = feeling
        self.timestamp = timestamp
        self.source = source
    }
}

public struct WatchSyncPayload: Codable, Hashable, Sendable {
    public let generatedAt: Date
    public let readinessScore: Int?
    public let readinessLevel: String
    public let headline: String
    public let steps: Int
    public let stepsGoal: Int
    public let activeKcal: Int
    public let activeKcalGoal: Int
    public let exerciseMinutes: Int
    public let exerciseMinutesGoal: Int
    public let sleepMinutes: Double
    public let sleepTargetMinutes: Double
    public let deepMinutes: Double
    public let remMinutes: Double
    public let sleepEfficiency: Double
    public let restingHeartRate: Double?
    public let hrvSDNN: Double?
    public let latestHeartRate: Double?
    public let waterCups: Int
    public let waterGoal: Int
    public let todayPushUps: Int
    public let todaySquats: Int
    public let latestWorkoutTitle: String?
    public let latestWorkoutSubtitle: String?
    public let latestFeeling: FeelingState?
    public let nudgeMessage: String?

    public init(
        generatedAt: Date = Date(),
        readinessScore: Int?,
        readinessLevel: String,
        headline: String,
        steps: Int,
        stepsGoal: Int,
        activeKcal: Int,
        activeKcalGoal: Int,
        exerciseMinutes: Int,
        exerciseMinutesGoal: Int,
        sleepMinutes: Double,
        sleepTargetMinutes: Double,
        deepMinutes: Double,
        remMinutes: Double,
        sleepEfficiency: Double,
        restingHeartRate: Double?,
        hrvSDNN: Double?,
        latestHeartRate: Double?,
        waterCups: Int,
        waterGoal: Int,
        todayPushUps: Int,
        todaySquats: Int,
        latestWorkoutTitle: String?,
        latestWorkoutSubtitle: String?,
        latestFeeling: FeelingState?,
        nudgeMessage: String? = nil
    ) {
        self.generatedAt = generatedAt
        self.readinessScore = readinessScore
        self.readinessLevel = readinessLevel
        self.headline = headline
        self.steps = steps
        self.stepsGoal = stepsGoal
        self.activeKcal = activeKcal
        self.activeKcalGoal = activeKcalGoal
        self.exerciseMinutes = exerciseMinutes
        self.exerciseMinutesGoal = exerciseMinutesGoal
        self.sleepMinutes = sleepMinutes
        self.sleepTargetMinutes = sleepTargetMinutes
        self.deepMinutes = deepMinutes
        self.remMinutes = remMinutes
        self.sleepEfficiency = sleepEfficiency
        self.restingHeartRate = restingHeartRate
        self.hrvSDNN = hrvSDNN
        self.latestHeartRate = latestHeartRate
        self.waterCups = waterCups
        self.waterGoal = waterGoal
        self.todayPushUps = todayPushUps
        self.todaySquats = todaySquats
        self.latestWorkoutTitle = latestWorkoutTitle
        self.latestWorkoutSubtitle = latestWorkoutSubtitle
        self.latestFeeling = latestFeeling
        self.nudgeMessage = nudgeMessage
    }
}

// MARK: - Bidirectional Navigation (iPhone GPS -> Apple Watch Arrow & Route Map)

public enum NavigationTravelMode: String, Codable, Hashable, CaseIterable, Sendable {
    case walking
    case cycling
    case driving

    public var displayName: String {
        switch self {
        case .walking: return "步行"
        case .cycling: return "骑行"
        case .driving: return "驾车"
        }
    }

    public var symbolName: String {
        switch self {
        case .walking: return "figure.walk"
        case .cycling: return "bicycle"
        case .driving: return "car.fill"
        }
    }
}

public enum NavigationTurnDirection: String, Codable, Hashable, Sendable {
    case straight
    case slightLeft
    case left
    case sharpLeft
    case slightRight
    case right
    case sharpRight
    case uTurn
    case arrive

    public var symbolName: String {
        switch self {
        case .straight: return "arrow.up"
        case .slightLeft: return "arrow.up.left"
        case .left: return "arrow.turn.up.left"
        case .sharpLeft: return "arrow.uturn.left"
        case .slightRight: return "arrow.up.right"
        case .right: return "arrow.turn.up.right"
        case .sharpRight: return "arrow.uturn.right"
        case .uTurn: return "arrow.uturn.down"
        case .arrive: return "flag.checkered"
        }
    }

    public var shortLabel: String {
        switch self {
        case .straight: return "直行"
        case .slightLeft: return "向左前方"
        case .left: return "左转"
        case .sharpLeft: return "向左急转"
        case .slightRight: return "向右前方"
        case .right: return "右转"
        case .sharpRight: return "向右急转"
        case .uTurn: return "掉头"
        case .arrive: return "到达目的地"
        }
    }

    public static func infer(from instruction: String) -> NavigationTurnDirection {
        let s = instruction.lowercased()
        if s.contains("到达") || s.contains("destination") || s.contains("arrive") { return .arrive }
        if s.contains("掉头") || s.contains("u-turn") || s.contains("调头") { return .uTurn }
        if s.contains("左前方") || s.contains("slight left") || s.contains("稍向左") { return .slightLeft }
        if s.contains("右前方") || s.contains("slight right") || s.contains("稍向右") { return .slightRight }
        if s.contains("左") || s.contains("left") { return .left }
        if s.contains("右") || s.contains("right") { return .right }
        return .straight
    }
}

public struct NavCoord: Codable, Hashable, Sendable {
    public let lat: Double
    public let lon: Double

    public init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }
}

public struct WatchNavStepSummary: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let direction: NavigationTurnDirection
    public let instruction: String
    public let roadName: String?
    public let distanceMeters: Double

    public init(
        id: Int,
        direction: NavigationTurnDirection,
        instruction: String,
        roadName: String? = nil,
        distanceMeters: Double
    ) {
        self.id = id
        self.direction = direction
        self.instruction = instruction
        self.roadName = roadName
        self.distanceMeters = distanceMeters
    }
}

public struct WatchNavigationPayload: Codable, Hashable, Sendable {
    public let isActive: Bool
    public let destinationName: String
    public let travelMode: NavigationTravelMode
    public let direction: NavigationTurnDirection
    public let instruction: String
    public let currentRoadName: String?
    public let distanceToNextTurnMeters: Double
    public let remainingDistanceMeters: Double
    public let remainingSeconds: Double
    public let bearingDegrees: Double
    public let currentLocation: NavCoord?
    public let nextTurnLocation: NavCoord?
    public let destinationLocation: NavCoord?
    public let routePoints: [NavCoord]
    public let completedPointIndex: Int
    public let upcomingSteps: [WatchNavStepSummary]
    public let stepIndex: Int
    public let totalSteps: Int
    public let updatedAt: Date

    public init(
        isActive: Bool,
        destinationName: String,
        travelMode: NavigationTravelMode = .walking,
        direction: NavigationTurnDirection = .straight,
        instruction: String = "",
        currentRoadName: String? = nil,
        distanceToNextTurnMeters: Double = 0,
        remainingDistanceMeters: Double = 0,
        remainingSeconds: Double = 0,
        bearingDegrees: Double = 0,
        currentLocation: NavCoord? = nil,
        nextTurnLocation: NavCoord? = nil,
        destinationLocation: NavCoord? = nil,
        routePoints: [NavCoord] = [],
        completedPointIndex: Int = 0,
        upcomingSteps: [WatchNavStepSummary] = [],
        stepIndex: Int = 0,
        totalSteps: Int = 0,
        updatedAt: Date = Date()
    ) {
        self.isActive = isActive
        self.destinationName = destinationName
        self.travelMode = travelMode
        self.direction = direction
        self.instruction = instruction
        self.currentRoadName = currentRoadName
        self.distanceToNextTurnMeters = distanceToNextTurnMeters
        self.remainingDistanceMeters = remainingDistanceMeters
        self.remainingSeconds = remainingSeconds
        self.bearingDegrees = bearingDegrees
        self.currentLocation = currentLocation
        self.nextTurnLocation = nextTurnLocation
        self.destinationLocation = destinationLocation
        self.routePoints = routePoints
        self.completedPointIndex = completedPointIndex
        self.upcomingSteps = upcomingSteps
        self.stepIndex = stepIndex
        self.totalSteps = totalSteps
        self.updatedAt = updatedAt
    }

    public static func extractRoadName(from instruction: String) -> String? {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let markers = ["进入", "沿", "转入", "驶入", "onto ", "on "]
        for marker in markers {
            if let range = trimmed.range(of: marker, options: .caseInsensitive) {
                var tail = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                for stop in ["前行", "行驶", "直行", "步行", "骑行", "方向", "，", ",", "。", "后"] {
                    if let stopRange = tail.range(of: stop) {
                        tail = String(tail[..<stopRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                if tail.count >= 2 && tail.count <= 24 {
                    return tail
                }
            }
        }
        return nil
    }

    public static func formatMeters(_ meters: Double) -> String {
        let m = max(0, meters)
        if m < 1000 {
            let rounded = Int((m / 10.0).rounded()) * 10
            return "\(max(10, rounded)) 米"
        }
        let kmRounded = (m / 100.0).rounded() / 10.0
        return String(format: "%.1f 公里", kmRounded)
    }

    public static func formatETA(_ seconds: Double) -> String {
        let mins = max(1, Int((seconds / 60.0).rounded()))
        if mins >= 60 {
            let h = mins / 60
            let rem = mins % 60
            return rem == 0 ? "\(h)小时" : "\(h)小时\(rem)分"
        }
        return "\(mins) 分钟"
    }
}

public enum WatchBridgeMessage: Codable, Hashable, Sendable {
    case syncSummary(WatchSyncPayload)
    case requestRefresh
    case submitCheckIn(WatchCheckIn)
    case logWaterDelta(Int)
    case startWorkoutRemote(ExerciseMode)
    case liveWorkoutUpdate(LiveWorkoutState)
    case liveWorkoutEnded(UUID)
    case completedGuidedWorkout(GuidedWorkoutSession)
    case navigationUpdate(WatchNavigationPayload)
    case navigationEnded
    case alarmSync([SilentWatchAlarm])
    case alarmSyncAck(WatchAlarmSyncAck)
    case testWatchVibration
    case phoneNudge(String)
    case ping(Date)

    public static let payloadKey = "clearpulse_message_v1"
    public static let contextKey = "clearpulse_context_v1"
    public static let alarmsContextKey = "clearpulse_alarms_v1"
    public static let navContextKey = "clearpulse_nav_v1"

    public func encodedDictionary() -> [String: Any]? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(self) else { return nil }
        return [Self.payloadKey: data]
    }

    public static func decode(from dictionary: [String: Any]) -> WatchBridgeMessage? {
        guard let data = dictionary[Self.payloadKey] as? Data else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WatchBridgeMessage.self, from: data)
    }
}

// MARK: - Formatting Helpers

public enum DateKeyFormatter {
    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    public static func formatHoursMinutes(_ minutes: Double) -> String {
        let total = max(0, Int(minutes.rounded()))
        let h = total / 60
        let m = total % 60
        if h == 0 { return "\(m)分钟" }
        if m == 0 { return "\(h)小时" }
        return "\(h)小时\(m)分"
    }

    public static func formatShortHoursMinutes(_ minutes: Double) -> String {
        let total = max(0, Int(minutes.rounded()))
        let h = total / 60
        let m = total % 60
        if h == 0 { return "\(m)m" }
        return "\(h)h \(m)m"
    }

    public static func formatDurationSeconds(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    public static func formatClock(_ date: Date?) -> String {
        guard let date else { return "--:--" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    public static func formatShortDay(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M/d"
        return f.string(from: date)
    }

    public static func formatWeekday(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEE"
        return f.string(from: date)
    }
}
