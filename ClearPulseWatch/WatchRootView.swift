import SwiftUI

/// Streamlined Apple Watch SE 2 interface focused purely on what the Watch excels at:
/// 1) Real-time road & route navigation
/// 2) Live workout sensor detector (heart rate, calories, motion rep count synced to iPhone)
/// 3) Silent wrist vibration alarms
struct WatchRootView: View {
    @ObservedObject var sessionManager: WatchSessionManager
    @ObservedObject var alarmScheduler: WatchAlarmScheduler
    @State private var activeMode: ExerciseMode?
    @State private var autoStartActiveMode: Bool = false
    @State private var selectedPage: Int = 0

    private let mint = Color(red: 0.10, green: 0.78, blue: 0.70)
    private let indigo = Color(red: 0.45, green: 0.54, blue: 0.98)
    private let coral = Color(red: 0.95, green: 0.42, blue: 0.42)

    var body: some View {
        NavigationStack {
            TabView(selection: $selectedPage) {
                WatchNavigationView(sessionManager: sessionManager).tag(0)
                detectorPage.tag(1)
                WatchAlarmView(scheduler: alarmScheduler).tag(2)
            }
            .tabViewStyle(.verticalPage)
            .overlay(alignment: .top) {
                if let banner = sessionManager.bannerMessage {
                    Text(banner)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(mint.opacity(0.92), in: Capsule())
                        .padding(.top, 2)
                }
            }
            .sheet(item: $activeMode) { mode in
                WatchWorkoutSessionView(
                    mode: mode,
                    autoStart: autoStartActiveMode,
                    sessionManager: sessionManager
                )
            }
            .onChange(of: sessionManager.pendingRemoteWorkoutMode) { _, mode in
                if let mode {
                    autoStartActiveMode = true
                    activeMode = mode
                    sessionManager.pendingRemoteWorkoutMode = nil
                }
            }
            .onChange(of: sessionManager.activeNavigation?.isActive) { _, isActive in
                if isActive == true {
                    selectedPage = 0
                }
            }
            .fullScreenCover(item: Binding(
                get: { alarmScheduler.activeRingingAlarm },
                set: { if $0 == nil { alarmScheduler.stopForegroundRinging(snoozeMinutes: nil) } }
            )) { alarm in
                WatchAlarmRingingView(alarm: alarm, scheduler: alarmScheduler)
            }
        }
    }

    // MARK: - Page 1: Live Sensor Detector (Heart Rate + Rep Counter -> Synced to iPhone)

    private var detectorPage: some View {
        VStack(spacing: 8) {
            HStack {
                Text("运动监测")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Circle()
                    .fill(sessionManager.isReachable ? mint : .secondary.opacity(0.5))
                    .frame(width: 7, height: 7)
            }
            .padding(.horizontal, 4)

            if let live = sessionManager.phoneLiveWorkout {
                HStack(spacing: 6) {
                    Image(systemName: live.mode.symbolName)
                        .foregroundStyle(mint)
                    Text("手机:\(live.mode.displayName) \(live.totalRepsSoFar)次")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(mint.opacity(0.18), in: Capsule())
            }

            detectorButton(mode: .pushUps, subtitle: "心率 · 组次", tint: mint)
            detectorButton(mode: .squats, subtitle: "心率 · 体感计次", tint: indigo)
            detectorButton(mode: .hiit, subtitle: "实时心率监测", tint: coral)
        }
        .padding(.horizontal, 4)
    }

    private func detectorButton(mode: ExerciseMode, subtitle: String, tint: Color) -> some View {
        Button {
            autoStartActiveMode = true
            activeMode = mode
        } label: {
            HStack(spacing: 10) {
                Image(systemName: mode.symbolName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(mode == .hiit ? "心率监测" : mode.displayName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "play.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(tint)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
