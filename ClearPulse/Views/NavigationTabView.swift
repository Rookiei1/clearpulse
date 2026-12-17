import MapKit
import SwiftUI

struct NavigationTabView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var nav: NavigationManager
    @FocusState private var searchFocused: Bool
    @State private var showingStepsSheet: Bool = false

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

                    if !nav.isNavigating {
                        if !nav.searchSuggestions.isEmpty && nav.searchResults.isEmpty {
                            suggestionsList
                        } else if !nav.searchResults.isEmpty {
                            searchResultsList
                        }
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
            .sheet(isPresented: $showingStepsSheet) {
                routeStepsSheet
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .onAppear {
                if nav.authorizationStatus == .notDetermined && !store.demoModeEnabled {
                    nav.requestLocationPermission()
                }
            }
        }
    }

    // MARK: - MapKit Canvas (Two-Tone Route + Next Turn Marker + Real Road Details)

    private var mapCanvas: some View {
        Map(position: $nav.cameraPosition) {
            UserAnnotation()

            if nav.passedCoordinates.count >= 2 {
                MapPolyline(coordinates: nav.passedCoordinates)
                    .stroke(Color.gray.opacity(0.45), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }

            if nav.remainingCoordinates.count >= 2 {
                MapPolyline(coordinates: nav.remainingCoordinates)
                    .stroke(.white, style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: nav.remainingCoordinates)
                    .stroke(ClearTheme.activity, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }

            if nav.isNavigating, let step = nav.currentStep, step.direction != .arrive {
                Annotation("", coordinate: step.targetCoordinate) {
                    Circle()
                        .fill(ClearTheme.amber)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(.white, lineWidth: 2.5))
                }
            }

            if nav.isDemoRoute, let cur = nav.currentLocation {
                Annotation("我", coordinate: cur.coordinate) {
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
        .mapStyle(.standard(elevation: .flat, showsTraffic: nav.travelMode == .driving))
        .ignoresSafeArea(edges: .top)
    }

    // MARK: - Search & Travel Mode Bar

    private var searchAndModeHeader: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ClearTheme.inkSecondary)
                TextField("输入目的地或路名", text: $nav.searchQuery)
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
                        nav.searchSuggestions = []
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

    // MARK: - Instant Autocomplete Suggestions & Search Results

    private var suggestionsList: some View {
        VStack(spacing: 0) {
            ForEach(Array(nav.searchSuggestions.enumerated()), id: \.element.id) { idx, item in
                if idx > 0 {
                    Divider().overlay(ClearTheme.cardBorder)
                }
                Button {
                    searchFocused = false
                    Task { await nav.selectSuggestion(item) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(ClearTheme.inkSecondary)
                            .font(.system(size: 13))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(ClearTheme.inkPrimary)
                                .lineLimit(1)
                            if !item.subtitle.isEmpty {
                                Text(item.subtitle)
                                    .font(.system(size: 11))
                                    .foregroundStyle(ClearTheme.inkSecondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
            }
        }
        .background(ClearTheme.cardSurface.opacity(0.98), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(ClearTheme.cardBorder, lineWidth: 1))
    }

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

    // MARK: - Active Turn-by-Turn Banner (Live Countdown + Road Name)

    private func activeTurnBanner(step: NavStepItem) -> some View {
        ClearCard(padding: 15) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(ClearTheme.activity)
                        .frame(width: 52, height: 52)
                    Image(systemName: step.direction.symbolName)
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(WatchNavigationPayload.formatMeters(nav.liveDistanceToNextTurnMeters))
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .foregroundStyle(ClearTheme.inkPrimary)
                            .monospacedDigit()
                        if let road = step.roadName {
                            Text(road)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(ClearTheme.activity)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(ClearTheme.activity.opacity(0.12), in: Capsule())
                                .lineLimit(1)
                        }
                    }
                    Text(step.instruction)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(ClearTheme.inkSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)

                Button {
                    nav.toggleOverviewAndFollow()
                } label: {
                    Image(systemName: nav.isFollowingUser ? "map" : "location.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ClearTheme.activity)
                        .frame(width: 34, height: 34)
                        .background(ClearTheme.activity.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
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
                            Text(dest.name)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                                .lineLimit(1)
                            Text("剩 \(WatchNavigationPayload.formatMeters(nav.liveRemainingDistanceMeters)) · 约 \(WatchNavigationPayload.formatETA(nav.liveRemainingSeconds)) · 已同步手表地图")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(ClearTheme.inkSecondary)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            showingStepsSheet = true
                        } label: {
                            Label("路线", systemImage: "list.bullet")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(ClearTheme.subtleSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 10) {
                        if nav.isDemoRoute {
                            Button {
                                nav.advanceDemoStep()
                            } label: {
                                Text("下一步")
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
                            Text("同步手表")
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
                            Text("结束")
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
                        Button {
                            showingStepsSheet = true
                        } label: {
                            Text("路线(\(nav.steps.count))")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(ClearTheme.inkPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(ClearTheme.subtleSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        nav.startNavigation()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "location.north.fill")
                            Text("开始导航（手表显示道路与路线）")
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
                    Text("搜索目的地开始导航，手表同步道路与路线")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(ClearTheme.inkSecondary)
                    Spacer()
                    Button {
                        nav.startDemoNavigation(autoBegin: true)
                    } label: {
                        Text("演示")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ClearTheme.activity)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(ClearTheme.activity.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Turn-by-Turn Road Steps Sheet

    private var routeStepsSheet: some View {
        NavigationStack {
            List {
                ForEach(Array(nav.steps.enumerated()), id: \.element.id) { idx, step in
                    HStack(spacing: 12) {
                        Image(systemName: step.direction.symbolName)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(idx == nav.currentStepIndex ? ClearTheme.activity : ClearTheme.inkSecondary)
                            .frame(width: 28, height: 28)
                            .background(
                                (idx == nav.currentStepIndex ? ClearTheme.activity : ClearTheme.inkSecondary).opacity(0.12),
                                in: Circle()
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.instruction)
                                .font(.system(size: 14, weight: idx == nav.currentStepIndex ? .bold : .regular))
                                .foregroundStyle(ClearTheme.inkPrimary)
                            Text(WatchNavigationPayload.formatMeters(step.distanceMeters))
                                .font(.system(size: 12))
                                .foregroundStyle(ClearTheme.inkSecondary)
                                .monospacedDigit()
                        }
                    }
                }
            }
            .navigationTitle("途经道路与转向")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
