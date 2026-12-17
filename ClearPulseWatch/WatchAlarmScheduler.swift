import Foundation
import UserNotifications
import WatchKit

/// Schedules pure-vibration, zero-sound alarms natively on Apple Watch SE 2 using
/// the bundled digital-silence `silent_haptic.wav` notification sound + multi-wave bursts
/// + continuous in-app Taptic Engine wake pulses when foregrounded.
@MainActor
final class WatchAlarmScheduler: NSObject, ObservableObject {
    @Published private(set) var alarms: [SilentWatchAlarm] = []
    @Published private(set) var isAuthorized: Bool = false
    @Published var activeRingingAlarm: SilentWatchAlarm?

    var onSyncAck: ((WatchAlarmSyncAck) -> Void)?

    static let categoryIdentifier = "CLEARPULSE_SILENT_ALARM"
    static let dismissActionIdentifier = "CLEARPULSE_ALARM_DISMISS"
    static let snoozeActionIdentifier = "CLEARPULSE_ALARM_SNOOZE"
    private static let watchPrefix = "clearpulse.watch.silentalarm."
    private let cacheKey = "clearpulse_watch_alarms_v1"

    private var ringingTimer: Timer?

    override init() {
        super.init()
        loadCachedAlarms()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerCategories()
        Task { await requestAndApplyCurrentAlarms() }
    }

    func requestAndApplyCurrentAlarms() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        isAuthorized = granted
        await rescheduleAllWatchNotifications()
        sendAck()
    }

    func applySyncedAlarms(_ incoming: [SilentWatchAlarm]) {
        alarms = incoming.sorted { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
        saveCachedAlarms(alarms)
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                isAuthorized = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            } else {
                isAuthorized = (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional)
            }
            await rescheduleAllWatchNotifications()
            sendAck()
        }
    }

    func toggleLocalAlarm(id: UUID) {
        guard let idx = alarms.firstIndex(where: { $0.id == id }) else { return }
        alarms[idx].isEnabled.toggle()
        saveCachedAlarms(alarms)
        WKInterfaceDevice.current().play(.click)
        Task {
            await rescheduleAllWatchNotifications()
            sendAck()
        }
    }

    func addQuickWatchNap(minutes: Int) {
        let target = Date().addingTimeInterval(TimeInterval(minutes * 60))
        let comps = Calendar.current.dateComponents([.hour, .minute], from: target)
        let nap = SilentWatchAlarm(
            hour: comps.hour ?? 12,
            minute: comps.minute ?? 0,
            label: "小睡 \(minutes) 分钟",
            isEnabled: true,
            repeatRule: .once,
            intensity: .standard,
            oneShotTargetDate: target
        )
        alarms.append(nap)
        alarms.sort { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
        saveCachedAlarms(alarms)
        WKInterfaceDevice.current().play(.success)
        Task {
            await rescheduleAllWatchNotifications()
            sendAck()
        }
    }

    /// Plays an immediate zero-sound multi-pulse Taptic Engine vibration test directly on wrist.
    func playTestVibrationBurst() {
        Task {
            for idx in 0..<4 {
                WKInterfaceDevice.current().play(idx % 2 == 0 ? .notification : .retry)
                try? await Task.sleep(nanoseconds: 420_000_000)
            }
        }
    }

    func startForegroundSilentRinging(for alarm: SilentWatchAlarm) {
        activeRingingAlarm = alarm
        ringingTimer?.invalidate()
        WKInterfaceDevice.current().play(.notification)
        ringingTimer = Timer.scheduledTimer(withTimeInterval: 1.35, repeats: true) { _ in
            WKInterfaceDevice.current().play(.notification)
        }
    }

    func stopForegroundRinging(snoozeMinutes: Int? = nil) {
        let ringing = activeRingingAlarm
        ringingTimer?.invalidate()
        ringingTimer = nil
        activeRingingAlarm = nil
        WKInterfaceDevice.current().play(.success)

        if let ringing {
            cancelRemainingWaves(for: ringing.id)
            if let snoozeMinutes {
                scheduleSnoozeBurst(for: ringing, minutes: snoozeMinutes)
            }
        }
    }

    private func sendAck() {
        let enabledIds = alarms.filter(\.isEnabled).map(\.id)
        onSyncAck?(WatchAlarmSyncAck(
            syncedAlarmIds: enabledIds,
            watchNotificationsAuthorized: isAuthorized,
            updatedAt: Date()
        ))
    }

    private func registerCategories() {
        let dismiss = UNNotificationAction(
            identifier: Self.dismissActionIdentifier,
            title: "我醒了",
            options: [.destructive]
        )
        let snooze = UNNotificationAction(
            identifier: Self.snoozeActionIdentifier,
            title: "再睡 5 分钟",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [dismiss, snooze],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    private func rescheduleAllWatchNotifications() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let staleIds = pending.map(\.identifier).filter { $0.hasPrefix(Self.watchPrefix) }
        if !staleIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: staleIds)
        }

        guard isAuthorized else { return }

        let now = Date()
        let calendar = Calendar.current
        // Respect watchOS 64 pending local notification quota strictly (cap at 56)
        var budgetRemaining = 56

        for alarm in alarms where alarm.isEnabled {
            guard budgetRemaining > 0 else { break }

            switch alarm.repeatRule {
            case .once:
                guard let fireDate = alarm.nextFireDate(after: now, calendar: calendar) else { continue }
                let waves = min(alarm.intensity.burstCount, budgetRemaining)
                for wave in 0..<waves {
                    let waveDate = fireDate.addingTimeInterval(TimeInterval(wave * alarm.intensity.intervalSeconds))
                    guard waveDate > now else { continue }
                    let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: waveDate)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                    let req = makeSilentRequest(alarm: alarm, wave: wave, totalWaves: waves, trigger: trigger, suffix: "once.w\(wave)")
                    try? await center.add(req)
                    budgetRemaining -= 1
                }

            case .daily:
                let waves = min(alarm.intensity.burstCount, budgetRemaining)
                for wave in 0..<waves {
                    let offsetSeconds = wave * alarm.intensity.intervalSeconds
                    let totalMinutes = alarm.hour * 60 + alarm.minute + (offsetSeconds / 60)
                    let remSeconds = offsetSeconds % 60
                    var comps = DateComponents()
                    comps.hour = (totalMinutes / 60) % 24
                    comps.minute = totalMinutes % 60
                    comps.second = remSeconds
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                    let req = makeSilentRequest(alarm: alarm, wave: wave, totalWaves: waves, trigger: trigger, suffix: "daily.w\(wave)")
                    try? await center.add(req)
                    budgetRemaining -= 1
                }

            case .weekdays:
                // 5 weekdays (Mon=2...Fri=6): allocate up to 3 waves per weekday within remaining quota
                let wavesPerDay = min(max(1, min(alarm.intensity.burstCount, 3)), max(1, budgetRemaining / 5))
                for weekday in 2...6 {
                    for wave in 0..<wavesPerDay {
                        guard budgetRemaining > 0 else { break }
                        let offsetSeconds = wave * alarm.intensity.intervalSeconds
                        let totalMinutes = alarm.hour * 60 + alarm.minute + (offsetSeconds / 60)
                        let remSeconds = offsetSeconds % 60
                        var comps = DateComponents()
                        comps.weekday = weekday
                        comps.hour = (totalMinutes / 60) % 24
                        comps.minute = totalMinutes % 60
                        comps.second = remSeconds
                        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                        let req = makeSilentRequest(alarm: alarm, wave: wave, totalWaves: wavesPerDay, trigger: trigger, suffix: "wd\(weekday).w\(wave)")
                        try? await center.add(req)
                        budgetRemaining -= 1
                    }
                }
            }
        }
    }

    private func makeSilentRequest(
        alarm: SilentWatchAlarm,
        wave: Int,
        totalWaves: Int,
        trigger: UNNotificationTrigger,
        suffix: String
    ) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "⏰ \(alarm.label)"
        content.subtitle = "纯震动 · 静音叫醒"
        content.body = wave == 0
            ? "\(alarm.timeString) · 抬腕轻点「我醒了」停止连震"
            : "\(alarm.timeString) · 第 \(wave + 1)/\(totalWaves) 波腕部震动"
        // Digital-zero WAV triggers Watch Taptic Engine haptic pulse with ZERO speaker audio
        content.sound = UNNotificationSound(named: UNNotificationSoundName("silent_haptic.wav"))
        content.categoryIdentifier = Self.categoryIdentifier
        content.interruptionLevel = .timeSensitive
        content.userInfo = [
            "alarmId": alarm.id.uuidString,
            "alarmLabel": alarm.label,
            "alarmHour": alarm.hour,
            "alarmMinute": alarm.minute
        ]
        return UNNotificationRequest(
            identifier: "\(Self.watchPrefix)\(alarm.id.uuidString).\(suffix)",
            content: content,
            trigger: trigger
        )
    }

    private func cancelRemainingWaves(for alarmId: UUID) {
        let prefix = "\(Self.watchPrefix)\(alarmId.uuidString)."
        Task {
            let center = UNUserNotificationCenter.current()
            let requests = await center.pendingNotificationRequests()
            let ids = requests.map(\.identifier).filter { $0.hasPrefix(prefix) && !$0.contains(".daily.") && !$0.contains(".wd") }
            if !ids.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: ids)
            }
            let delivered = await center.deliveredNotifications()
            let deliveredIds = delivered.map(\.request.identifier).filter { $0.hasPrefix(prefix) }
            if !deliveredIds.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: deliveredIds)
            }
        }
    }

    private func scheduleSnoozeBurst(for alarm: SilentWatchAlarm, minutes: Int) {
        let center = UNUserNotificationCenter.current()
        let baseDate = Date().addingTimeInterval(TimeInterval(minutes * 60))
        let calendar = Calendar.current
        for wave in 0..<3 {
            let fire = baseDate.addingTimeInterval(TimeInterval(wave * 8))
            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = makeSilentRequest(alarm: alarm, wave: wave, totalWaves: 3, trigger: trigger, suffix: "snooze.w\(wave)")
            center.add(req)
        }
    }

    private func loadCachedAlarms() {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([SilentWatchAlarm].self, from: data) {
            alarms = decoded
        }
    }

    private func saveCachedAlarms(_ value: [SilentWatchAlarm]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }
}

extension WatchAlarmScheduler: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let userInfo = notification.request.content.userInfo
        let alarmIdStr = userInfo["alarmId"] as? String
        let label = (userInfo["alarmLabel"] as? String) ?? "静音震动闹钟"
        let hour = (userInfo["alarmHour"] as? Int) ?? Calendar.current.component(.hour, from: Date())
        let minute = (userInfo["alarmMinute"] as? Int) ?? Calendar.current.component(.minute, from: Date())

        await MainActor.run { [weak self] in
            guard let self else { return }
            let matched = alarmIdStr.flatMap(UUID.init(uuidString:)).flatMap { id in
                self.alarms.first(where: { $0.id == id })
            } ?? SilentWatchAlarm(hour: hour, minute: minute, label: label)
            self.startForegroundSilentRinging(for: matched)
        }
        return [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionId = response.actionIdentifier
        let userInfo = response.request.content.userInfo
        let alarmIdStr = userInfo["alarmId"] as? String
        let label = (userInfo["alarmLabel"] as? String) ?? "静音震动闹钟"
        let hour = (userInfo["alarmHour"] as? Int) ?? Calendar.current.component(.hour, from: Date())
        let minute = (userInfo["alarmMinute"] as? Int) ?? Calendar.current.component(.minute, from: Date())

        await MainActor.run { [weak self] in
            guard let self else { return }
            let matched = alarmIdStr.flatMap(UUID.init(uuidString:)).flatMap { id in
                self.alarms.first(where: { $0.id == id })
            } ?? SilentWatchAlarm(hour: hour, minute: minute, label: label)

            if actionId == Self.dismissActionIdentifier {
                self.cancelRemainingWaves(for: matched.id)
                self.stopForegroundRinging(snoozeMinutes: nil)
            } else if actionId == Self.snoozeActionIdentifier {
                self.cancelRemainingWaves(for: matched.id)
                self.scheduleSnoozeBurst(for: matched, minutes: 5)
                WKInterfaceDevice.current().play(.click)
            } else {
                // User tapped the alert banner itself -> open full-screen ringing control
                self.startForegroundSilentRinging(for: matched)
            }
        }
    }
}
