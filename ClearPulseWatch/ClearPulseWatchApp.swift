import SwiftUI

@main
struct ClearPulseWatchApp: App {
    @StateObject private var sessionManager = WatchSessionManager()

    var body: some Scene {
        WindowGroup {
            WatchRootView(
                sessionManager: sessionManager,
                alarmScheduler: sessionManager.alarmScheduler
            )
        }
    }
}
