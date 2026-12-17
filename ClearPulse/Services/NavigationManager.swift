import CoreLocation
import Foundation
import MapKit
import SwiftUI

struct PlaceSearchItem: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D

    static func == (lhs: PlaceSearchItem, rhs: PlaceSearchItem) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct NavStepItem: Identifiable {
    let id = UUID()
    let instruction: String
    let distanceMeters: Double
    let direction: NavigationTurnDirection
    let targetCoordinate: CLLocationCoordinate2D
}

@MainActor
final class NavigationManager: NSObject, ObservableObject {
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var currentLocation: CLLocation?
    @Published var searchQuery: String = ""
    @Published var searchResults: [PlaceSearchItem] = []
    @Published var isSearching: Bool = false

    @Published var travelMode: NavigationTravelMode = .walking
    @Published var selectedDestination: PlaceSearchItem?
    @Published var routeCoordinates: [CLLocationCoordinate2D] = []
    @Published var steps: [NavStepItem] = []
    @Published var currentStepIndex: Int = 0
    @Published var isNavigating: Bool = false
    @Published var isDemoRoute: Bool = false
    @Published var routeDistanceMeters: Double = 0
    @Published var routeExpectedSeconds: Double = 0
    @Published var statusError: String?

    @Published var cameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)

    var onSyncToWatch: ((WatchNavigationPayload) -> Void)?
    var onNavigationEnded: (() -> Void)?

    private let locationManager = CLLocationManager()
    private var lastWatchPushDate: Date = .distantPast

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = 5
        authorizationStatus = locationManager.authorizationStatus
    }

    var currentStep: NavStepItem? {
        guard steps.indices.contains(currentStepIndex) else { return nil }
        return steps[currentStepIndex]
    }

    func requestLocationPermission() {
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
    }

    func centerOnUser() {
        if let loc = currentLocation {
            cameraPosition = .region(MKCoordinateRegion(
                center: loc.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
            ))
        } else {
            requestLocationPermission()
            cameraPosition = .userLocation(fallback: .automatic)
        }
    }

    func searchPlaces() async {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        isSearching = true
        statusError = nil

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        if let loc = currentLocation {
            request.region = MKCoordinateRegion(
                center: loc.coordinate,
                latitudinalMeters: 15_000,
                longitudinalMeters: 15_000
            )
        }

        do {
            let response = try await MKLocalSearch(request: request).start()
            searchResults = response.mapItems.prefix(8).map { item in
                let name = item.name ?? trimmed
                let addr = [item.placemark.subLocality, item.placemark.thoroughfare, item.placemark.subThoroughfare]
                    .compactMap { $0 }
                    .joined()
                return PlaceSearchItem(
                    name: name,
                    subtitle: addr.isEmpty ? (item.placemark.locality ?? "附近地点") : addr,
                    coordinate: item.placemark.coordinate
                )
            }
            if searchResults.isEmpty {
                statusError = "未找到匹配的地点，换个关键词试试。"
            }
        } catch {
            statusError = "地点搜索失败：\(error.localizedDescription)"
        }
        isSearching = false
    }

    func selectDestinationAndPlan(_ place: PlaceSearchItem) async {
        selectedDestination = place
        searchResults = []
        isDemoRoute = false
        statusError = nil
        await calculateRealRoute(to: place)
    }

    func recalculateForTravelMode(_ mode: NavigationTravelMode) async {
        travelMode = mode
        if isDemoRoute {
            startDemoNavigation(autoBegin: isNavigating)
            return
        }
        if let dest = selectedDestination {
            await calculateRealRoute(to: dest)
        }
    }

    private func calculateRealRoute(to place: PlaceSearchItem) async {
        let originCoord: CLLocationCoordinate2D
        if let loc = currentLocation {
            originCoord = loc.coordinate
        } else {
            requestLocationPermission()
            statusError = "尚未获取到当前定位，请先允许定位权限，或点下方「演示路线」体验手表同步。"
            return
        }

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: originCoord))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
        request.transportType = (travelMode == .driving) ? .automobile : .walking

        do {
            let response = try await MKDirections(request: request).calculate()
            guard let route = response.routes.first else {
                statusError = "暂时无法规划到达该地点的路线。"
                return
            }
            applyRoute(route, destination: place)
        } catch {
            statusError = "路线规划失败：\(error.localizedDescription)"
        }
    }

    private func applyRoute(_ route: MKRoute, destination: PlaceSearchItem) {
        let coords = extractCoordinates(from: route.polyline)
        routeCoordinates = coords
        routeDistanceMeters = route.distance
        // Estimate cycling time (~4.2 m/s) when walking geometry is used for cycling mode.
        if travelMode == .cycling {
            routeExpectedSeconds = max(60, route.distance / 4.2)
        } else {
            routeExpectedSeconds = route.expectedTravelTime
        }

        var parsedSteps: [NavStepItem] = route.steps.compactMap { step in
            let text = step.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty || step.distance > 15 else { return nil }
            let stepCoords = extractCoordinates(from: step.polyline)
            let target = stepCoords.last ?? destination.coordinate
            let label = text.isEmpty ? "沿当前道路前行" : text
            return NavStepItem(
                instruction: label,
                distanceMeters: max(10, step.distance),
                direction: NavigationTurnDirection.infer(from: label),
                targetCoordinate: target
            )
        }
        if parsedSteps.isEmpty {
            parsedSteps = [
                NavStepItem(
                    instruction: "直行前往 \(destination.name)",
                    distanceMeters: route.distance,
                    direction: .straight,
                    targetCoordinate: destination.coordinate
                )
            ]
        }
        steps = parsedSteps
        currentStepIndex = 0
        fitCameraToRoute(coords)
    }

    func startNavigation() {
        guard !routeCoordinates.isEmpty, selectedDestination != nil else { return }
        isNavigating = true
        if !isDemoRoute {
            locationManager.startUpdatingLocation()
        }
        pushPayloadToWatch(force: true)
    }

    func stopNavigation(notifyWatch: Bool = true) {
        isNavigating = false
        if notifyWatch {
            onNavigationEnded?()
        }
    }

    func advanceDemoStep() {
        guard isDemoRoute, !steps.isEmpty else { return }
        if currentStepIndex + 1 < steps.count {
            currentStepIndex += 1
        } else {
            currentStepIndex = 0
        }
        if let step = currentStep {
            currentLocation = CLLocation(latitude: step.targetCoordinate.latitude, longitude: step.targetCoordinate.longitude)
        }
        pushPayloadToWatch(force: true)
    }

    /// Deterministic demo route so users & simulator screenshots can preview iPhone + Watch navigation immediately.
    func startDemoNavigation(autoBegin: Bool = true) {
        let coords: [CLLocationCoordinate2D] = [
            CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737),
            CLLocationCoordinate2D(latitude: 31.2321, longitude: 121.4741),
            CLLocationCoordinate2D(latitude: 31.2340, longitude: 121.4748),
            CLLocationCoordinate2D(latitude: 31.2345, longitude: 121.4782),
            CLLocationCoordinate2D(latitude: 31.2368, longitude: 121.4795),
            CLLocationCoordinate2D(latitude: 31.2382, longitude: 121.4820)
        ]
        let dest = PlaceSearchItem(
            name: "滨江慢跑公园 · 北门",
            subtitle: "演示导航路径 · 同步手表箭头与地图",
            coordinate: coords.last!
        )
        selectedDestination = dest
        isDemoRoute = true
        statusError = nil
        routeCoordinates = coords
        routeDistanceMeters = 1350
        routeExpectedSeconds = travelMode == .driving ? 240 : (travelMode == .cycling ? 360 : 960)
        currentLocation = CLLocation(latitude: coords[0].latitude, longitude: coords[0].longitude)
        steps = [
            NavStepItem(instruction: "前方 180 米右转进入南京东路步行道", distanceMeters: 180, direction: .right, targetCoordinate: coords[2]),
            NavStepItem(instruction: "直行 420 米后向左前方进入中山东一路", distanceMeters: 420, direction: .slightLeft, targetCoordinate: coords[4]),
            NavStepItem(instruction: "前方 260 米左转进入滨江步道", distanceMeters: 260, direction: .left, targetCoordinate: coords[5]),
            NavStepItem(instruction: "到达 滨江慢跑公园 · 北门", distanceMeters: 30, direction: .arrive, targetCoordinate: coords[5])
        ]
        currentStepIndex = 0
        fitCameraToRoute(coords)
        if autoBegin {
            isNavigating = true
            pushPayloadToWatch(force: true)
        }
    }

    func pushPayloadToWatch(force: Bool = false) {
        guard isNavigating, let dest = selectedDestination else { return }
        let now = Date()
        if !force && now.timeIntervalSince(lastWatchPushDate) < 1.8 { return }
        lastWatchPushDate = now

        let activeStep = currentStep
        let curCoord = currentLocation?.coordinate ?? routeCoordinates.first
        let nextTarget = activeStep?.targetCoordinate ?? dest.coordinate

        let distToNext: Double
        if !isDemoRoute, let cur = currentLocation {
            let targetLoc = CLLocation(latitude: nextTarget.latitude, longitude: nextTarget.longitude)
            distToNext = max(10, cur.distance(from: targetLoc))
        } else {
            distToNext = activeStep?.distanceMeters ?? 150
        }

        let remainingDist: Double
        if !isDemoRoute, let cur = currentLocation {
            let destLoc = CLLocation(latitude: dest.coordinate.latitude, longitude: dest.coordinate.longitude)
            remainingDist = max(distToNext, cur.distance(from: destLoc))
        } else {
            remainingDist = steps.dropFirst(currentStepIndex).reduce(0) { $0 + $1.distanceMeters }
        }

        let speedMps: Double = travelMode == .driving ? 9.0 : (travelMode == .cycling ? 4.2 : 1.35)
        let remSeconds = max(60, remainingDist / speedMps)

        let bearing: Double
        if let cur = curCoord {
            bearing = computeBearing(from: cur, to: nextTarget)
        } else {
            bearing = 0
        }

        let downsampled = downsampleCoords(routeCoordinates, maxCount: 44)
        let payload = WatchNavigationPayload(
            isActive: true,
            destinationName: dest.name,
            travelMode: travelMode,
            direction: activeStep?.direction ?? .straight,
            instruction: activeStep?.instruction ?? "沿路线前往 \(dest.name)",
            distanceToNextTurnMeters: distToNext,
            remainingDistanceMeters: remainingDist,
            remainingSeconds: remSeconds,
            bearingDegrees: bearing,
            currentLocation: curCoord.map { NavCoord(lat: $0.latitude, lon: $0.longitude) },
            destinationLocation: NavCoord(lat: dest.coordinate.latitude, lon: dest.coordinate.longitude),
            routePoints: downsampled.map { NavCoord(lat: $0.latitude, lon: $0.longitude) },
            stepIndex: currentStepIndex,
            totalSteps: steps.count
        )
        onSyncToWatch?(payload)
    }

    // MARK: - Geometry Helpers

    private func extractCoordinates(from polyline: MKPolyline) -> [CLLocationCoordinate2D] {
        let count = polyline.pointCount
        guard count > 0 else { return [] }
        var coords = Array(repeating: CLLocationCoordinate2D(), count: count)
        polyline.getCoordinates(&coords, range: NSRange(location: 0, length: count))
        return coords
    }

    private func downsampleCoords(_ coords: [CLLocationCoordinate2D], maxCount: Int) -> [CLLocationCoordinate2D] {
        guard coords.count > maxCount, maxCount > 2 else { return coords }
        let step = Double(coords.count - 1) / Double(maxCount - 1)
        return (0..<maxCount).map { i in
            let idx = min(coords.count - 1, Int((Double(i) * step).rounded()))
            return coords[idx]
        }
    }

    private func fitCameraToRoute(_ coords: [CLLocationCoordinate2D]) {
        guard !coords.isEmpty else { return }
        let lats = coords.map(\.latitude)
        let lons = coords.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.008, (maxLat - minLat) * 1.55),
            longitudeDelta: max(0.008, (maxLon - minLon) * 1.55)
        )
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
    }

    private func computeBearing(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) -> Double {
        let lat1 = start.latitude * .pi / 180
        let lon1 = start.longitude * .pi / 180
        let lat2 = end.latitude * .pi / 180
        let lon2 = end.longitude * .pi / 180
        let dLon = lon2 - lon1
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let deg = atan2(y, x) * 180 / .pi
        return (deg + 360).truncatingRemainder(dividingBy: 360)
    }

    private func evaluateProgress(with location: CLLocation) {
        guard isNavigating, !isDemoRoute, let step = currentStep else { return }
        let target = CLLocation(latitude: step.targetCoordinate.latitude, longitude: step.targetCoordinate.longitude)
        let dist = location.distance(from: target)
        if dist < 28 && currentStepIndex + 1 < steps.count {
            currentStepIndex += 1
            pushPayloadToWatch(force: true)
        } else {
            pushPayloadToWatch(force: false)
        }
    }
}

extension NavigationManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self?.locationManager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor [weak self] in
            guard let self, !self.isDemoRoute else { return }
            self.currentLocation = latest
            self.evaluateProgress(with: latest)
        }
    }
}
