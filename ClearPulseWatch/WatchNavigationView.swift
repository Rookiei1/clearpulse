import MapKit
import SwiftUI
import WatchKit

private enum WatchNavDisplayMode {
    case map
    case arrow
    case steps
}

/// Real-world Apple Watch SE 2 turn-by-turn road & route navigation view.
/// Defaults directly to a full-bleed Apple Maps street/road view with two-tone route polyline,
/// next-turn intersection marker, road name HUD, Digital Crown zoom, and 1-tap switch to Arrow or Road Steps list.
struct WatchNavigationView: View {
    @ObservedObject var sessionManager: WatchSessionManager
    @State private var displayMode: WatchNavDisplayMode = .map
    @State private var overviewMode: Bool = false
    @State private var cameraPosition: MapCameraPosition = .automatic

    private let mint = Color(red: 0.10, green: 0.78, blue: 0.70)
    private let indigo = Color(red: 0.45, green: 0.54, blue: 0.98)
    private let coral = Color(red: 0.95, green: 0.42, blue: 0.42)
    private let amber = Color(red: 0.96, green: 0.65, blue: 0.18)

    var body: some View {
        if let nav = sessionManager.activeNavigation, nav.isActive {
            switch displayMode {
            case .map:
                roadMapView(nav)
            case .arrow:
                arrowView(nav)
            case .steps:
                roadStepsView(nav)
            }
        } else {
            idleNavView
        }
    }

    // MARK: - Mode 1 (Default): Full-Bleed Real Road & Route Map

    private func roadMapView(_ nav: WatchNavigationPayload) -> some View {
        let allCoords = nav.routePoints.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let splitIdx = min(max(0, nav.completedPointIndex), max(0, allCoords.count - 1))
        let passedCoords: [CLLocationCoordinate2D] = (allCoords.count >= 2 && splitIdx > 0)
            ? Array(allCoords[0...splitIdx])
            : []
        let remainingCoords: [CLLocationCoordinate2D] = allCoords.count >= 2
            ? Array(allCoords[min(splitIdx, allCoords.count - 2)..<allCoords.count])
            : allCoords

        let region = computeCameraRegion(nav: nav, coords: allCoords)
        let roadHeadline = nav.currentRoadName ?? (nav.instruction.isEmpty ? nav.direction.shortLabel : nav.instruction)

        return ZStack {
            Map(position: $cameraPosition) {
                // Passed road segment (muted)
                if passedCoords.count >= 2 {
                    MapPolyline(coordinates: passedCoords)
                        .stroke(Color.gray.opacity(0.65), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }

                // Remaining road route (crisp white casing + bright mint route line)
                if remainingCoords.count >= 2 {
                    MapPolyline(coordinates: remainingCoords)
                        .stroke(.white.opacity(0.92), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                    MapPolyline(coordinates: remainingCoords)
                        .stroke(mint, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                }

                // Next turn intersection dot
                if let turn = nav.nextTurnLocation, nav.direction != .arrive {
                    Annotation("", coordinate: CLLocationCoordinate2D(latitude: turn.lat, longitude: turn.lon)) {
                        Circle()
                            .fill(amber)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                    }
                }

                // Live user position puck
                if let cur = nav.currentLocation {
                    Annotation("", coordinate: CLLocationCoordinate2D(latitude: cur.lat, longitude: cur.lon)) {
                        Circle()
                            .fill(indigo)
                            .frame(width: 11, height: 11)
                            .overlay(Circle().stroke(.white, lineWidth: 2.5))
                    }
                }

                // Destination marker
                if let dest = nav.destinationLocation {
                    Annotation("", coordinate: CLLocationCoordinate2D(latitude: dest.lat, longitude: dest.lon)) {
                        Image(systemName: "flag.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(coral, .white)
                    }
                }
            }
            .mapStyle(.standard(elevation: .flat))
            .ignoresSafeArea()
            .onAppear {
                cameraPosition = .region(region)
            }
            .onChange(of: nav.currentLocation) { _, _ in
                cameraPosition = .region(computeCameraRegion(nav: nav, coords: allCoords))
            }
            .onChange(of: overviewMode) { _, _ in
                cameraPosition = .region(computeCameraRegion(nav: nav, coords: allCoords))
            }

            // Floating HUD overlays (top turn/road banner + compact bottom controls)
            VStack(spacing: 0) {
                // Top maneuver + road name pill
                HStack(spacing: 6) {
                    Image(systemName: nav.direction.symbolName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(mint)
                        .frame(width: 22)

                    VStack(alignment: .leading, spacing: 0) {
                        Text(WatchNavigationPayload.formatMeters(nav.distanceToNextTurnMeters))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                        Text(roadHeadline)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 2)

                    Button {
                        overviewMode.toggle()
                        WKInterfaceDevice.current().play(.click)
                    } label: {
                        Image(systemName: overviewMode ? "location.fill" : "map")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(Color.white.opacity(0.18), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.black.opacity(0.80), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Spacer()

                // Bottom ETA + mode switch + end button
                HStack(spacing: 5) {
                    Text("\(WatchNavigationPayload.formatMeters(nav.remainingDistanceMeters)) · \(WatchNavigationPayload.formatETA(nav.remainingSeconds))")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    Button {
                        displayMode = .steps
                        WKInterfaceDevice.current().play(.click)
                    } label: {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.18), in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        displayMode = .arrow
                        WKInterfaceDevice.current().play(.click)
                    } label: {
                        Image(systemName: nav.direction.symbolName)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(mint, in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        sessionManager.endNavigationFromWatch()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(coral, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.black.opacity(0.80), in: Capsule())
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
    }

    // MARK: - Mode 2: Big Turn Arrow + Road Name

    private func arrowView(_ nav: WatchNavigationPayload) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(nav.destinationName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button {
                    displayMode = .map
                } label: {
                    Image(systemName: "map.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(mint)
                        .padding(5)
                        .background(mint.opacity(0.18), in: Circle())
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 2)

            Image(systemName: nav.direction.symbolName)
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(nav.direction == .arrive ? indigo : mint)

            Text(WatchNavigationPayload.formatMeters(nav.distanceToNextTurnMeters))
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()

            Text(nav.instruction.isEmpty ? nav.direction.shortLabel : nav.instruction)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .multilineTextAlignment(.center)
                .lineLimit(2)

            if nav.upcomingSteps.count > 1 {
                let next = nav.upcomingSteps[1]
                HStack(spacing: 4) {
                    Text("随后")
                        .foregroundStyle(.secondary)
                    Image(systemName: next.direction.symbolName)
                        .foregroundStyle(amber)
                    Text(next.roadName ?? next.direction.shortLabel)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .font(.system(size: 10, weight: .semibold))
            }

            Spacer(minLength: 2)

            HStack {
                Text("剩 \(WatchNavigationPayload.formatMeters(nav.remainingDistanceMeters)) · \(WatchNavigationPayload.formatETA(nav.remainingSeconds))")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Button("结束") {
                    sessionManager.endNavigationFromWatch()
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(coral)
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
    }

    // MARK: - Mode 3: Upcoming Road & Turn List

    private func roadStepsView(_ nav: WatchNavigationPayload) -> some View {
        ScrollView {
            VStack(spacing: 6) {
                HStack {
                    Text("前方道路")
                        .font(.system(size: 13, weight: .bold))
                    Spacer()
                    Button("地图") {
                        displayMode = .map
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(mint)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 4)

                ForEach(nav.upcomingSteps) { step in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: step.direction.symbolName)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(step.id == nav.stepIndex ? mint : .secondary)
                            .frame(width: 20)
                            .padding(.top, 2)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(WatchNavigationPayload.formatMeters(step.distanceMeters))
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(step.id == nav.stepIndex ? .white : .secondary)
                            Text(step.instruction)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(step.id == nav.stepIndex ? 0.95 : 0.72))
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(7)
                    .background(
                        (step.id == nav.stepIndex ? mint.opacity(0.18) : Color.white.opacity(0.08)),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Idle State (Minimal)

    private var idleNavView: some View {
        VStack(spacing: 8) {
            Image(systemName: "map.fill")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(mint)
            Text("道路导航")
                .font(.system(size: 15, weight: .bold))
            Text("在手机「导航」开始后，此处显示实景道路与路线")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 8)
    }

    // MARK: - Street-Level Follow Camera vs Full Route Overview

    private func computeCameraRegion(nav: WatchNavigationPayload, coords: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        if !overviewMode, let cur = nav.currentLocation {
            // Street-level zoom (~260m walking / ~480m driving) so real roads & intersections are crystal clear
            let delta: Double = nav.travelMode == .driving ? 0.0046 : 0.0024
            // Gently bias center toward next turn so user sees more road ahead
            var centerLat = cur.lat
            var centerLon = cur.lon
            if let turn = nav.nextTurnLocation {
                let dLat = turn.lat - cur.lat
                let dLon = turn.lon - cur.lon
                let mag = hypot(dLat, dLon)
                if mag > 0.00005 {
                    let shift = delta * 0.16
                    centerLat += (dLat / mag) * shift
                    centerLon += (dLon / mag) * shift
                }
            }
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: centerLat, longitude: centerLon),
                span: MKCoordinateSpan(latitudeDelta: delta, longitudeDelta: delta)
            )
        }

        // Full route overview
        if !coords.isEmpty {
            let lats = coords.map(\.latitude)
            let lons = coords.map(\.longitude)
            if let minLat = lats.min(), let maxLat = lats.max(),
               let minLon = lons.min(), let maxLon = lons.max() {
                let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
                let span = MKCoordinateSpan(
                    latitudeDelta: max(0.004, (maxLat - minLat) * 1.45),
                    longitudeDelta: max(0.004, (maxLon - minLon) * 1.45)
                )
                return MKCoordinateRegion(center: center, span: span)
            }
        }

        if let cur = nav.currentLocation {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: cur.lat, longitude: cur.lon),
                span: MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004)
            )
        }

        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737),
            span: MKCoordinateSpan(latitudeDelta: 0.006, longitudeDelta: 0.006)
        )
    }
}
