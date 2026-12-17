import Foundation
import UIKit
import UserNotifications

/// Manages minimalist multiple silent vibration-only alarms pushed from iPhone to Apple Watch.
@MainActor
final class SilentAlarmManager: NSObject, ObservableObject {
    @Published private(set) var alarms: [SilentWatchAlarm] = []
    @Published private(set) var watchSyncedAlarmIds: Set<UUID> = []
    @Published private(set) var watchNotificationsAuthorized: Bool = false
    @Published private(set) var phoneNotificationsAuthorized: Bool = false
    @Published var transientToast: String?

    var onAlarmsChanged: (([SilentWatchAlarm]) -> Void)?
    var onPushAlarmsToWatch: (([SilentWatchAlarm]) -> Void)?
    var onTestWatchVibration: (() -> Void)?

    static let categoryIdentifier = "CLEARPULSE_SILENT_ALARM"
    static let dismissActionIdentifier = "CLEARPULSE_ALARM_DISMISS"
    static let snoozeActionIdentifier = "CLEARPULSE_ALARM_SNOOZE"
    private static let phonePrefix = "clearpulse.phone.silentalarm."
    private var toastTask: Task<Void, Never>?

    override init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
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
            SilentWatchAlarm(hour: 7, minute: 30, label: "震动定时", isEnabled: true, repeatRule: .weekdays, intensity: .standard),
            SilentWatchAlarm(hour: 13, minute: 20, label: "震动定时", isEnabled: true, repeatRule: .once, intensity: .standard),
            SilentWatchAlarm(hour: 22, minute: 30, label: "震动定时", isEnabled: false, repeatRule: .daily, intensity: .standard)
        ]
        watchSyncedAlarmIds = Set(alarms.filter(\.isEnabled).map(\.id))
        watchNotificationsAuthorized = true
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
    func addQuickRelativeAlarm(minutesFromNow: Int) -> SilentWatchAlarm {
        let target = Date().addingTimeInterval(TimeInterval(max(1, minutesFromNow) * 60))
        let comps = Calendar.current.dateComponents([.hour, .minute], from: target)
        let alarm = SilentWatchAlarm(
            hour: comps.hour ?? 7,
            minute: comps.minute ?? 30,
            label: "震动定时",
            isEnabled: true,
            repeatRule: .once,
            intensity: .standard,
            oneShotTargetDate: target
        )
        showToast("已定 \(alarm.timeString)")
        return commitNewAlarm(alarm)
    }

    @discardableResult
    func addFixedTimeAlarm(hour: Int, minute: Int, repeatRule: AlarmRepeatRule) -> SilentWatchAlarm {
        let alarm = SilentWatchAlarm(
            hour: hour,
            minute: minute,
            label: "震动定时",
            isEnabled: true,
            repeatRule: repeatRule,
            intensity: .standard
        )
        showToast("已定 \(alarm.timeString)")
        return commitNewAlarm(alarm)
    }

    func updateAlarm(id: UUID, hour: Int, minute: Int, repeatRule: AlarmRepeatRule) {
        guard let idx = alarms.firstIndex(where: { $0.id == id }) else { return }
        alarms[idx].hour = hour
        alarms[idx].minute = minute
        alarms[idx].repeatRule = repeatRule
        alarms[idx].isEnabled = true
        alarms[idx].oneShotTargetDate = nil
        alarms.sort { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
        watchSyncedAlarmIds.remove(id)
        onAlarmsChanged?(alarms)
        onPushAlarmsToWatch?(alarms)
        reschedulePhoneFallbacks()
        showToast("已更新 \(String(format: "%02d:%02d", hour, minute))")
    }

    private func commitNewAlarm(_ alarm: SilentWatchAlarm) -> SilentWatchAlarm {
        requestNotificationPermission()
        alarms.append(alarm)
        alarms.sort { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
        onAlarmsChanged?(alarms)
        onPushAlarmsToWatch?(alarms)
        reschedulePhoneFallbacks()
        return alarm
    }

    func toggleAlarm(id: UUID) {
        guard let idx = alarms.firstIndex(where: { $0.id == id }) else { return }
        alarms[idx].isEnabled.toggle()
        if alarms[idx].isEnabled && alarms[idx].repeatRule == .once {
            alarms[idx].oneShotTargetDate = nil
            alarms[idx].oneShotTargetDate = alarms[idx].nextFireDate(after: Date())
        }
        watchSyncedAlarmIds.remove(id)
        onAlarmsChanged?(alarms)
        onPushAlarmsToWatch?(alarms)
        reschedulePhoneFallbacks()
    }

    func deleteAlarm(id: UUID) {
        alarms.removeAll { $0.id == id }
        watchSyncedAlarmIds.remove(id)
        onAlarmsChanged?(alarms)
        onPushAlarmsToWatch?(alarms)
        reschedulePhoneFallbacks()
    }

    /// Triggers real vibration feedback:
    /// - If Apple Watch app is currently open (`watchReachable`), sends immediate Taptic Engine pulse to Watch.
    /// - Otherwise schedules a 4-second local silent-haptic alert so locking the iPhone delivers a real wrist buzz on Apple Watch!
    func testVibration(watchReachable: Bool) {
        let feedback = UINotificationFeedbackGenerator()
        feedback.notificationOccurred(.success)
        onTestWatchVibration?()

        if watchReachable {
            showToast("手表正在震动")
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            self.phoneNotificationsAuthorized = granted
            guard granted else {
                self.showToast("请先允许通知权限")
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "⏰ 震动测试"
            content.body = "Apple Watch 纯震动提醒"
            content.sound = UNNotificationSound(named: UNNotificationSoundName("silent_haptic.wav"))
            content.interruptionLevel = .timeSensitive
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 4, repeats: false)
            let req = UNNotificationRequest(identifier: "clearpulse.phone.testvibe", content: content, trigger: trigger)
            try? await center.add(req)
            self.showToast("4秒后震动 · 请现在锁屏感受手表震动")
        }
    }

    func handleWatchAck(_ ack: WatchAlarmSyncAck) {
        watchSyncedAlarmIds = Set(ack.syncedAlarmIds)
        watchNotificationsAuthorized = ack.watchNotificationsAuthorized
        reschedulePhoneFallbacks()
    }

    func isWatchConfirmed(_ alarm: SilentWatchAlarm) -> Bool {
        watchSyncedAlarmIds.contains(alarm.id) && watchNotificationsAuthorized
    }

    private func showToast(_ text: String) {
        toastTask?.cancel()
        transientToast = text
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled, self?.transientToast == text {
                self?.transientToast = nil
            }
        }
    }

    private func registerCategories() {
        let dismiss = UNNotificationAction(
            identifier: Self.dismissActionIdentifier,
            title: "关闭",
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
    /// When iPhone is locked while wearing Apple Watch, iOS mirrors these directly to the Watch wrist.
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
                if self.isWatchConfirmed(alarm) { continue }
                guard let fireDate = alarm.nextFireDate(after: now) else { continue }
                let waves = min(alarm.intensity.burstCount, 4)
                for wave in 0..<waves {
                    guard scheduledCount < 32 else { break }
                    let triggerDate = fireDate.addingTimeInterval(TimeInterval(wave * alarm.intensity.intervalSeconds))
                    guard triggerDate > now else { continue }
                    let content = UNMutableNotificationContent()
                    content.title = "⏰ \(alarm.timeString)"
                    content.body = "震动定时"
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

extension SilentAlarmManager: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
