import Foundation

// MARK: - 1. Precision Watch Disconnect Locator ("断连前一秒极精确定位")

public enum WatchDisconnectTrigger: String, Codable, Hashable, Sendable {
    case bluetoothLinkLost
    case watchReachabilityLost
    case manualCheckpoint

    public var displayName: String {
        switch self {
        case .bluetoothLinkLost: return "手表蓝牙断连"
        case .watchReachabilityLost: return "手表离开通信范围"
        case .manualCheckpoint: return "手动记位"
        }
    }

    public var symbolName: String {
        switch self {
        case .bluetoothLinkLost: return "antenna.radiowaves.left.and.right.slash"
        case .watchReachabilityLost: return "applewatch.slash"
        case .manualCheckpoint: return "mappin.and.ellipse"
        }
    }
}

public struct WatchDisconnectPin: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let disconnectedAt: Date
    public let locationCapturedAt: Date
    public let latitude: Double
    public let longitude: Double
    public let horizontalAccuracyMeters: Double
    public let verticalAccuracyMeters: Double?
    public let altitudeMeters: Double?
    public let floorLevel: Int?
    public var addressTitle: String
    public var addressDetail: String
    public let trigger: WatchDisconnectTrigger
    public var isRefinedPostDrop: Bool

    public init(
        id: UUID = UUID(),
        disconnectedAt: Date = Date(),
        locationCapturedAt: Date = Date(),
        latitude: Double,
        longitude: Double,
        horizontalAccuracyMeters: Double,
        verticalAccuracyMeters: Double? = nil,
        altitudeMeters: Double? = nil,
        floorLevel: Int? = nil,
        addressTitle: String = "正在解析精确地址…",
        addressDetail: String = "",
        trigger: WatchDisconnectTrigger = .bluetoothLinkLost,
        isRefinedPostDrop: Bool = false
    ) {
        self.id = id
        self.disconnectedAt = disconnectedAt
        self.locationCapturedAt = locationCapturedAt
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracyMeters = max(1, horizontalAccuracyMeters)
        self.verticalAccuracyMeters = verticalAccuracyMeters
        self.altitudeMeters = altitudeMeters
        self.floorLevel = floorLevel
        self.addressTitle = addressTitle
        self.addressDetail = addressDetail
        self.trigger = trigger
        self.isRefinedPostDrop = isRefinedPostDrop
    }

    public var secondsBeforeDisconnect: Double {
        max(0, disconnectedAt.timeIntervalSince(locationCapturedAt))
    }

    public var captureTimingLabel: String {
        if trigger == .manualCheckpoint {
            return "手动精准锁定"
        }
        let sec = secondsBeforeDisconnect
        if sec <= 2.0 {
            return String(format: "断连前 %.1f 秒锁定", max(0.3, sec))
        } else if sec < 60 {
            return "断连前 \(Int(sec.rounded())) 秒锁定"
        } else {
            return "断连前最后一次高精定位"
        }
    }

    public var precisionBadge: String {
        let acc = horizontalAccuracyMeters
        let formatted = acc < 10 ? String(format: "±%.1f 米", acc) : "±\(Int(acc.rounded())) 米"
        if acc <= 8 {
            return "\(formatted) · 极精准"
        } else if acc <= 20 {
            return "\(formatted) · 高精度"
        } else {
            return "\(formatted) · 常规"
        }
    }

    public var coordinateText: String {
        String(format: "%.6f, %.6f", latitude, longitude)
    }

    public var floorLabel: String? {
        guard let floorLevel else { return nil }
        if floorLevel < 0 {
            return "地下 \(abs(floorLevel)) 层"
        }
        return "\(floorLevel) 楼"
    }
}

/// Pure helper that selects the single best pre-disconnect fix from a rolling GPS buffer.
public struct PrecisionFixSample: Hashable, Sendable {
    public let timestamp: Date
    public let latitude: Double
    public let longitude: Double
    public let horizontalAccuracy: Double
    public let verticalAccuracy: Double?
    public let altitude: Double?
    public let floorLevel: Int?

    public init(
        timestamp: Date,
        latitude: Double,
        longitude: Double,
        horizontalAccuracy: Double,
        verticalAccuracy: Double? = nil,
        altitude: Double? = nil,
        floorLevel: Int? = nil
    ) {
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
        self.verticalAccuracy = verticalAccuracy
        self.altitude = altitude
        self.floorLevel = floorLevel
    }

    /// Selects the highest-precision GPS fix captured just before disconnect.
    /// Prefers valid fixes within 12 seconds prior to `disconnectTime`, minimizing `horizontalAccuracy + agePenalty`.
    public static func selectBestPreDisconnect(
        from samples: [PrecisionFixSample],
        disconnectTime: Date
    ) -> PrecisionFixSample? {
        let valid = samples.filter { $0.horizontalAccuracy > 0 && $0.timestamp <= disconnectTime.addingTimeInterval(0.5) }
        guard !valid.isEmpty else { return nil }

        let recentWindow = valid.filter { disconnectTime.timeIntervalSince($0.timestamp) <= 12.0 }
        let candidates = recentWindow.isEmpty ? valid : recentWindow

        return candidates.min { lhs, rhs in
            let ageL = max(0, disconnectTime.timeIntervalSince(lhs.timestamp))
            let ageR = max(0, disconnectTime.timeIntervalSince(rhs.timestamp))
            // Favor tight horizontal accuracy while gently preferring fixes closest to ~1 second before drop.
            let scoreL = lhs.horizontalAccuracy + ageL * 0.85
            let scoreR = rhs.horizontalAccuracy + ageR * 0.85
            return scoreL < scoreR
        }
    }
}

// MARK: - 2. One-Tap Silent Vibration-Only Watch Alarm ("手表纯震动静音闹钟")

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

    public var displayName: String {
        switch self {
        case .gentle: return "轻柔 3 波"
        case .standard: return "标准 5 波"
        case .strong: return "强力 8 波"
        }
    }

    public var shortTag: String {
        switch self {
        case .gentle: return "3波震动"
        case .standard: return "5波连震"
        case .strong: return "8波强震"
        }
    }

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
        label: String = "静音震动起床",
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

    public func countdownText(from now: Date = Date(), calendar: Calendar = .current) -> String {
        guard isEnabled, let target = nextFireDate(after: now, calendar: calendar) else {
            return "已关闭"
        }
        let secs = max(0, target.timeIntervalSince(now))
        let mins = max(1, Int((secs / 60.0).rounded()))
        if mins < 60 {
            return "\(mins) 分钟后纯震动"
        }
        let hours = mins / 60
        let rem = mins % 60
        if hours < 24 {
            return rem == 0 ? "\(hours) 小时后纯震动" : "\(hours) 小时 \(rem) 分后纯震动"
        }
        let days = hours / 24
        return "\(days) 天后纯震动"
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
