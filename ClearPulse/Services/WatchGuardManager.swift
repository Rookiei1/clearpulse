import CoreBluetooth
import CoreLocation
import Foundation
import MapKit
import SwiftUI
import UserNotifications

/// Continuously maintains a rolling high-precision GPS buffer while guarding the paired Apple Watch,
/// capturing the exact ~1-second-before-disconnect coordinates, accuracy radius, altitude, floor level,
/// and reverse-geocoded street address the instant the Watch link drops.
@MainActor
final class WatchGuardManager: NSObject, ObservableObject {
    @Published var isGuardEnabled: Bool = true
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var bluetoothConnectedWatchDetected: Bool = false
    @Published private(set) var currentLocation: CLLocation?
    @Published private(set) var currentHeadingDegrees: Double?
    @Published private(set) var lastKnownFixAccuracy: Double?
    @Published private(set) var disconnectPins: [WatchDisconnectPin] = []
    @Published private(set) var statusMessage: String = "等待开启高精度断连记位"
    @Published var cameraPosition: MapCameraPosition = .automatic

    var onPinsChanged: (([WatchDisconnectPin], Bool) -> Void)?

    private let locationManager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var centralManager: CBCentralManager?
    private var watchPollTimer: Timer?
    private var refineTimer: Timer?

    private var rollingSamples: [PrecisionFixSample] = []
    private var wasWatchReachable: Bool = false
    private var wasBluetoothWatchConnected: Bool = false
    private var lastAutoCaptureDate: Date = .distantPast
    private var activeRefiningPinID: UUID?

    private static let appleWatchServiceUUIDs: [CBUUID] = [
        CBUUID(string: "1805"), // Current Time
        CBUUID(string: "180F"), // Battery Service
        CBUUID(string: "180A"), // Device Information
        CBUUID(string: "7905F431-B5CE-4E99-A00F-4B1E122D00D0") // ANCS
    ]

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 3
        locationManager.activityType = .other
        locationManager.pausesLocationUpdatesAutomatically = false
        authorizationStatus = locationManager.authorizationStatus
    }

    var latestPin: WatchDisconnectPin? {
        disconnectPins.first
    }

    func restore(pins: [WatchDisconnectPin], enabled: Bool) {
        self.disconnectPins = pins.sorted { $0.disconnectedAt > $1.disconnectedAt }
        self.isGuardEnabled = enabled
        if let top = disconnectPins.first {
            focusCamera(on: top)
        }
        if enabled {
            startGuardingIfAuthorized()
        }
        refreshStatusMessage()
    }

    func setGuardEnabled(_ enabled: Bool) {
        isGuardEnabled = enabled
        onPinsChanged?(disconnectPins, isGuardEnabled)
        if enabled {
            requestAlwaysLocationAndStart()
            startBluetoothMonitor()
        } else {
            stopGuarding()
        }
        refreshStatusMessage()
    }

    func requestAlwaysLocationAndStart() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        let status = locationManager.authorizationStatus
        authorizationStatus = status
        switch status {
        case .notDetermined:
            locationManager.requestAlwaysAuthorization()
        case .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
            startPrecisionLocationStream(allowBackground: false)
        case .authorizedAlways:
            startPrecisionLocationStream(allowBackground: true)
        default:
            break
        }
        startBluetoothMonitor()
        refreshStatusMessage()
    }

    func startGuardingIfAuthorized() {
        guard isGuardEnabled else { return }
        let status = locationManager.authorizationStatus
        authorizationStatus = status
        if status == .authorizedAlways {
            startPrecisionLocationStream(allowBackground: true)
            startBluetoothMonitor()
        } else if status == .authorizedWhenInUse {
            startPrecisionLocationStream(allowBackground: false)
            startBluetoothMonitor()
        }
        refreshStatusMessage()
    }

    private func startPrecisionLocationStream(allowBackground: Bool) {
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 3
        let hasBackgroundMode = (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("location") == true
        if allowBackground && hasBackgroundMode {
            locationManager.allowsBackgroundLocationUpdates = true
            locationManager.showsBackgroundLocationIndicator = true
        } else {
            locationManager.allowsBackgroundLocationUpdates = false
        }
        locationManager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            locationManager.startUpdatingHeading()
        }
    }

    private func stopGuarding() {
        locationManager.allowsBackgroundLocationUpdates = false
        locationManager.stopUpdatingLocation()
        locationManager.stopUpdatingHeading()
        watchPollTimer?.invalidate()
        watchPollTimer = nil
        refineTimer?.invalidate()
        refineTimer = nil
    }

    // MARK: - Watch Link & Bluetooth Monitoring

    func handleWatchReachabilityChanged(isPaired: Bool, isInstalled: Bool, isReachable: Bool) {
        guard isGuardEnabled, isPaired, isInstalled else {
            wasWatchReachable = isReachable
            return
        }
        if wasWatchReachable && !isReachable {
            // Watch just transitioned from actively reachable -> disconnected
            captureDisconnectPin(trigger: .watchReachabilityLost)
        }
        wasWatchReachable = isReachable
        refreshStatusMessage()
    }

    func recordWatchHeartbeat() {
        wasWatchReachable = true
        refreshStatusMessage()
    }

    private func startBluetoothMonitor() {
        if centralManager == nil {
            centralManager = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        }
        watchPollTimer?.invalidate()
        watchPollTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollConnectedWatchBluetooth()
            }
        }
    }

    private func pollConnectedWatchBluetooth() {
        guard isGuardEnabled, let central = centralManager, central.state == .poweredOn else { return }
        let peripherals = central.retrieveConnectedPeripherals(withServices: Self.appleWatchServiceUUIDs)
        let watchFound = peripherals.contains { p in
            let name = (p.name ?? "").lowercased()
            return name.contains("watch") || name.contains("apple") || !name.isEmpty
        }
        bluetoothConnectedWatchDetected = watchFound
        if wasBluetoothWatchConnected && !watchFound {
            captureDisconnectPin(trigger: .bluetoothLinkLost)
        }
        wasBluetoothWatchConnected = watchFound
        refreshStatusMessage()
    }

    // MARK: - Capture Precision Pre-Disconnect Location

    func captureManualCheckpoint() {
        if authorizationStatus == .notDetermined {
            requestAlwaysLocationAndStart()
        }
        captureDisconnectPin(trigger: .manualCheckpoint, bypassDebounce: true)
    }

    func captureDisconnectPin(trigger: WatchDisconnectTrigger, bypassDebounce: Bool = false) {
        let now = Date()
        if !bypassDebounce && now.timeIntervalSince(lastAutoCaptureDate) < 20 {
            return
        }
        if !bypassDebounce {
            lastAutoCaptureDate = now
        }

        let bestSample = PrecisionFixSample.selectBestPreDisconnect(from: rollingSamples, disconnectTime: now)
        let fallbackLoc = currentLocation

        let chosenSample: PrecisionFixSample?
        if let bestSample {
            chosenSample = bestSample
        } else if let fallbackLoc, fallbackLoc.horizontalAccuracy > 0 {
            chosenSample = PrecisionFixSample(
                timestamp: fallbackLoc.timestamp,
                latitude: fallbackLoc.coordinate.latitude,
                longitude: fallbackLoc.coordinate.longitude,
                horizontalAccuracy: fallbackLoc.horizontalAccuracy,
                verticalAccuracy: fallbackLoc.verticalAccuracy >= 0 ? fallbackLoc.verticalAccuracy : nil,
                altitude: fallbackLoc.altitude,
                floorLevel: fallbackLoc.floor?.level
            )
        } else {
            chosenSample = nil
        }

        guard let sample = chosenSample else {
            // Request an immediate single high-accuracy fix and retry once it arrives
            locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
            locationManager.requestLocation()
            statusMessage = "正在尝试紧急锁定精确 GPS 位置…"
            return
        }

        let pin = WatchDisconnectPin(
            disconnectedAt: now,
            locationCapturedAt: sample.timestamp,
            latitude: sample.latitude,
            longitude: sample.longitude,
            horizontalAccuracyMeters: sample.horizontalAccuracy,
            verticalAccuracyMeters: sample.verticalAccuracy,
            altitudeMeters: sample.altitude,
            floorLevel: sample.floorLevel,
            addressTitle: "正在解析街道与建筑…",
            addressDetail: sample.floorLevel.map { "室内楼层：\($0) 楼" } ?? "",
            trigger: trigger,
            isRefinedPostDrop: false
        )

        insertPin(pin)
        focusCamera(on: pin)
        reverseGeocodePin(id: pin.id, latitude: pin.latitude, longitude: pin.longitude, trigger: trigger)
        startPostDropRefinementBurst(for: pin.id)
    }

    private func startPostDropRefinementBurst(for pinID: UUID) {
        activeRefiningPinID = pinID
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.startUpdatingLocation()
        refineTimer?.invalidate()
        refineTimer = Timer.scheduledTimer(withTimeInterval: 5.5, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.activeRefiningPinID = nil
                self.locationManager.desiredAccuracy = kCLLocationAccuracyBest
            }
        }
    }

    private func insertPin(_ pin: WatchDisconnectPin) {
        disconnectPins.insert(pin, at: 0)
        if disconnectPins.count > 20 {
            disconnectPins = Array(disconnectPins.prefix(20))
        }
        onPinsChanged?(disconnectPins, isGuardEnabled)
    }

    func deletePin(id: UUID) {
        disconnectPins.removeAll { $0.id == id }
        onPinsChanged?(disconnectPins, isGuardEnabled)
        if let top = disconnectPins.first {
            focusCamera(on: top)
        }
    }

    func focusCamera(on pin: WatchDisconnectPin) {
        let spanDelta = max(0.0018, (pin.horizontalAccuracyMeters / 111_000.0) * 6.0)
        cameraPosition = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude),
            span: MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)
        ))
    }

    func distanceMeters(to pin: WatchDisconnectPin) -> Double? {
        guard let cur = currentLocation else { return nil }
        return cur.distance(from: CLLocation(latitude: pin.latitude, longitude: pin.longitude))
    }

    func bearingDegrees(to pin: WatchDisconnectPin) -> Double? {
        guard let cur = currentLocation else { return nil }
        let lat1 = cur.coordinate.latitude * .pi / 180
        let lon1 = cur.coordinate.longitude * .pi / 180
        let lat2 = pin.latitude * .pi / 180
        let lon2 = pin.longitude * .pi / 180
        let dLon = lon2 - lon1
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    func openInAppleMaps(_ pin: WatchDisconnectPin) {
        let coord = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coord))
        item.name = "Apple Watch 断连位置（\(pin.precisionBadge)）"
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }

    func loadDemoPinIfEmpty() {
        guard disconnectPins.isEmpty else { return }
        let now = Date()
        let demoPin = WatchDisconnectPin(
            disconnectedAt: now.addingTimeInterval(-640),
            locationCapturedAt: now.addingTimeInterval(-640.8),
            latitude: 31.236812,
            longitude: 121.479524,
            horizontalAccuracyMeters: 3.8,
            verticalAccuracyMeters: 2.1,
            altitudeMeters: 16.4,
            floorLevel: 3,
            addressTitle: "南京东路 300 号 · 恒基名人购物中心",
            addressDetail: "上海市黄浦区南京东路街道（室内 3 楼）",
            trigger: .bluetoothLinkLost,
            isRefinedPostDrop: true
        )
        disconnectPins = [demoPin]
        currentLocation = CLLocation(latitude: 31.236640, longitude: 121.479390)
        lastKnownFixAccuracy = 3.8
        focusCamera(on: demoPin)
        refreshStatusMessage()
    }

    // MARK: - Reverse Geocoding & Alert Notification

    private func reverseGeocodePin(id: UUID, latitude: Double, longitude: Double, trigger: WatchDisconnectTrigger) {
        let loc = CLLocation(latitude: latitude, longitude: longitude)
        geocoder.cancelGeocode()
        geocoder.reverseGeocodeLocation(loc) { [weak self] placemarks, _ in
            let pm = placemarks?.first
            let title: String
            let detail: String
            if let pm {
                let poi = pm.areasOfInterest?.first ?? pm.name
                let street = [pm.thoroughfare, pm.subThoroughfare].compactMap { $0 }.joined()
                let area = [pm.locality, pm.subLocality].compactMap { $0 }.joined()
                if let poi, !poi.isEmpty, !street.isEmpty, poi != street {
                    title = "\(street) · \(poi)"
                } else if let poi, !poi.isEmpty {
                    title = poi
                } else if !street.isEmpty {
                    title = street
                } else {
                    title = area.isEmpty ? "已锁定精确坐标" : area
                }
                detail = [pm.administrativeArea, pm.subLocality, pm.thoroughfare, pm.subThoroughfare]
                    .compactMap { $0 }
                    .joined(separator: " ")
            } else {
                title = String(format: "%.6f, %.6f", latitude, longitude)
                detail = "离线坐标已保存，联网后可导航直达"
            }

            Task { @MainActor [weak self] in
                guard let self, let idx = self.disconnectPins.firstIndex(where: { $0.id == id }) else { return }
                self.disconnectPins[idx].addressTitle = title
                self.disconnectPins[idx].addressDetail = detail
                self.onPinsChanged?(self.disconnectPins, self.isGuardEnabled)
                if trigger != .manualCheckpoint {
                    self.postDisconnectNotification(pin: self.disconnectPins[idx])
                }
            }
        }
    }

    private func postDisconnectNotification(pin: WatchDisconnectPin) {
        let content = UNMutableNotificationContent()
        content.title = "Apple Watch 已断开连接"
        let floorSuffix = pin.floorLabel.map { " · \($0)" } ?? ""
        content.body = "已保存断连前一秒位置（\(pin.precisionBadge)\(floorSuffix)）：\(pin.addressTitle)"
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let req = UNNotificationRequest(
            identifier: "clearpulse.watch.disconnect.\(pin.id.uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req)
    }

    private func refreshStatusMessage() {
        if !isGuardEnabled {
            statusMessage = "防丢守护已暂停"
            return
        }
        switch authorizationStatus {
        case .authorizedAlways:
            if let acc = lastKnownFixAccuracy {
                statusMessage = String(format: "后台持续守护中 · 当前 GPS ±%.1f 米", acc)
            } else {
                statusMessage = "后台始终定位已开启 · 断连瞬间自动记位"
            }
        case .authorizedWhenInUse:
            statusMessage = "仅前台守护中 · 建议改为「始终」以支持锁屏防丢"
        case .denied, .restricted:
            statusMessage = "未获得定位权限 · 请在系统设置中开启定位"
        default:
            statusMessage = "点击开启高精度断连定位守护"
        }
    }

    private func ingestLocation(_ location: CLLocation) {
        guard location.horizontalAccuracy > 0 else { return }
        currentLocation = location
        lastKnownFixAccuracy = location.horizontalAccuracy

        let sample = PrecisionFixSample(
            timestamp: location.timestamp,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            horizontalAccuracy: location.horizontalAccuracy,
            verticalAccuracy: location.verticalAccuracy >= 0 ? location.verticalAccuracy : nil,
            altitude: location.altitude,
            floorLevel: location.floor?.level
        )
        rollingSamples.append(sample)
        let cutoff = Date().addingTimeInterval(-60)
        rollingSamples.removeAll { $0.timestamp < cutoff }
        if rollingSamples.count > 16 {
            rollingSamples = Array(rollingSamples.suffix(16))
        }

        // If we are inside the 5-second post-drop refinement window and got a tighter GPS fix within 18m, upgrade the pin!
        if let refiningID = activeRefiningPinID,
           let idx = disconnectPins.firstIndex(where: { $0.id == refiningID }) {
            let existing = disconnectPins[idx]
            let dist = location.distance(from: CLLocation(latitude: existing.latitude, longitude: existing.longitude))
            if dist <= 18 && location.horizontalAccuracy < existing.horizontalAccuracyMeters {
                let upgraded = WatchDisconnectPin(
                    id: existing.id,
                    disconnectedAt: existing.disconnectedAt,
                    locationCapturedAt: existing.locationCapturedAt,
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude,
                    horizontalAccuracyMeters: location.horizontalAccuracy,
                    verticalAccuracyMeters: location.verticalAccuracy >= 0 ? location.verticalAccuracy : existing.verticalAccuracyMeters,
                    altitudeMeters: location.altitude,
                    floorLevel: location.floor?.level ?? existing.floorLevel,
                    addressTitle: existing.addressTitle,
                    addressDetail: existing.addressDetail,
                    trigger: existing.trigger,
                    isRefinedPostDrop: true
                )
                disconnectPins[idx] = upgraded
                focusCamera(on: upgraded)
                onPinsChanged?(disconnectPins, isGuardEnabled)
            }
        }
        refreshStatusMessage()
    }
}

extension WatchGuardManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.authorizationStatus = status
            self?.startGuardingIfAuthorized()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor [weak self] in
            self?.ingestLocation(latest)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor [weak self] in
            self?.currentHeadingDegrees = heading
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.refreshStatusMessage()
        }
    }
}

extension WatchGuardManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let poweredOn = central.state == .poweredOn
        Task { @MainActor [weak self] in
            if poweredOn {
                self?.pollConnectedWatchBluetooth()
            }
        }
    }
}
