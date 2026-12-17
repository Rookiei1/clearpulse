import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var draftGoals: UserGoals = UserGoals()

    var body: some View {
        NavigationStack {
            Form {
                Section("Apple Watch 双端联动") {
                    HStack {
                        Label(store.watchBridge.connectionLabel, systemImage: "applewatch")
                        Spacer()
                        Circle()
                            .fill(store.watchBridge.isReachable ? ClearTheme.activity : ClearTheme.inkSecondary.opacity(0.4))
                            .frame(width: 9, height: 9)
                    }
                    Text(store.watchBridge.lastStatusNote)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("立即推送最新数据到手表") {
                        store.syncSummaryToWatch()
                    }
                }

                Section("每日目标（修改后同步手表）") {
                    Stepper("每日步数：\(draftGoals.dailySteps.formatted()) 步", value: $draftGoals.dailySteps, in: 2000...30000, step: 500)
                    Stepper("活动能量：\(draftGoals.dailyActiveKcal) 千卡", value: $draftGoals.dailyActiveKcal, in: 150...1500, step: 50)
                    Stepper("锻炼时长：\(draftGoals.dailyExerciseMinutes) 分钟", value: $draftGoals.dailyExerciseMinutes, in: 10...120, step: 5)
                    Stepper(String(format: "每晚睡眠：%.1f 小时", draftGoals.sleepTargetHours), value: $draftGoals.sleepTargetHours, in: 5.5...10.0, step: 0.5)
                    Stepper("每日饮水：\(draftGoals.waterTargetCups) 杯", value: $draftGoals.waterTargetCups, in: 4...16, step: 1)
                }

                Section("界面外观") {
                    Picker("主题风格", selection: $draftGoals.appearance) {
                        ForEach(AppAppearance.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("数据来源与权限") {
                    Toggle("体验演示示例数据", isOn: Binding(
                        get: { store.demoModeEnabled },
                        set: { store.setDemoMode($0) }
                    ))
                    Button("连接 / 重新授权 Apple Health") {
                        Task { await store.requestHealthAccessAndRefresh() }
                    }
                    Text("清律仅在本地只读 Apple Health 的运动、睡眠、心率与 HRV 数据，不向任何外部服务器上传个人健康隐私。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        store.updateGoals(draftGoals)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                draftGoals = store.goals
            }
        }
    }
}

struct WatchSyncSheetView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var nudgeSentFeedback: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ClearCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 12) {
                                Image(systemName: "applewatch.radiowaves.left.and.right")
                                    .font(.system(size: 24, weight: .semibold))
                                    .foregroundStyle(ClearTheme.activity)
                                    .frame(width: 46, height: 46)
                                    .background(ClearTheme.activity.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(store.watchBridge.connectionLabel)
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(ClearTheme.inkPrimary)
                                    Text(store.watchBridge.lastStatusNote)
                                        .font(.system(size: 12))
                                        .foregroundStyle(ClearTheme.inkSecondary)
                                }
                                Spacer()
                            }

                            HStack(spacing: 10) {
                                Button {
                                    store.syncSummaryToWatch()
                                } label: {
                                    Text("立即同步")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(ClearTheme.activity, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    store.syncSummaryToWatch(nudge: "手机提醒：起来做一组俯卧撑或喝杯水吧")
                                    nudgeSentFeedback = true
                                } label: {
                                    Text(nudgeSentFeedback ? "已发轻提醒" : "发轻提醒")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(ClearTheme.sleep)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(ClearTheme.sleep.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    ClearCard {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderLabel(title: "此刻体感打卡", trailing: "同步影响今日节律")

                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                ForEach(FeelingState.allCases, id: \.self) { state in
                                    let isSelected = store.latestCheckIn?.feeling == state
                                    Button {
                                        store.recordCheckIn(state, source: .iPhone)
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: state.symbolName)
                                                .font(.system(size: 14))
                                            Text(state.displayName)
                                                .font(.system(size: 13, weight: .semibold))
                                        }
                                        .foregroundStyle(isSelected ? .white : ClearTheme.inkPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(
                                            isSelected ? ClearTheme.activity : ClearTheme.subtleSurface,
                                            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    ClearCard {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeaderLabel(title: "双端互通说明")
                            Text("1. 在 Apple Watch SE 2 打开「清律」，抬腕查看今日节律、睡眠与恢复摘要。\n2. 在手机或手表上启动「俯卧撑 / 深蹲」开始运动，自动计时、记录实时心率、消耗与次数，并双端实时联动。\n3. 在手机「导航」页搜索目的地开始导航，手表自动切换大号转向箭头，并可一键切换实时地图路径。")
                                .font(.system(size: 13))
                                .foregroundStyle(ClearTheme.inkSecondary)
                                .lineSpacing(4)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(ClearTheme.canvas.ignoresSafeArea())
            .navigationTitle("手表双端联动")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}
