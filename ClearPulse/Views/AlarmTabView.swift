import SwiftUI

/// Ultra-minimal silent vibration alarm tab: multiple timers, zero text clutter.
struct AlarmTabView: View {
    @ObservedObject var alarmManager: SilentAlarmManager
    @ObservedObject var bridge: PhoneWatchBridge

    @State private var showingEditor: Bool = false
    @State private var editingAlarm: SilentWatchAlarm?
    @State private var pickerTime: Date = Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: Date()) ?? Date()
    @State private var pickerRepeat: AlarmRepeatRule = .once

    var body: some View {
        NavigationStack {
            ZStack {
                ClearTheme.canvas.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        headerRow

                        if let toast = alarmManager.transientToast {
                            Text(toast)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ClearTheme.activity)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity)
                                .background(ClearTheme.activity.opacity(0.10), in: Capsule())
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        quickAddStrip

                        if alarmManager.alarms.isEmpty {
                            emptyStateCard
                        } else {
                            VStack(spacing: 10) {
                                ForEach(alarmManager.alarms) { alarm in
                                    alarmRowCard(alarm)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                    .animation(.snappy(duration: 0.22), value: alarmManager.transientToast)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingEditor) {
                alarmEditorSheet
                    .presentationDetents([.height(340)])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("闹钟")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(ClearTheme.inkPrimary)

            Spacer()

            Button {
                alarmManager.testVibration(watchReachable: bridge.isReachable)
            } label: {
                Text("试震")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ClearTheme.inkPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(ClearTheme.cardSurface, in: Capsule())
                    .overlay(Capsule().stroke(ClearTheme.cardBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                openAddSheet()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(ClearTheme.activity, in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private var quickAddStrip: some View {
        HStack(spacing: 8) {
            quickChip("+10分", minutes: 10)
            quickChip("+20分", minutes: 20)
            quickChip("+30分", minutes: 30)
            quickChip("+1小时", minutes: 60)
        }
    }

    private func quickChip(_ title: String, minutes: Int) -> some View {
        Button {
            alarmManager.addQuickRelativeAlarm(minutesFromNow: minutes)
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ClearTheme.inkPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(ClearTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ClearTheme.cardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func alarmRowCard(_ alarm: SilentWatchAlarm) -> some View {
        ClearCard(padding: 16) {
            HStack(spacing: 12) {
                Button {
                    openEditSheet(for: alarm)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(alarm.timeString)
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(alarm.isEnabled ? ClearTheme.inkPrimary : ClearTheme.inkSecondary)

                        HStack(spacing: 6) {
                            Text(alarm.repeatRule.displayName)
                            if alarm.isEnabled {
                                Text("·")
                                Text(alarm.shortCountdown())
                                    .monospacedDigit()
                            }
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ClearTheme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Toggle("", isOn: Binding(
                    get: { alarm.isEnabled },
                    set: { _ in alarmManager.toggleAlarm(id: alarm.id) }
                ))
                .labelsHidden()
                .tint(ClearTheme.activity)

                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        alarmManager.deleteAlarm(id: alarm.id)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(ClearTheme.subtleSurface, in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var emptyStateCard: some View {
        ClearCard(padding: 28) {
            VStack(spacing: 14) {
                Image(systemName: "alarm")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(ClearTheme.activity)
                Button {
                    openAddSheet()
                } label: {
                    Label("添加定时", systemImage: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 11)
                        .background(ClearTheme.activity, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var alarmEditorSheet: some View {
        VStack(spacing: 16) {
            DatePicker("", selection: $pickerTime, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .frame(height: 156)
                .clipped()

            HStack(spacing: 8) {
                ForEach(AlarmRepeatRule.allCases) { rule in
                    let selected = pickerRepeat == rule
                    Button {
                        pickerRepeat = rule
                    } label: {
                        Text(rule.displayName)
                            .font(.system(size: 13, weight: selected ? .bold : .medium))
                            .foregroundStyle(selected ? .white : ClearTheme.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(selected ? ClearTheme.activity : ClearTheme.subtleSurface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                let comps = Calendar.current.dateComponents([.hour, .minute], from: pickerTime)
                let h = comps.hour ?? 7
                let m = comps.minute ?? 30
                if let existing = editingAlarm {
                    alarmManager.updateAlarm(id: existing.id, hour: h, minute: m, repeatRule: pickerRepeat)
                } else {
                    alarmManager.addFixedTimeAlarm(hour: h, minute: m, repeatRule: pickerRepeat)
                }
                showingEditor = false
            } label: {
                Text("确定")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(ClearTheme.activity, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .background(ClearTheme.canvas.ignoresSafeArea())
    }

    private func openAddSheet() {
        editingAlarm = nil
        pickerTime = Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: Date()) ?? Date()
        pickerRepeat = .once
        showingEditor = true
    }

    private func openEditSheet(for alarm: SilentWatchAlarm) {
        editingAlarm = alarm
        pickerTime = Calendar.current.date(bySettingHour: alarm.hour, minute: alarm.minute, second: 0, of: Date()) ?? Date()
        pickerRepeat = alarm.repeatRule
        showingEditor = true
    }
}
