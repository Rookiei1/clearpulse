import MapKit
import SwiftUI

struct NavigationTabView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var nav: NavigationManager
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                mapCanvas
                VStack(spacing: 10) {
                    if nav.isNavigating, let step = nav.currentStep {
                        activeTurnBanner(step: step)
                    } else {
                        searchAndModeHeader
                    }

                    if !nav.searchResults.isEmpty && !nav.isNavigating {
                        searchResultsList
                    }

                    if let err = nav.statusError {
                        Text(err)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ClearTheme.heart)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ClearTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ClearTheme.cardBorder, lineWidth: 1))
                    }

                    Spacer()

                    bottomActionDeck
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 16)
            }
            .background(ClearTheme.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                if nav.authorizationStatus == .notDetermined && !store.demoModeEnabled {
                    nav.requestLocationPermission()
                }
            }
        }
    }

    // MARK: - MapKit Canvas

    private var mapCanvas: some View {
        Map(position: $nav.cameraPosition) {
            UserAnnotation()

            if nav.routeCoordinates.count >= 2 {
                MapPolyline(coordinates: nav.routeCoordinates)
                    .stroke(ClearTheme.activity, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }

            if nav.isDemoRoute, let cur = nav.currentLocation {
                Annotation("当前位置", coordinate: cur.coordinate) {
                    Circle()
                        .fill(ClearTheme.sleep)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(.white, lineWidth: 3))
                }
            }

            if let dest = nav.selectedDestination {
                Marker(dest.name, coordinate: dest.coordinate)
                    .tint(ClearTheme.heart)
            }
        }
        .mapStyle(.standard(elevation: .flat))
        .ignoresSafeArea(edges: .top)
    }

    // MARK: - Search & Travel Mode Bar

    private var searchAndModeHeader: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ClearTheme.inkSecondary)
                TextField("搜索目的地（同步手表箭头与路径）", text: $nav.searchQuery)
                    .font(.system(size: 14))
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .onSubmit {
                        Task { await nav.searchPlaces() }
                    }
                if !nav.searchQuery.isEmpty {
                    Button {
                        nav.searchQuery = ""
                        nav.searchResults = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(ClearTheme.inkSecondary)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    searchFocused = false
                    Task { await nav.searchPlaces() }
                } label: {
                    Text("搜索")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(ClearTheme.activity, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(ClearTheme.cardSurface.opacity(0.96), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(ClearTheme.cardBorder, lineWidth: 1))

            HStack(spacing: 8) {
                ForEach(NavigationTravelMode.allCases, id: \.self) { m in
                    Button {
                        Task { await nav.recalculateForTravelMode(m) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: m.symbolName)
                                .font(.system(size: 12, weight: .semibold))
                            Text(m.displayName)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(nav.travelMode == m ? .white : ClearTheme.inkPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            nav.travelMode == m ? ClearTheme.activity : ClearTheme.cardSurface.opacity(0.95),
                            in: Capsule()
                        )
                        .overlay(Capsule().stroke(ClearTheme.cardBorder, lineWidth: nav.travelMode == m ? 0 : 1))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    nav.centerOnUser()
                } label: {
                    Image(systemName: "location.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ClearTheme.activity)
                        .frame(width: 34, height: 34)
                        .background(ClearTheme.cardSurface.opacity(0.96), in: Circle())
                        .overlay(Circle().stroke(ClearTheme.cardBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Search Results Dropdown

    private var searchResultsList: some View {
        VStack(spacing: 0) {
            ForEach(Array(nav.searchResults.enumerated()), id: \.element.id) { idx, place in
                if idx > 0 {
                    Divider().overlay(ClearTheme.cardBorder)
                }
                Button {
                    searchFocused = false
                    Task { await nav.selectDestinationAndPlan(place) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundStyle(ClearTheme.activity)
                            .font(.system(size: 18))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Text(place.subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(ClearTheme.inkSecondary)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                }
                .buttonStyle(.plain)
            }
        }
        .background(ClearTheme.cardSurface.opacity(0.98), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(ClearTheme.cardBorder, lineWidth: 1))
    }

    // MARK: - Active Turn-by-Turn Banner

    private func activeTurnBanner(step: NavStepItem) -> some View {
        ClearCard(padding: 16) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(ClearTheme.activity)
                        .frame(width: 54, height: 54)
                    Image(systemName: step.direction.symbolName)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(WatchNavigationPayload.formatMeters(step.distanceMeters))
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(ClearTheme.inkPrimary)
                            .monospacedDigit()
                        Text(step.direction.shortLabel)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ClearTheme.activity)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(ClearTheme.activity.opacity(0.12), in: Capsule())
                    }
                    Text(step.instruction)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - Bottom Action Card

    private var bottomActionDeck: some View {
        ClearCard(padding: 15) {
            if nav.isNavigating, let dest = nav.selectedDestination {
                VStack(spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Image(systemName: "applewatch")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(ClearTheme.activity)
                                Text("手表已同步箭头与路径")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(ClearTheme.activity)
                            }
                            Text("\(dest.name) · \(WatchNavigationPayload.formatMeters(nav.routeDistanceMeters)) · \(WatchNavigationPayload.formatETA(nav.routeExpectedSeconds))")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(ClearTheme.inkPrimary)
                                .lineLimit(1)
                        }
                        Spacer()
                    }

                    HStack(spacing: 10) {
                        if nav.isDemoRoute {
                            Button {
                                nav.advanceDemoStep()
                            } label: {
                                Text("下一步转向")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(ClearTheme.sleep)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(ClearTheme.sleep.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            nav.pushPayloadToWatch(force: true)
                        } label: {
                            Text("重推手表")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ClearTheme.activity)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(ClearTheme.activity.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            nav.stopNavigation(notifyWatch: true)
                        } label: {
                            Text("结束导航")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(ClearTheme.heart, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if let dest = nav.selectedDestination, !nav.routeCoordinates.isEmpty {
                VStack(spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(dest.name)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Text("\(nav.travelMode.displayName) · \(WatchNavigationPayload.formatMeters(nav.routeDistanceMeters)) · 约 \(WatchNavigationPayload.formatETA(nav.routeExpectedSeconds))")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(ClearTheme.inkSecondary)
                        }
                        Spacer()
                    }

                    Button {
                        nav.startNavigation()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "location.north.fill")
                            Text("开始导航并同步 Apple Watch")
                        }
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(ClearTheme.activity, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("手机定位 · 手表实时看箭头/路径")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ClearTheme.inkPrimary)
                        Text("搜索目的地开始导航，手表抬腕即看大箭头与地图折线")
                            .font(.system(size: 11))
                            .foregroundStyle(ClearTheme.inkSecondary)
                    }
                    Spacer()
                    Button {
                        nav.startDemoNavigation(autoBegin: true)
                    } label: {
                        Text("演示")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ClearTheme.activity)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background(ClearTheme.activity.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
