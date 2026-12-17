import SwiftUI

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
                todaySummaryPage.tag(0)
                quickExercisePage.tag(1)
                WatchNavigationView(sessionManager: sessionManager).tag(2)
                WatchPetView(sessionManager: sessionManager).tag(3)
                WatchAlarmView(scheduler: alarmScheduler).tag(4)
                sleepAndInteractPage.tag(5)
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
                    selectedPage = 2
                }
            }
            .onChange(of: sessionManager.petSummonNonce) { _, _ in
                selectedPage = 3
            }
            .fullScreenCover(item: Binding(
                get: { alarmScheduler.activeRingingAlarm },
                set: { if $0 == nil { alarmScheduler.stopForegroundRinging(snoozeMinutes: nil) } }
            )) { alarm in
                WatchAlarmRingingView(alarm: alarm, scheduler: alarmScheduler)
            }
        }
    }

    // MARK: - Page 1: Today Rhythm & Activity

    private var todaySummaryPage: some View {
        let p = sessionManager.payload
        return VStack(spacing: 8) {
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

            HStack(spacing: 12) {
                watchRing(score: p?.readinessScore)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p?.readinessLevel ?? "清律")
                        .font(.system(size: 14, weight: .bold))
                    Text(p != nil ? "俯卧撑 \(p!.todayPushUps) · 深蹲 \(p!.todaySquats)" : "打开手机同步")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }

            if let p {
                VStack(spacing: 6) {
                    watchBar(title: "步数", value: "\(p.steps)", ratio: Double(p.steps) / Double(max(1, p.stepsGoal)), tint: mint)
                    watchBar(title: "活动", value: "\(p.activeKcal)千卡", ratio: Double(p.activeKcal) / Double(max(1, p.activeKcalGoal)), tint: coral)
                    watchBar(title: "锻炼", value: "\(p.exerciseMinutes)分", ratio: Double(p.exerciseMinutes) / Double(max(1, p.exerciseMinutesGoal)), tint: indigo)
                }
            } else {
                Button("同步手机数据") {
                    sessionManager.requestPhoneRefresh()
                }
                .buttonStyle(.borderedProminent)
                .tint(mint)
            }
        }
        .padding(.horizontal, 6)
    }

    private func watchRing(score: Int?) -> some View {
        let progress = score.map { Double($0) / 100.0 } ?? 0
        return ZStack {
            Circle()
                .stroke(Color.white.opacity(0.14), lineWidth: 5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    LinearGradient(colors: [mint, indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
                    style: StrokeStyle(lineWidth: 5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            Text(score.map(String.init) ?? "—")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .frame(width: 50, height: 50)
    }

    private func watchBar(title: String, value: String, ratio: Double, tint: Color) -> some View {
        VStack(spacing: 3) {
            HStack {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(value)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(tint)
                        .frame(width: max(ratio > 0 ? 5 : 0, geo.size.width * min(1, max(0, ratio))))
                }
            }
            .frame(height: 5)
        }
    }

    // MARK: - Page 2: Start Exercise (Push-ups, Squats, & More)

    private var quickExercisePage: some View {
        let p = sessionManager.payload
        return ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Text("开始训练")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                watchModeButton(
                    mode: .pushUps,
                    detail: (p?.todayPushUps ?? 0) > 0 ? "今日 \(p!.todayPushUps) 次" : "按组计次",
                    tint: mint
                )

                watchModeButton(
                    mode: .squats,
                    detail: (p?.todaySquats ?? 0) > 0 ? "今日 \(p!.todaySquats) 次" : "组次 / 体感",
                    tint: indigo
                )

                ForEach([ExerciseMode.plank, .pullUps, .crunches, .jumpRope, .hiit]) { mode in
                    Button {
                        autoStartActiveMode = false
                        activeMode = mode
                    } label: {
                        HStack {
                            Image(systemName: mode.symbolName)
                                .foregroundStyle(mint)
                                .frame(width: 20)
                            Text(mode.displayName)
                                .font(.system(size: 13, weight: .medium))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func watchModeButton(mode: ExerciseMode, detail: String, tint: Color) -> some View {
        Button {
            autoStartActiveMode = false
            activeMode = mode
        } label: {
            HStack(spacing: 10) {
                Image(systemName: mode.symbolName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.displayName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                Image(systemName: "play.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(tint)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Page 3: Sleep, Recovery & Bidirectional Check-in

    private var sleepAndInteractPage: some View {
        let p = sessionManager.payload
        return ScrollView {
            VStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: "moon.fill")
                            .foregroundStyle(indigo)
                            .font(.system(size: 12))
                        Text("昨晚睡眠")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(p != nil && p!.sleepMinutes >= 30 ? DateKeyFormatter.formatShortHoursMinutes(p!.sleepMinutes) : "—")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    if let p, p.sleepMinutes >= 30 {
                        Text("深睡 \(DateKeyFormatter.formatShortHoursMinutes(p.deepMinutes)) · REM \(DateKeyFormatter.formatShortHoursMinutes(p.remMinutes))")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        Text("静息 \(p?.restingHeartRate.map { "\(Int($0.rounded()))" } ?? "—")")
                        Text("HRV \(p?.hrvSDNN.map { "\(Int($0.rounded()))ms" } ?? "—")")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack(spacing: 6) {
                    Button {
                        sessionManager.logWaterPlusOne()
                    } label: {
                        Text("饮水+1")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(indigo)

                    Button {
                        sessionManager.requestPhoneRefresh()
                    } label: {
                        Text("刷新")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(FeelingState.allCases, id: \.self) { feeling in
                        Button {
                            sessionManager.sendCheckIn(feeling)
                        } label: {
                            Text(feeling.shortLabel)
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }
}
