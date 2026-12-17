import MapKit
import SwiftUI
import WatchKit

/// Apple Watch SE 2 real-time navigation view receiving turn-by-turn arrow + route polyline from iPhone.
/// One tap toggles between crisp high-contrast Turn Arrow mode and live MapKit Route Path mode.
struct WatchNavigationView: View {
    @ObservedObject var sessionManager: WatchSessionManager
    @State private var showMapMode: Bool = false
    @State private var cameraPosition: MapCameraPosition = .automatic

    private let mint = Color(red: 0.10, green: 0.78, blue: 0.70)
    private let indigo = Color(red: 0.45, green: 0.54, blue: 0.98)
    private let coral = Color(red: 0.95, green: 0.42, blue: 0.42)

    var body: some View {
        if let nav = sessionManager.activeNavigation, nav.isActive {
            if showMapMode {
                mapRouteView(nav)
            } else {
                arrowGuidanceView(nav)
            }
        } else {
            emptyNavView
        }
    }

    // MARK: - Mode 1: High-Contrast Turn Arrow (1-second wrist glance)

    private func arrowGuidanceView(_ nav: WatchNavigationPayload) -> some View {
        VStack(spacing: 6) {
            HStack {
                Image(systemName: nav.travelMode.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(mint)
                Text(nav.destinationName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button {
                    showMapMode = true
                } label: {
                    Image(systemName: "map.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(mint)
                        .padding(5)
                        .background(mint.opacity(0.18), in: Circle())
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 2)

            Image(systemName: nav.direction.symbolName)
                .font(.system(size: 46, weight: .bold))
                .foregroundStyle(nav.direction == .arrive ? indigo : mint)

            Text(WatchNavigationPayload.formatMeters(nav.distanceToNextTurnMeters))
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()

            Text(nav.instruction.isEmpty ? nav.direction.shortLabel : nav.instruction)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            Spacer(minLength: 2)

            HStack {
                Text("剩 \(WatchNavigationPayload.formatMeters(nav.remainingDistanceMeters)) · \(WatchNavigationPayload.formatETA(nav.remainingSeconds))")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Button {
                    sessionManager.endNavigationFromWatch()
                } label: {
                    Text("结束")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(coral)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
    }

    // MARK: - Mode 2: Live MapKit Route Polyline on Watch

    private func mapRouteView(_ nav: WatchNavigationPayload) -> some View {
        let coords = nav.routePoints.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let region = computeRegion(coords: coords, current: nav.currentLocation, dest: nav.destinationLocation)

        return ZStack(alignment: .topTrailing) {
            Map(position: $cameraPosition) {
                if coords.count >= 2 {
                    MapPolyline(coordinates: coords)
                        .stroke(mint, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
                if let cur = nav.currentLocation {
                    Annotation("我", coordinate: CLLocationCoordinate2D(latitude: cur.lat, longitude: cur.lon)) {
                        Circle()
                            .fill(indigo)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                    }
                }
                if let dest = nav.destinationLocation {
                    Marker(nav.destinationName, coordinate: CLLocationCoordinate2D(latitude: dest.lat, longitude: dest.lon))
                        .tint(coral)
                }
            }
            .ignoresSafeArea()
            .onAppear {
                cameraPosition = .region(region)
            }
            .onChange(of: nav.currentLocation) { _, _ in
                cameraPosition = .region(region)
            }

            VStack {
                HStack {
                    Spacer()
                    Button {
                        showMapMode = false
                    } label: {
                        Image(systemName: nav.direction.symbolName)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(7)
                            .background(mint, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: nav.direction.symbolName)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(mint)
                    Text(WatchNavigationPayload.formatMeters(nav.distanceToNextTurnMeters))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                    Spacer()
                    Text(WatchNavigationPayload.formatETA(nav.remainingSeconds))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(.black.opacity(0.78), in: Capsule())
            }
            .padding(6)
        }
    }

    private var emptyNavView: some View {
        VStack(spacing: 8) {
            Image(systemName: "location.north.line")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(mint)
            Text("手表导航")
                .font(.system(size: 14, weight: .bold))
            Text("在手机「导航」页搜索目的地并开始后，这里会实时显示大箭头与路线地图。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 8)
    }

    private func computeRegion(coords: [CLLocationCoordinate2D], current: NavCoord?, dest: NavCoord?) -> MKCoordinateRegion {
        if let cur = current, let d = dest {
            let center = CLLocationCoordinate2D(latitude: (cur.lat + d.lat) / 2, longitude: (cur.lon + d.lon) / 2)
            let span = MKCoordinateSpan(
                latitudeDelta: max(0.005, abs(cur.lat - d.lat) * 1.6),
                longitudeDelta: max(0.005, abs(cur.lon - d.lon) * 1.6)
            )
            return MKCoordinateRegion(center: center, span: span)
        }
        if let first = coords.first {
            return MKCoordinateRegion(center: first, span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01))
        }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737),
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        )
    }
}
