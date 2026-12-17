import Foundation
import UserNotifications

/// Manages one-tap silent vibration-only alarms created on iPhone and pushed to Apple Watch.
/// Uses the bundled pure-silence `silent_haptic.wav` trigger so Apple Watch vibrates cleanly
/// on wrist with zero audible sound even if Watch Silent Mode was accidentally left off.
@MainActor
final class SilentAlarmManager: NSObject, ObservableObject {
    @Published private(set) var alarms: [SilentWatchAlarm] = []
    @Published private(set) var watchSyncedAlarmIds: Set<UUID> = []
    @Published private(set) var watchNotificationsAuthorized: Bool = false
    @Published private(set) var phoneNotificationsAuthorized: Bool = false
    @Published private(set) var lastSyncNote: String = "一键添加，手表仅震动叫醒、绝不响铃"

    var onAlarmsChanged: (([SilentWatchAlarm]) -> Void)?
    var onPushAlarmsToWatch: (([SilentWatchAlarm]) -> Void)?
    var onTestWatchVibration: (() -> Void)?

    static let categoryIdentifier = "CLEARPULSE_SILENT_ALARM"
    static let dismissActionIdentifier = "CLEARPULSE_ALARM_DISMISS"
    static let snoozeActionIdentifier = "CLEARPULSE_ALARM_SNOOZE"
    private static let phonePrefix = "clearpulse.phone.silentalarm."

    override init() {
        super.init()
        registerCategories()
        Task { await refreshAuthorizationStatus() }
    }

    func restore(alarms: [SilentWatchAlarm]) {
        self.alarms = alarms.sorted { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
        reschedulePhoneFallbacks()
    }

    func loadDemoAlarmsIfEmpty() {
        guard alarms.isEmpty else { return }
        alarms = [
            SilentWatchAlarm(
                hour: 7,
                minute: 30,
                label: "静音震动起床",
                isEnabled: true,
                repeatRule: .weekdays,
                intensity: .standard
            ),
            SilentWatchAlarm(
                hour: 13,
                minute: 20,
                label: "午休震动叫醒",
                isEnabled: true,
                repeatRule: .once,
                intensity: .gentle
            )
        ]
        watchSyncedAlarmIds = Set(alarms.map(\.id))
        watchNotificationsAuthorized = true
        lastSyncNote = "已同步至 Apple Watch · 纯震动不响铃"
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Task { @MainActor [weak self] in
                self?.phoneNotificationsAuthorized = granted
                if granted {
                    self?.reschedulePhoneFallbacks()
                }
            }
        }
    }

    func refreshAuthorizationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        phoneNotificationsAuthorized = (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional)
    }

    @discardableResult
    func addQuickRelativeAlarm(minutesFromNow: Int, label: String, intensity: AlarmVibrationIntensity = .standard) -> SilentWatchAlarm {
        let target = Date().addingTimeInterval(TimeInterval(max(1, minutesFromNow) * 60))
        let comps = Calendar.current.dateComponents([.hour, .minute], from: target)
        let alarm = SilentWatchAlarm(
            hour: comps.hour ?? 7,
            minute: comps.minute ?? 30,
            label: label,
            isEnabled: true,
            repeatRule: .once,
            intensity: intensity,
            oneShotTargetDate: target
        )
        return commitNewAlarm(alarm)
    }

    @discardableResult
    func addFixedTimeAlarm(
        hour: Int,
        minute: Int,
        label: String,
        repeatRule: AlarmRepeatRule,
        intensity: AlarmVibrationIntensity
    ) -> SilentWatchAlarm {
        let alarm = SilentWatchAlarm(
            hour: hour,
            minute: minute,
            label: label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "静音震动闹钟" : label,
            isEnabled: true,
            repeatRule: repeatRule,
            intensity: intensity
        )
        return commitNewAlarm(alarm)
    }

    private func commitNewAlarm(_ alarm: SilentWatchAlarm) -> SilentWatchAlarm {
        requestNotificationPermission()
        alarms.append(alarm)
        alarms.sort { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
        onAlarmsChanged?(alarms)
        onPushAlarmsToWatch?(alarms)
        reschedulePhoneFallbacks()
        lastSyncNote = "已推送 \(alarm.timeString) 纯震动闹钟至手表"
        return alarm
    }

    func toggleAlarm(id: UUID) {
        guard let idx = alarms.firstIndex(where: { $0.id == id }) else { return }
        alarms[idx].isEnabled.toggle()
        if alarms[idx].isEnabled && alarms[idx].repeatRule == .once {
            // Recompute next future target date
            alarms[idx].oneShotTargetDate = nil
            alarms[idx].oneShotTargetDate = alarms[idx].nextFireDate(after: Date())
        }
        watchSyncedAlarmIds.remove(id)
        onAlarmsChanged?(alarms)
        onPushAlarmsToWatch?(alarms)
        reschedulePhoneFallbacks()
        lastSyncNote = alarms[idx].isEnabled ? "已开启并同步至手表" : "已关闭并取消手表震动"
    }

    func deleteAlarm(id: UUID) {
        alarms.removeAll { $0.id == id }
        watchSyncedAlarmIds.remove(id)
        onAlarmsChanged?(alarms)
        onPushAlarmsToWatch?(alarms)
        reschedulePhoneFallbacks()
        lastSyncNote = "已删除并同步取消手表震动"
    }

    func testWatchVibrationNow() {
        onTestWatchVibration?()
        lastSyncNote = "已发送手表试震指令（静音仅震动）"
    }

    func handleWatchAck(_ ack: WatchAlarmSyncAck) {
        watchSyncedAlarmIds = Set(ack.syncedAlarmIds)
        watchNotificationsAuthorized = ack.watchNotificationsAuthorized
        // Cancel iPhone fallback mirrors for alarms confirmed scheduled natively on Watch so it never double-buzzes
        reschedulePhoneFallbacks()
        if ack.watchNotificationsAuthorized {
            lastSyncNote = "手表已就绪 · \(ack.syncedAlarmIds.count) 个纯震动闹钟独立生效"
        } else {
            lastSyncNote = "请在手表上允许「清律」通知以启用独立震动"
        }
    }

    func isWatchConfirmed(_ alarm: SilentWatchAlarm) -> Bool {
        watchSyncedAlarmIds.contains(alarm.id) && watchNotificationsAuthorized
    }

    private func registerCategories() {
        let dismiss = UNNotificationAction(
            identifier: Self.dismissActionIdentifier,
            title: "我醒了（停止震动）",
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

    /// Schedules silent-haptic fallback notifications on iPhone ONLY for enabled alarms not yet acknowledged by Watch.
    /// When iPhone is locked and user wears Apple Watch, iOS mirrors these silent-haptic alerts directly to the Watch wrist.
    private func reschedulePhoneFallbacks() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let center = UNUserNotificationCenter.current()
            let existing = await center.pendingNotificationRequests()
            let staleIds = existing.map(\.identifier).filter { $0.hasPrefix(Self.phonePrefix) }
            if !staleIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: staleIds)
            }
            let now = Date()
            var scheduledCount = 0
            for alarm in self.alarms where alarm.isEnabled {
                // If Watch natively scheduled & acknowledged it, skip phone duplicate!
                if self.isWatchConfirmed(alarm) { continue }
                guard let fireDate = alarm.nextFireDate(after: now) else { continue }
                let waves = min(alarm.intensity.burstCount, 4)
                for wave in 0..<waves {
                    guard scheduledCount < 32 else { break }
                    let triggerDate = fireDate.addingTimeInterval(TimeInterval(wave * alarm.intensity.intervalSeconds))
                    guard triggerDate > now else { continue }
                    let content = UNMutableNotificationContent()
                    content.title = "⏰ \(alarm.label)（纯震动）"
                    content.body = wave == 0
                        ? "\(alarm.timeString) · 手表静音震动叫醒"
                        : "\(alarm.timeString) · 第 \(wave + 1)/\(waves) 波震动提醒"
                    content.sound = UNNotificationSound(named: UNNotificationSoundName("silent_haptic.wav"))
                    content.categoryIdentifier = Self.categoryIdentifier
                    content.interruptionLevel = .timeSensitive
                    content.userInfo = ["alarmId": alarm.id.uuidString]

                    let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: triggerDate)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                    let id = "\(Self.phonePrefix)\(alarm.id.uuidString).w\(wave)"
                    try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                    scheduledCount += 1
                }
            }
        }
    }
}
