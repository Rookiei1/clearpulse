import CoreLocation
import MapKit
import SwiftUI

struct WatchHubView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var guardManager: WatchGuardManager
    @ObservedObject var alarmManager: SilentAlarmManager
    @ObservedObject var bridge: PhoneWatchBridge

    var body: some View {
        NavigationStack {
            ZStack {
                ClearTheme.canvas.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        headerRow
                        segmentControl

                        switch store.watchHubSegment {
                        case .locator:
                            WatchGuardSection(guardManager: guardManager, bridge: bridge)
                        case .pet:
                            PhonePetSection(bridge: bridge)
                        case .alarm:
                            PhoneAlarmSection(alarmManager: alarmManager, bridge: bridge)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("手表")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(ClearTheme.inkPrimary)
                Text("断连防丢 · 互动小宠 · 纯震动闹钟")
                    .font(.system(size: 13))
                    .foregroundStyle(ClearTheme.inkSecondary)
            }
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(bridge.isReachable ? ClearTheme.activity : ClearTheme.amber)
                    .frame(width: 8, height: 8)
                Text(bridge.isReachable ? "实时连通" : (bridge.isPaired ? "后台就绪" : "待连接"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ClearTheme.inkPrimary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(ClearTheme.cardSurface, in: Capsule())
            .overlay(Capsule().stroke(ClearTheme.cardBorder, lineWidth: 1))
        }
    }

    private var segmentControl: some View {
        HStack(spacing: 6) {
            ForEach(WatchHubSegment.allCases, id: \.self) { seg in
                let selected = store.watchHubSegment == seg
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        store.watchHubSegment = seg
                    }
                } label: {
                    Text(seg.rawValue)
                        .font(.system(size: 14, weight: selected ? .bold : .medium))
                        .foregroundStyle(selected ? .white : ClearTheme.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            Capsule().fill(selected ? ClearTheme.activity : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(ClearTheme.cardSurface, in: Capsule())
        .overlay(Capsule().stroke(ClearTheme.cardBorder, lineWidth: 1))
    }
}

// MARK: - 1. Precision Watch Disconnect Locator Section

private struct WatchGuardSection: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var guardManager: WatchGuardManager
    @ObservedObject var bridge: PhoneWatchBridge

    var body: some View {
        VStack(spacing: 14) {
            // Clean guard toggle card
            ClearCard {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(ClearTheme.activity.opacity(0.12))
                            .frame(width: 42, height: 42)
                        Image(systemName: "applewatch.radiowaves.left.and.right")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(ClearTheme.activity)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("断连前一秒自动精准记位")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(ClearTheme.inkPrimary)
                        Text(guardManager.statusMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(ClearTheme.inkSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Toggle("", isOn: Binding(
                        get: { guardManager.isGuardEnabled },
                        set: { guardManager.setGuardEnabled($0) }
                    ))
                    .labelsHidden()
                    .tint(ClearTheme.activity)
                }

                if guardManager.isGuardEnabled && guardManager.authorizationStatus != .authorizedAlways {
                    Button {
                        guardManager.requestAlwaysLocationAndStart()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 12))
                            Text("开启「始终」后台高精定位，锁屏断连也能秒级锁定")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(ClearTheme.activity)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(ClearTheme.activity.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 12)
                }
            }

            // Hero Last-Seen Precision Map Card
            if let pin = guardManager.latestPin {
                latestPinCard(pin)
            } else {
                emptyPinCard
            }

            // Recent disconnect history
            if guardManager.disconnectPins.count > 1 {
                ClearCard {
                    SectionHeaderLabel(title: "最近断连记录", trailing: "保留最近 20 条")
                        .padding(.bottom, 10)
                    VStack(spacing: 10) {
                        ForEach(guardManager.disconnectPins.dropFirst().prefix(6)) { pin in
                            HStack(spacing: 10) {
                                Image(systemName: pin.trigger.symbolName)
                                    .font(.system(size: 14))
                                    .foregroundStyle(ClearTheme.activity)
                                    .frame(width: 28, height: 28)
                                    .background(ClearTheme.activity.opacity(0.10), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pin.addressTitle)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(ClearTheme.inkPrimary)
                                        .lineLimit(1)
                                    Text("\(pin.disconnectedAt.formatted(date: .omitted, time: .shortened)) · \(pin.precisionBadge)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(ClearTheme.inkSecondary)
                                        .monospacedDigit()
                                }
                                Spacer()
                                Button("定位") {
                                    guardManager.focusCamera(on: pin)
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(ClearTheme.activity)
                            }
                        }
                    }
                }
            }
        }
    }

    private func latestPinCard(_ pin: WatchDisconnectPin) -> some View {
        let coord = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
        let dist = guardManager.distanceMeters(to: pin)
        let bearing = guardManager.bearingDegrees(to: pin)
        let relativeArrowAngle: Double = {
            guard let bearing else { return 0 }
            let heading = guardManager.currentHeadingDegrees ?? 0
            return bearing - heading
        }()

        return ClearCard(padding: 0) {
            // High-precision map with accuracy radius circle
            Map(position: $guardManager.cameraPosition) {
                UserAnnotation()
                MapCircle(center: coord, radius: max(3, pin.horizontalAccuracyMeters))
                    .foregroundStyle(ClearTheme.heart.opacity(0.16))
                    .stroke(ClearTheme.heart.opacity(0.75), lineWidth: 1.5)
                Annotation("手表最后位置", coordinate: coord) {
                    ZStack {
                        Circle()
                            .fill(ClearTheme.heart)
                            .frame(width: 30, height: 30)
                            .shadow(color: ClearTheme.heart.opacity(0.45), radius: 6, y: 2)
                        Image(systemName: "applewatch")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .frame(height: 205)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22))
            .overlay(alignment: .topLeading) {
                HStack(spacing: 5) {
                    Image(systemName: "scope")
                        .font(.system(size: 11, weight: .bold))
                    Text(pin.precisionBadge)
                        .font(.system(size: 12, weight: .bold))
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(ClearTheme.heart.opacity(0.92), in: Capsule())
                .padding(12)
            }
            .overlay(alignment: .topTrailing) {
                if let floor = pin.floorLabel {
                    Text(floor)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ClearTheme.inkPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(12)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(pin.captureTimingLabel)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(ClearTheme.activity)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(ClearTheme.activity.opacity(0.12), in: Capsule())
                            Text(pin.disconnectedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 12))
                                .foregroundStyle(ClearTheme.inkSecondary)
                                .monospacedDigit()
                        }
                        Text(pin.addressTitle)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(ClearTheme.inkPrimary)
                        if !pin.addressDetail.isEmpty {
                            Text(pin.addressDetail)
                                .font(.system(size: 12))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                        Text("坐标 \(pin.coordinateText)\(pin.altitudeMeters.map { String(format: " · 海拔 %.0fm", $0) } ?? "")")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(ClearTheme.inkSecondary)
                    }

                    Spacer(minLength: 4)

                    if let dist {
                        VStack(spacing: 4) {
                            ZStack {
                                Circle()
                                    .fill(ClearTheme.activity.opacity(0.12))
                                    .frame(width: 44, height: 44)
                                Image(systemName: "location.north.fill")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(ClearTheme.activity)
                                    .rotationEffect(.degrees(relativeArrowAngle))
                            }
                            Text(dist < 1000 ? String(format: "%.0f 米", dist) : String(format: "%.1f km", dist / 1000))
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(ClearTheme.inkPrimary)
                                .monospacedDigit()
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        store.navigateToWatchPin(pin)
                    } label: {
                        Label("导航去找手表", systemImage: "figure.walk")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(ClearTheme.activity, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        guardManager.openInAppleMaps(pin)
                    } label: {
                        Image(systemName: "map.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ClearTheme.inkPrimary)
                            .frame(width: 44, height: 42)
                            .background(ClearTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        guardManager.captureManualCheckpoint()
                    } label: {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ClearTheme.activity)
                            .frame(width: 44, height: 42)
                            .background(ClearTheme.activity.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
    }

    private var emptyPinCard: some View {
        ClearCard {
            VStack(spacing: 12) {
                Image(systemName: "location.magnifyingglass")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(ClearTheme.activity)
                Text("手表目前保持连接，尚无断连记录")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ClearTheme.inkPrimary)
                Text("一旦手表与手机断开连接，系统会自动从滚动高精 GPS 缓存里锁定断连前一秒的精确位置与楼层。")
                    .font(.system(size: 13))
                    .foregroundStyle(ClearTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                Button {
                    guardManager.captureManualCheckpoint()
                } label: {
                    Label("立即手动记一次精确位置", systemImage: "mappin.and.ellipse")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(ClearTheme.activity, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }
}

// MARK: - 2. Interactive Apple Watch Pet Section

private struct PhonePetSection: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var bridge: PhoneWatchBridge

    var body: some View {
        let pet = store.petState
        VStack(spacing: 14) {
            // Stage card
            ClearCard(padding: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(pet.name)
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Text("Lv.\(pet.level)")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(ClearTheme.activity)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(ClearTheme.activity.opacity(0.12), in: Capsule())
                        }
                        Text("\(pet.species.displayName) · \(pet.moodLabel) · 经验 \(pet.xp)/100")
                            .font(.system(size: 12))
                            .foregroundStyle(ClearTheme.inkSecondary)
                    }
                    Spacer()
                    // Species switcher pills
                    HStack(spacing: 6) {
                        ForEach(WatchPetSpecies.allCases) { sp in
                            let selected = pet.species == sp
                            Button {
                                store.selectPetSpecies(sp)
                            } label: {
                                Text(sp.defaultName)
                                    .font(.system(size: 12, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? .white : ClearTheme.inkSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(selected ? ClearTheme.activity : ClearTheme.subtleSurface, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Live animated pet stage (tap to pet!)
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: pet.isSleeping
                                    ? [ClearTheme.sleep.opacity(0.14), ClearTheme.subtleSurface]
                                    : [ClearTheme.activity.opacity(0.10), ClearTheme.amber.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(height: 190)

                    VStack(spacing: 4) {
                        PetCharacterView(
                            pet: pet,
                            activeAnimation: store.activePetAnimation,
                            animationProgress: store.petAnimationProgress,
                            compactForWatch: false
                        )
                        Text(store.petStatusFeedback ?? pet.lastAction.statusCaption)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ClearTheme.inkSecondary)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    store.interactWithPet(.pet)
                }
                .padding(.vertical, 14)

                // Clean 3-stat strip
                HStack(spacing: 12) {
                    petStatBar(title: "饱食度", value: pet.hunger, tint: ClearTheme.amber)
                    petStatBar(title: "开心值", value: pet.happiness, tint: ClearTheme.heart)
                    petStatBar(title: "活力值", value: pet.energy, tint: ClearTheme.activity)
                }

                // Primary Hero Summon-to-Watch CTA
                Button {
                    store.summonPetToWatch()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "applewatch.and.arrow.forward")
                            .font(.system(size: 15, weight: .bold))
                        Text("在 Apple Watch 调出宠物")
                            .font(.system(size: 15, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(ClearTheme.activity, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 14)
            }

            // 4 Interactive Care Buttons (animate BOTH iPhone & Apple Watch simultaneously)
            ClearCard {
                SectionHeaderLabel(title: "双端实时喂养与互动", trailing: "手表同步播放动画")
                    .padding(.bottom, 12)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    petActionTile(
                        title: "喂\(pet.species.favoriteFoodLabel)",
                        subtitle: "咀嚼动画 · +26饱食",
                        icon: pet.species.foodSymbol,
                        tint: ClearTheme.amber
                    ) {
                        store.interactWithPet(.eat)
                    }

                    petActionTile(
                        title: "摸摸头",
                        subtitle: "冒爱心 · +18开心",
                        icon: "heart.fill",
                        tint: ClearTheme.heart
                    ) {
                        store.interactWithPet(.pet)
                    }

                    petActionTile(
                        title: "丢球玩耍",
                        subtitle: "跳跃追球 · +24开心",
                        icon: "tennisball.fill",
                        tint: ClearTheme.activity
                    ) {
                        store.interactWithPet(.play)
                    }

                    petActionTile(
                        title: pet.isSleeping ? "唤醒小宠" : "哄它睡觉",
                        subtitle: pet.isSleeping ? "伸懒腰起床" : "月光Zzz · 恢复活力",
                        icon: pet.isSleeping ? "sun.max.fill" : "moon.zzz.fill",
                        tint: ClearTheme.sleep
                    ) {
                        store.interactWithPet(pet.isSleeping ? .wake : .sleep)
                    }
                }
            }
        }
    }

    private func petStatBar(title: String, value: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ClearTheme.inkSecondary)
                Spacer()
                Text("\(Int(value.rounded()))")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(ClearTheme.inkPrimary)
                    .monospacedDigit()
            }
            ClearProgressBar(progress: value / 100.0, tint: tint, height: 6)
        }
    }

    private func petActionTile(
        title: String,
        subtitle: String,
        icon: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 36, height: 36)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ClearTheme.inkPrimary)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(11)
            .background(ClearTheme.subtleSurface.opacity(0.75), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 3. One-Tap Silent Vibration-Only Watch Alarm Section

private struct PhoneAlarmSection: View {
    @ObservedObject var alarmManager: SilentAlarmManager
    @ObservedObject var bridge: PhoneWatchBridge

    @State private var selectedTime: Date = Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: Date()) ?? Date()
    @State private var selectedRepeat: AlarmRepeatRule = .once
    @State private var selectedIntensity: AlarmVibrationIntensity = .standard
    @State private var labelText: String = "静音震动起床"

    private let quickLabels = ["静音震动起床", "午休小睡", "喝水活动"]

    var body: some View {
        VStack(spacing: 14) {
            // Reassurance banner + 1-tap quick presets
            ClearCard {
                HStack(spacing: 10) {
                    Image(systemName: "alarm.waves.left.and.right.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(ClearTheme.activity)
                        .frame(width: 40, height: 40)
                        .background(ClearTheme.activity.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("纯震动叫醒 · 多波腕部触感")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(ClearTheme.inkPrimary)
                        Text(alarmManager.lastSyncNote)
                            .font(.system(size: 12))
                            .foregroundStyle(ClearTheme.inkSecondary)
                            .lineLimit(2)
                    }
                    Spacer()
                }
                .padding(.bottom, 10)

                HStack(spacing: 6) {
                    Image(systemName: "bell.slash.fill")
                        .font(.system(size: 11))
                    Text("手表控制中心开启静音（划掉小铃铛）后，独立多波连震全程完全无声")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(ClearTheme.activity)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ClearTheme.activity.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.bottom, 12)

                SectionHeaderLabel(title: "一键速订（点一下立即推到手表）")
                    .padding(.bottom, 8)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    quickPresetButton("+10 分钟") {
                        alarmManager.addQuickRelativeAlarm(minutesFromNow: 10, label: "10分钟后震动", intensity: selectedIntensity)
                    }
                    quickPresetButton("+20 分钟") {
                        alarmManager.addQuickRelativeAlarm(minutesFromNow: 20, label: "午休震动叫醒", intensity: selectedIntensity)
                    }
                    quickPresetButton("+30 分钟") {
                        alarmManager.addQuickRelativeAlarm(minutesFromNow: 30, label: "30分钟后震动", intensity: selectedIntensity)
                    }
                    quickPresetButton("07:00") {
                        alarmManager.addFixedTimeAlarm(hour: 7, minute: 0, label: "早起纯震动", repeatRule: selectedRepeat, intensity: selectedIntensity)
                    }
                    quickPresetButton("07:30") {
                        alarmManager.addFixedTimeAlarm(hour: 7, minute: 30, label: "早起纯震动", repeatRule: selectedRepeat, intensity: selectedIntensity)
                    }
                    quickPresetButton("08:00") {
                        alarmManager.addFixedTimeAlarm(hour: 8, minute: 0, label: "早起纯震动", repeatRule: selectedRepeat, intensity: selectedIntensity)
                    }
                }
            }

            // Custom silent alarm composer
            ClearCard {
                SectionHeaderLabel(title: "自选时间订到手表", trailing: "零声音触感触发")
                    .padding(.bottom, 8)

                DatePicker("", selection: $selectedTime, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .frame(height: 112)
                    .clipped()

                // Repeat & intensity selectors
                HStack(spacing: 6) {
                    ForEach(AlarmRepeatRule.allCases) { rule in
                        let sel = selectedRepeat == rule
                        Button {
                            selectedRepeat = rule
                        } label: {
                            Text(rule.displayName)
                                .font(.system(size: 12, weight: sel ? .bold : .medium))
                                .foregroundStyle(sel ? .white : ClearTheme.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(sel ? ClearTheme.sleep : ClearTheme.subtleSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 6)

                HStack(spacing: 6) {
                    ForEach(AlarmVibrationIntensity.allCases) { level in
                        let sel = selectedIntensity == level
                        Button {
                            selectedIntensity = level
                        } label: {
                            Text(level.displayName)
                                .font(.system(size: 12, weight: sel ? .bold : .medium))
                                .foregroundStyle(sel ? .white : ClearTheme.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(sel ? ClearTheme.activity : ClearTheme.subtleSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)

                // Quick label tags
                HStack(spacing: 6) {
                    ForEach(quickLabels, id: \.self) { tag in
                        let sel = labelText == tag
                        Button {
                            labelText = tag
                        } label: {
                            Text(tag)
                                .font(.system(size: 11, weight: sel ? .semibold : .regular))
                                .foregroundStyle(sel ? ClearTheme.activity : ClearTheme.inkSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    sel ? ClearTheme.activity.opacity(0.12) : ClearTheme.subtleSurface.opacity(0.7),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(.top, 10)

                HStack(spacing: 10) {
                    Button {
                        let comps = Calendar.current.dateComponents([.hour, .minute], from: selectedTime)
                        alarmManager.addFixedTimeAlarm(
                            hour: comps.hour ?? 7,
                            minute: comps.minute ?? 30,
                            label: labelText,
                            repeatRule: selectedRepeat,
                            intensity: selectedIntensity
                        )
                    } label: {
                        Label("一键订到手表（仅震动）", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(ClearTheme.activity, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        alarmManager.testWatchVibrationNow()
                    } label: {
                        Text("试震")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(ClearTheme.activity)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(ClearTheme.activity.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 12)
            }

            // Active silent alarms list
            if !alarmManager.alarms.isEmpty {
                ClearCard {
                    SectionHeaderLabel(
                        title: "已订纯震动闹钟",
                        trailing: "\(alarmManager.alarms.filter(\.isEnabled).count) 个开启"
                    )
                    .padding(.bottom, 10)

                    VStack(spacing: 10) {
                        ForEach(alarmManager.alarms) { alarm in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(alarm.timeString)
                                            .font(.system(size: 26, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(alarm.isEnabled ? ClearTheme.inkPrimary : ClearTheme.inkSecondary)
                                        Text(alarm.intensity.shortTag)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(ClearTheme.activity)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(ClearTheme.activity.opacity(0.10), in: Capsule())
                                    }
                                    Text("\(alarm.label) · \(alarm.repeatRule.displayName) · \(alarm.countdownText())")
                                        .font(.system(size: 12))
                                        .foregroundStyle(ClearTheme.inkSecondary)
                                        .lineLimit(1)
                                    if alarm.isEnabled {
                                        HStack(spacing: 4) {
                                            Image(systemName: alarmManager.isWatchConfirmed(alarm) ? "checkmark.seal.fill" : "iphone.and.arrow.forward")
                                                .font(.system(size: 10))
                                            Text(alarmManager.isWatchConfirmed(alarm) ? "手表独立震动已就绪" : "已同步队列 · 锁屏自动推手表震动")
                                                .font(.system(size: 11, weight: .medium))
                                        }
                                        .foregroundStyle(alarmManager.isWatchConfirmed(alarm) ? ClearTheme.activity : ClearTheme.sleep)
                                    }
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { alarm.isEnabled },
                                    set: { _ in alarmManager.toggleAlarm(id: alarm.id) }
                                ))
                                .labelsHidden()
                                .tint(ClearTheme.activity)

                                Button {
                                    alarmManager.deleteAlarm(id: alarm.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 14))
                                        .foregroundStyle(ClearTheme.inkSecondary)
                                        .padding(6)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(12)
                            .background(ClearTheme.subtleSurface.opacity(0.55), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        }
                    }
                }
            }
        }
    }

    private func quickPresetButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ClearTheme.inkPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(ClearTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
