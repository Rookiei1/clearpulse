import Foundation

struct PersistedLocalState: Codable {
    var goals: UserGoals = UserGoals()
    var guidedSessions: [GuidedWorkoutSession] = []
    var checkIns: [WatchCheckIn] = []
    var waterByDayKey: [String: Int] = [:]
    var demoModeEnabled: Bool = false
}

final class LocalDataStore {
    private let inMemory: Bool
    private let fileURL: URL
    private var cached: PersistedLocalState

    init(inMemory: Bool = false, directoryURL: URL? = nil) {
        self.inMemory = inMemory
        let baseDir = directoryURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = baseDir.appendingPathComponent("ClearPulse", isDirectory: true)
        self.fileURL = folder.appendingPathComponent("state_v1.json")
        if inMemory {
            self.cached = PersistedLocalState()
        } else {
            self.cached = Self.readFromDisk(url: self.fileURL) ?? PersistedLocalState()
        }
    }

    func load() -> PersistedLocalState {
        cached
    }

    func save(_ state: PersistedLocalState) {
        cached = state
        guard !inMemory else { return }
        do {
            let folder = fileURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(state)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Keep running cleanly without crashing if storage is temporarily unavailable.
        }
    }

    private static func readFromDisk(url: URL) -> PersistedLocalState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(PersistedLocalState.self, from: data)
    }
}
