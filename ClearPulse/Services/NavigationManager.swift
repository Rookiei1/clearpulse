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
    let roadName: String?
    let distanceMeters: Double
    let direction: NavigationTurnDirection
    let targetCoordinate: CLLocationCoordinate2D
}

struct PlaceSuggestionItem: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let subtitle: String
}

@MainActor
final class NavigationManager: NSObject, ObservableObject {
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var currentLocation: CLLocation?
    @Published var searchQuery: String = "" {
        didSet { updateSearchCompleter(query: searchQuery) }
    }
    @Published var searchSuggestions: [PlaceSuggestionItem] = []
    @Published var searchResults: [PlaceSearchItem] = []
    @Published var isSearching: Bool = false

    @Published var travelMode: NavigationTravelMode = .walking
    @Published var selectedDestination: PlaceSearchItem?
    @Published var routeCoordinates: [CLLocationCoordinate2D] = []
    @Published var completedPointIndex: Int = 0
    @Published var steps: [NavStepItem] = []
    @Published var currentStepIndex: Int = 0
    @Published var isNavigating: Bool = false
    @Published var isDemoRoute: Bool = false
    @Published var isFollowingUser: Bool = true
    @Published var routeDistanceMeters: Double = 0
    @Published var routeExpectedSeconds: Double = 0

    // Live countdowns updated continuously as GPS moves
    @Published var liveDistanceToNextTurnMeters: Double = 0
    @Published var liveRemainingDistanceMeters: Double = 0
    @Published var liveRemainingSeconds: Double = 0
    @Published var currentRoadName: String = ""
    @Published var statusError: String?

    @Published var cameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)

    var onSyncToWatch: ((WatchNavigationPayload) -> Void)?
    var onNavigationEnded: (() -> Void)?

    private let locationManager = CLLocationManager()
    private let searchCompleter = MKLocalSearchCompleter()
    private var lastWatchPushDate: Date = .distantPast
    private var lastRerouteDate: Date = .distantPast
    private var offRouteSince: Date?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = 3
        locationManager.activityType = .fitness
        authorizationStatus = locationManager.authorizationStatus

        searchCompleter.delegate = self
        searchCompleter.resultTypes = [.address, .pointOfInterest]
    }

    var currentStep: NavStepItem? {
        guard steps.indices.contains(currentStepIndex) else { return nil }
        return steps[currentStepIndex]
    }

    var passedCoordinates: [CLLocationCoordinate2D] {
        guard routeCoordinates.count >= 2, completedPointIndex > 0 else { return [] }
        let end = min(completedPointIndex, routeCoordinates.count - 1)
        return Array(routeCoordinates[0...end])
    }

    var remainingCoordinates: [CLLocationCoordinate2D] {
        guard routeCoordinates.count >= 2 else { return routeCoordinates }
        let start = min(max(0, completedPointIndex), routeCoordinates.count - 2)
        return Array(routeCoordinates[start..<routeCoordinates.count])
    }

    func requestLocationPermission() {
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
    }

    func centerOnUser() {
        isFollowingUser = true
        if let loc = currentLocation {
            cameraPosition = .region(MKCoordinateRegion(
                center: loc.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.0055, longitudeDelta: 0.0055)
            ))
        } else {
            requestLocationPermission()
            cameraPosition = .userLocation(fallback: .automatic)
        }
    }

    func toggleOverviewAndFollow() {
        if isFollowingUser {
            isFollowingUser = false
            fitCameraToRoute(routeCoordinates)
        } else {
            centerOnUser()
        }
    }

    private func updateSearchCompleter(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isNavigating else {
            searchSuggestions = []
            return
        }
        if let loc = currentLocation {
            searchCompleter.region = MKCoordinateRegion(
                center: loc.coordinate,
                latitudinalMeters: 25_000,
                longitudinalMeters: 25_000
            )
        }
        searchCompleter.queryFragment = trimmed
    }

    func selectSuggestion(_ suggestion: PlaceSuggestionItem) async {
        searchQuery = suggestion.title
        searchSuggestions = []
        await searchPlaces(overrideQuery: suggestion.subtitle.isEmpty ? suggestion.title : "\(suggestion.title) \(suggestion.subtitle)")
        if let first = searchResults.first {
            await selectDestinationAndPlan(first)
        }
    }

    func searchPlaces(overrideQuery: String? = nil) async {
        let trimmed = (overrideQuery ?? searchQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        isSearching = true
        searchSuggestions = []
        statusError = nil

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        if let loc = currentLocation {
            request.region = MKCoordinateRegion(
                center: loc.coordinate,
                latitudinalMeters: 25_000,
                longitudinalMeters: 25_000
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
                statusError = "未找到匹配地点，换个路名或地标试试。"
            }
        } catch {
            statusError = "地点搜索失败：\(error.localizedDescription)"
        }
        isSearching = false
    }

    func selectDestinationAndPlan(_ place: PlaceSearchItem) async {
        selectedDestination = place
        searchResults = []
        searchSuggestions = []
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
            if isNavigating {
                pushPayloadToWatch(force: true)
            }
        }
    }

    private func calculateRealRoute(to place: PlaceSearchItem) async {
        let originCoord: CLLocationCoordinate2D
        if let loc = currentLocation {
            originCoord = loc.coordinate
        } else {
            requestLocationPermission()
            statusError = "正在获取定位，请允许定位权限后重试。"
            return
        }

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: originCoord))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
        request.transportType = (travelMode == .driving) ? .automobile : .walking
        request.requestsAlternateRoutes = false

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
        completedPointIndex = 0
        routeDistanceMeters = route.distance
        if travelMode == .cycling {
            routeExpectedSeconds = max(60, route.distance / 4.2)
        } else {
            routeExpectedSeconds = route.expectedTravelTime
        }

        var parsedSteps: [NavStepItem] = route.steps.compactMap { step in
            let text = step.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty || step.distance > 12 else { return nil }
            let stepCoords = extractCoordinates(from: step.polyline)
            let target = stepCoords.last ?? destination.coordinate
            let label = text.isEmpty ? "沿当前道路前行" : text
            return NavStepItem(
                instruction: label,
                roadName: WatchNavigationPayload.extractRoadName(from: label),
                distanceMeters: max(10, step.distance),
                direction: NavigationTurnDirection.infer(from: label),
                targetCoordinate: target
            )
        }
        if parsedSteps.isEmpty {
            parsedSteps = [
                NavStepItem(
                    instruction: "沿路线前往 \(destination.name)",
                    roadName: destination.name,
                    distanceMeters: route.distance,
                    direction: .straight,
                    targetCoordinate: destination.coordinate
                )
            ]
        }
        steps = parsedSteps
        currentStepIndex = 0
        liveDistanceToNextTurnMeters = parsedSteps.first?.distanceMeters ?? route.distance
        liveRemainingDistanceMeters = route.distance
        liveRemainingSeconds = routeExpectedSeconds
        currentRoadName = parsedSteps.first?.roadName ?? destination.name
        offRouteSince = nil
        fitCameraToRoute(coords)
    }

    func startNavigation() {
        guard !routeCoordinates.isEmpty, selectedDestination != nil else { return }
        isNavigating = true
        isFollowingUser = true
        if !isDemoRoute {
            locationManager.startUpdatingLocation()
            if let loc = currentLocation {
                followCamera(around: loc.coordinate)
            }
        }
        pushPayloadToWatch(force: true)
    }

    func stopNavigation(notifyWatch: Bool = true) {
        isNavigating = false
        offRouteSince = nil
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
            let loc = CLLocation(latitude: step.targetCoordinate.latitude, longitude: step.targetCoordinate.longitude)
            currentLocation = loc
            completedPointIndex = nearestPointIndex(to: loc.coordinate)
            liveDistanceToNextTurnMeters = step.distanceMeters
            liveRemainingDistanceMeters = steps.dropFirst(currentStepIndex).reduce(0) { $0 + $1.distanceMeters }
            let speedMps: Double = travelMode == .driving ? 9.0 : (travelMode == .cycling ? 4.2 : 1.35)
            liveRemainingSeconds = max(60, liveRemainingDistanceMeters / speedMps)
            currentRoadName = step.roadName ?? selectedDestination?.name ?? ""
        }
        pushPayloadToWatch(force: true)
    }

    /// Deterministic demo route with real street names & waypoints for simulator preview.
    func startDemoNavigation(autoBegin: Bool = true) {
        let coords: [CLLocationCoordinate2D] = [
            CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737),
            CLLocationCoordinate2D(latitude: 31.2314, longitude: 121.4739),
            CLLocationCoordinate2D(latitude: 31.2325, longitude: 121.4742),
            CLLocationCoordinate2D(latitude: 31.2340, longitude: 121.4748),
            CLLocationCoordinate2D(latitude: 31.2342, longitude: 121.4766),
            CLLocationCoordinate2D(latitude: 31.2345, longitude: 121.4782),
            CLLocationCoordinate2D(latitude: 31.2357, longitude: 121.4789),
            CLLocationCoordinate2D(latitude: 31.2368, longitude: 121.4795),
            CLLocationCoordinate2D(latitude: 31.2375, longitude: 121.4808),
            CLLocationCoordinate2D(latitude: 31.2382, longitude: 121.4820)
        ]
        let dest = PlaceSearchItem(
            name: "滨江慢跑公园 · 北门",
            subtitle: "中山东一路 · 滨江步道",
            coordinate: coords.last!
        )
        selectedDestination = dest
        isDemoRoute = true
        statusError = nil
        routeCoordinates = coords
        completedPointIndex = 1
        routeDistanceMeters = 1350
        routeExpectedSeconds = travelMode == .driving ? 240 : (travelMode == .cycling ? 360 : 960)
        currentLocation = CLLocation(latitude: coords[1].latitude, longitude: coords[1].longitude)
        steps = [
            NavStepItem(instruction: "前方 180 米右转进入南京东路", roadName: "南京东路", distanceMeters: 180, direction: .right, targetCoordinate: coords[3]),
            NavStepItem(instruction: "直行 420 米后向左前方进入中山东一路", roadName: "中山东一路", distanceMeters: 420, direction: .slightLeft, targetCoordinate: coords[7]),
            NavStepItem(instruction: "前方 260 米左转进入滨江步道", roadName: "滨江步道", distanceMeters: 260, direction: .left, targetCoordinate: coords[9]),
            NavStepItem(instruction: "到达 滨江慢跑公园 · 北门", roadName: "滨江慢跑公园", distanceMeters: 30, direction: .arrive, targetCoordinate: coords[9])
        ]
        currentStepIndex = 0
        liveDistanceToNextTurnMeters = 180
        liveRemainingDistanceMeters = 1220
        liveRemainingSeconds = 880
        currentRoadName = "南京东路"
        fitCameraToRoute(coords)
        if autoBegin {
            isNavigating = true
            pushPayloadToWatch(force: true)
        }
    }

    func pushPayloadToWatch(force: Bool = false) {
        guard isNavigating, let dest = selectedDestination else { return }
        let now = Date()
        if !force && now.timeIntervalSince(lastWatchPushDate) < 1.5 { return }
        lastWatchPushDate = now

        let activeStep = currentStep
        let curCoord = currentLocation?.coordinate ?? routeCoordinates.first
        let nextTarget = activeStep?.targetCoordinate ?? dest.coordinate

        let distToNext: Double
        if !isDemoRoute, let cur = currentLocation {
            let targetLoc = CLLocation(latitude: nextTarget.latitude, longitude: nextTarget.longitude)
            distToNext = max(10, cur.distance(from: targetLoc))
        } else {
            distToNext = liveDistanceToNextTurnMeters > 0 ? liveDistanceToNextTurnMeters : (activeStep?.distanceMeters ?? 150)
        }

        let remainingDist: Double
        if !isDemoRoute, let cur = currentLocation {
            remainingDist = max(distToNext, computeRemainingPolylineMeters(from: cur.coordinate, startIndex: completedPointIndex))
        } else {
            remainingDist = liveRemainingDistanceMeters > 0 ? liveRemainingDistanceMeters : steps.dropFirst(currentStepIndex).reduce(0) { $0 + $1.distanceMeters }
        }

        let speedMps: Double = travelMode == .driving ? 9.0 : (travelMode == .cycling ? 4.2 : 1.35)
        let remSeconds = max(60, remainingDist / speedMps)

        liveDistanceToNextTurnMeters = distToNext
        liveRemainingDistanceMeters = remainingDist
        liveRemainingSeconds = remSeconds
        currentRoadName = activeStep?.roadName ?? dest.name

        let bearing: Double
        if let cur = curCoord {
            bearing = computeBearing(from: cur, to: nextTarget)
        } else {
            bearing = 0
        }

        // High-resolution route polyline (up to 140 points) so Apple Watch renders true street turns accurately
        let (downsampled, mappedCompletedIdx) = downsampleCoordsPreservingProgress(
            routeCoordinates,
            completedIndex: completedPointIndex,
            maxCount: 140
        )

        let upcoming: [WatchNavStepSummary] = steps.dropFirst(currentStepIndex).prefix(5).enumerated().map { offset, item in
            WatchNavStepSummary(
                id: currentStepIndex + offset,
                direction: item.direction,
                instruction: item.instruction,
                roadName: item.roadName,
                distanceMeters: offset == 0 ? distToNext : item.distanceMeters
            )
        }

        let payload = WatchNavigationPayload(
            isActive: true,
            destinationName: dest.name,
            travelMode: travelMode,
            direction: activeStep?.direction ?? .straight,
            instruction: activeStep?.instruction ?? "沿路线前往 \(dest.name)",
            currentRoadName: activeStep?.roadName ?? dest.name,
            distanceToNextTurnMeters: distToNext,
            remainingDistanceMeters: remainingDist,
            remainingSeconds: remSeconds,
            bearingDegrees: bearing,
            currentLocation: curCoord.map { NavCoord(lat: $0.latitude, lon: $0.longitude) },
            nextTurnLocation: NavCoord(lat: nextTarget.latitude, lon: nextTarget.longitude),
            destinationLocation: NavCoord(lat: dest.coordinate.latitude, lon: dest.coordinate.longitude),
            routePoints: downsampled.map { NavCoord(lat: $0.latitude, lon: $0.longitude) },
            completedPointIndex: mappedCompletedIdx,
            upcomingSteps: upcoming,
            stepIndex: currentStepIndex,
            totalSteps: steps.count
        )
        onSyncToWatch?(payload)
    }

    // MARK: - Geometry & Real-World Route Tracking Helpers

    private func extractCoordinates(from polyline: MKPolyline) -> [CLLocationCoordinate2D] {
        let count = polyline.pointCount
        guard count > 0 else { return [] }
        var coords = Array(repeating: CLLocationCoordinate2D(), count: count)
        polyline.getCoordinates(&coords, range: NSRange(location: 0, length: count))
        return coords
    }

    private func downsampleCoordsPreservingProgress(
        _ coords: [CLLocationCoordinate2D],
        completedIndex: Int,
        maxCount: Int
    ) -> ([CLLocationCoordinate2D], Int) {
        guard coords.count > maxCount, maxCount > 2 else {
            return (coords, min(max(0, completedIndex), max(0, coords.count - 1)))
        }
        let step = Double(coords.count - 1) / Double(maxCount - 1)
        let sampled = (0..<maxCount).map { i in
            let idx = min(coords.count - 1, Int((Double(i) * step).rounded()))
            return coords[idx]
        }
        let ratio = Double(min(max(0, completedIndex), coords.count - 1)) / Double(max(1, coords.count - 1))
        let mappedIdx = min(sampled.count - 1, max(0, Int((ratio * Double(sampled.count - 1)).rounded())))
        return (sampled, mappedIdx)
    }

    private func nearestPointIndex(to coord: CLLocationCoordinate2D) -> Int {
        guard !routeCoordinates.isEmpty else { return 0 }
        let userLoc = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        var bestIdx = completedPointIndex
        var bestDist = Double.greatestFiniteMagnitude
        // Search forward window first, fall back to full route if needed
        let start = max(0, completedPointIndex - 5)
        for i in start..<routeCoordinates.count {
            let p = routeCoordinates[i]
            let d = userLoc.distance(from: CLLocation(latitude: p.latitude, longitude: p.longitude))
            if d < bestDist {
                bestDist = d
                bestIdx = i
            }
        }
        return bestIdx
    }

    private func computeRemainingPolylineMeters(from coord: CLLocationCoordinate2D, startIndex: Int) -> Double {
        guard routeCoordinates.count >= 2 else { return 0 }
        let clamped = min(max(0, startIndex), routeCoordinates.count - 1)
        var total = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
            .distance(from: CLLocation(latitude: routeCoordinates[clamped].latitude, longitude: routeCoordinates[clamped].longitude))
        if clamped + 1 < routeCoordinates.count {
            for i in clamped..<(routeCoordinates.count - 1) {
                let a = CLLocation(latitude: routeCoordinates[i].latitude, longitude: routeCoordinates[i].longitude)
                let b = CLLocation(latitude: routeCoordinates[i + 1].latitude, longitude: routeCoordinates[i + 1].longitude)
                total += a.distance(from: b)
            }
        }
        return total
    }

    private func fitCameraToRoute(_ coords: [CLLocationCoordinate2D]) {
        guard !coords.isEmpty else { return }
        let lats = coords.map(\.latitude)
        let lons = coords.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.006, (maxLat - minLat) * 1.5),
            longitudeDelta: max(0.006, (maxLon - minLon) * 1.5)
        )
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
    }

    private func followCamera(around coord: CLLocationCoordinate2D) {
        let delta: Double = travelMode == .driving ? 0.0065 : 0.0032
        cameraPosition = .region(MKCoordinateRegion(
            center: coord,
            span: MKCoordinateSpan(latitudeDelta: delta, longitudeDelta: delta)
        ))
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

        // Update route polyline progress
        let nearestIdx = nearestPointIndex(to: location.coordinate)
        if nearestIdx > completedPointIndex {
            completedPointIndex = nearestIdx
        }

        // Follow camera smoothly on iPhone
        if isFollowingUser {
            followCamera(around: location.coordinate)
        }

        // Check off-route drift (>65m for >14s -> auto-reroute!)
        if routeCoordinates.indices.contains(nearestIdx) {
            let nearestCoord = routeCoordinates[nearestIdx]
            let offRouteDist = location.distance(from: CLLocation(latitude: nearestCoord.latitude, longitude: nearestCoord.longitude))
            if offRouteDist > 65 {
                let now = Date()
                if offRouteSince == nil {
                    offRouteSince = now
                } else if let since = offRouteSince,
                          now.timeIntervalSince(since) > 14,
                          now.timeIntervalSince(lastRerouteDate) > 25,
                          let dest = selectedDestination {
                    lastRerouteDate = now
                    offRouteSince = nil
                    Task {
                        await calculateRealRoute(to: dest)
                        pushPayloadToWatch(force: true)
                    }
                    return
                }
            } else {
                offRouteSince = nil
            }
        }

        // Advance turn when passing within 25m of next turn waypoint
        let target = CLLocation(latitude: step.targetCoordinate.latitude, longitude: step.targetCoordinate.longitude)
        let dist = location.distance(from: target)
        if dist < 25 && currentStepIndex + 1 < steps.count {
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

extension NavigationManager: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let items = completer.results.prefix(6).map {
            PlaceSuggestionItem(title: $0.title, subtitle: $0.subtitle)
        }
        Task { @MainActor [weak self] in
            self?.searchSuggestions = items
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}
}
