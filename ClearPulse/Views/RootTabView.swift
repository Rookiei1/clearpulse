import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        TabView(selection: $store.selectedTab) {
            TodayView()
                .tabItem {
                    Label("今日", systemImage: "sun.horizon")
                }
                .tag(RootTab.today)

            RecordsView()
                .tabItem {
                    Label("记录", systemImage: "figure.run")
                }
                .tag(RootTab.records)

            AnalyticsView()
                .tabItem {
                    Label("分析", systemImage: "chart.xyaxis.line")
                }
                .tag(RootTab.analytics)
        }
        .tint(ClearTheme.activity)
        .sheet(isPresented: $store.showingSettings) {
            SettingsView()
                .environmentObject(store)
        }
        .sheet(isPresented: $store.showingWatchSheet) {
            WatchSyncSheetView()
                .environmentObject(store)
        }
        .sheet(isPresented: $store.showingGuidedRecorder) {
            GuidedWorkoutRecorderView(initialMode: store.initialGuidedMode)
                .environmentObject(store)
        }
        .sheet(item: $store.selectedWorkoutForSheet) { workout in
            NavigationStack {
                WorkoutDetailView(workout: workout)
            }
        }
        .sheet(item: $store.selectedGuidedSessionForSheet) { session in
            NavigationStack {
                GuidedSessionDetailView(session: session)
                    .environmentObject(store)
            }
        }
    }
}
