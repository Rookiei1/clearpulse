import SwiftUI

struct WatchAlarmView: View {
    @ObservedObject var scheduler: WatchAlarmScheduler

    private let mint = Color(red: 0.10, green: 0.78, blue: 0.70)
    private let indigo = Color(red: 0.45, green: 0.54, blue: 0.98)

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Text("闹钟")
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    Button("试震") {
                        scheduler.playTestVibrationBurst()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(mint)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 4)

                if scheduler.alarms.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "alarm")
                            .font(.system(size: 24))
                            .foregroundStyle(mint)
                        Text("暂无定时")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12)
                } else {
                    ForEach(scheduler.alarms) { alarm in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(alarm.timeString)
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(alarm.isEnabled ? .white : .secondary)
                                Text(alarm.repeatRule.displayName)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                scheduler.toggleLocalAlarm(id: alarm.id)
                            } label: {
                                Image(systemName: alarm.isEnabled ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(alarm.isEnabled ? mint : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                HStack(spacing: 6) {
                    Button("+10分") {
                        scheduler.addQuickWatchNap(minutes: 10)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(indigo)

                    Button("+20分") {
                        scheduler.addQuickWatchNap(minutes: 20)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 4)
        }
    }
}

/// Full-screen pure-vibration wake screen displayed when an alarm triggers while ClearPulse Watch is open.
struct WatchAlarmRingingView: View {
    let alarm: SilentWatchAlarm
    @ObservedObject var scheduler: WatchAlarmScheduler

    private let mint = Color(red: 0.10, green: 0.78, blue: 0.70)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
            let pulse = 0.88 + 0.18 * abs(sin(timeline.date.timeIntervalSinceReferenceDate * 4.5))
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .stroke(mint.opacity(0.35), lineWidth: 4)
                        .frame(width: 54, height: 54)
                        .scaleEffect(pulse)
                    Image(systemName: "alarm.waves.left.and.right.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(mint)
                }

                Text(alarm.timeString)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()

                Button {
                    scheduler.stopForegroundRinging(snoozeMinutes: nil)
                } label: {
                    Text("关闭")
                        .font(.system(size: 14, weight: .bold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(mint)

                Button {
                    scheduler.stopForegroundRinging(snoozeMinutes: 5)
                } label: {
                    Text("再睡 5 分钟")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 8)
        }
    }
}
