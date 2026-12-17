import Foundation

// MARK: - Silent Vibration-Only Watch Alarms

public enum AlarmRepeatRule: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
    case once
    case weekdays
    case daily

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .once: return "仅一次"
        case .weekdays: return "工作日"
        case .daily: return "每天"
        }
    }
}

public enum AlarmVibrationIntensity: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
    case gentle
    case standard
    case strong

    public var id: String { rawValue }

    public var burstCount: Int {
        switch self {
        case .gentle: return 3
        case .standard: return 5
        case .strong: return 8
        }
    }

    public var intervalSeconds: Int {
        switch self {
        case .gentle: return 9
        case .standard: return 8
        case .strong: return 7
        }
    }
}

public struct SilentWatchAlarm: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var hour: Int
    public var minute: Int
    public var label: String
    public var isEnabled: Bool
    public var repeatRule: AlarmRepeatRule
    public var intensity: AlarmVibrationIntensity
    public var oneShotTargetDate: Date?
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        hour: Int,
        minute: Int,
        label: String = "震动定时",
        isEnabled: Bool = true,
        repeatRule: AlarmRepeatRule = .once,
        intensity: AlarmVibrationIntensity = .standard,
        oneShotTargetDate: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.hour = min(23, max(0, hour))
        self.minute = min(59, max(0, minute))
        self.label = label
        self.isEnabled = isEnabled
        self.repeatRule = repeatRule
        self.intensity = intensity
        self.oneShotTargetDate = oneShotTargetDate
        self.createdAt = createdAt
    }

    public var timeString: String {
        String(format: "%02d:%02d", hour, minute)
    }

    public func nextFireDate(after now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard isEnabled else { return nil }
        switch repeatRule {
        case .once:
            if let explicit = oneShotTargetDate, explicit > now {
                return explicit
            }
            var comps = calendar.dateComponents([.year, .month, .day], from: now)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            guard let todayCandidate = calendar.date(from: comps) else { return nil }
            if todayCandidate > now.addingTimeInterval(5) {
                return todayCandidate
            }
            return calendar.date(byAdding: .day, value: 1, to: todayCandidate)

        case .daily:
            var comps = calendar.dateComponents([.year, .month, .day], from: now)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            guard let todayCandidate = calendar.date(from: comps) else { return nil }
            if todayCandidate > now.addingTimeInterval(5) {
                return todayCandidate
            }
            return calendar.date(byAdding: .day, value: 1, to: todayCandidate)

        case .weekdays:
            for offset in 0...7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                let weekday = calendar.component(.weekday, from: day)
                guard (2...6).contains(weekday) else { continue }
                var comps = calendar.dateComponents([.year, .month, .day], from: day)
                comps.hour = hour
                comps.minute = minute
                comps.second = 0
                if let candidate = calendar.date(from: comps), candidate > now.addingTimeInterval(5) {
                    return candidate
                }
            }
            return nil
        }
    }

    public func shortCountdown(from now: Date = Date(), calendar: Calendar = .current) -> String {
        guard isEnabled, let target = nextFireDate(after: now, calendar: calendar) else {
            return repeatRule.displayName
        }
        let secs = max(0, target.timeIntervalSince(now))
        let mins = max(1, Int((secs / 60.0).rounded()))
        if mins < 60 {
            return "\(mins)分钟后"
        }
        let hours = mins / 60
        let rem = mins % 60
        if hours < 24 {
            return rem == 0 ? "\(hours)小时后" : "\(hours)时\(rem)分后"
        }
        return repeatRule.displayName
    }
}

public struct WatchAlarmSyncAck: Codable, Hashable, Sendable {
    public let syncedAlarmIds: [UUID]
    public let watchNotificationsAuthorized: Bool
    public let updatedAt: Date

    public init(
        syncedAlarmIds: [UUID],
        watchNotificationsAuthorized: Bool,
        updatedAt: Date = Date()
    ) {
        self.syncedAlarmIds = syncedAlarmIds
        self.watchNotificationsAuthorized = watchNotificationsAuthorized
        self.updatedAt = updatedAt
    }
}
