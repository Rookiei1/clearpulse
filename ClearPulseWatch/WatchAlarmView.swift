import SwiftUI

struct WatchAlarmView: View {
    @ObservedObject var scheduler: WatchAlarmScheduler

    private let mint = Color(red: 0.10, green: 0.78, blue: 0.70)
    private let indigo = Color(red: 0.45, green: 0.54, blue: 0.98)

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: "iphone.radiowaves.left.and.right")
                        .font(.system(size: 11))
                        .foregroundStyle(mint)
                    Text("纯震动闹钟")
                        .font(.system(size: 13, weight: .bold))
                    Spacer()
                    Text("不响铃")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(mint)
                }
                .padding(.horizontal, 4)

                if scheduler.alarms.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "alarm.waves.left.and.right")
                            .font(.system(size: 24))
                            .foregroundStyle(mint)
                        Text("在手机一键订闹钟")
                            .font(.system(size: 12, weight: .semibold))
                        Text("到点手腕连震叫醒，绝不响铃")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.vertical, 10)
                } else {
                    ForEach(scheduler.alarms) { alarm in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(alarm.timeString)
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(alarm.isEnabled ? .white : .secondary)
                                Text("\(alarm.label) · \(alarm.intensity.shortTag)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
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
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                HStack(spacing: 6) {
                    Button {
                        scheduler.addQuickWatchNap(minutes: 10)
                    } label: {
                        Text("+10分小睡")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(indigo)

                    Button {
                        scheduler.playTestVibrationBurst()
                    } label: {
                        Text("试震")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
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
                        .frame(width: 58, height: 58)
                        .scaleEffect(pulse)
                    Image(systemName: "alarm.waves.left.and.right.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(mint)
                }

                Text(alarm.timeString)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()

                Text("\(alarm.label) · 仅震动")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Button {
                    scheduler.stopForegroundRinging(snoozeMinutes: nil)
                } label: {
                    Text("我醒了")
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
