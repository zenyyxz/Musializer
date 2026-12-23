import Foundation
#if os(iOS)
import WidgetKit
#endif

struct WidgetSnapshot: Codable, Sendable {
    var title: String
    var artist: String
    var album: String
    var isPlaying: Bool
    var progress: Double
    var currentTime: TimeInterval
    var duration: TimeInterval
    var totalSongs: Int
    var favoriteCount: Int
    var totalPlays: Int
    var listenedMinutes: Int
    var updatedAt: Date
}

enum WidgetBridge {
    static let appGroupID = "group.com.zendx.Musializer"
    static let snapshotKey = "musializer.widget.snapshot"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    @MainActor
    static func save(
        track: Track?,
        isPlaying: Bool,
        currentTime: TimeInterval,
        duration: TimeInterval,
        library: LibraryStore?
    ) {
        let totalSongs = library?.tracks.count ?? 0
        let favoriteCount = library?.favoriteTracks.count ?? 0
        let totalPlays = library?.tracks.reduce(0) { $0 + $1.playCount } ?? 0
        let listenedSeconds = library?.tracks.reduce(0.0) { $0 + ($1.listenedSeconds ?? 0) } ?? 0

        let snapshot = WidgetSnapshot(
            title: track?.title ?? "Ready to Play",
            artist: track?.artist ?? "Open Musializer",
            album: track?.album ?? "Local Library",
            isPlaying: isPlaying,
            progress: duration > 0 ? min(max(currentTime / duration, 0), 1) : 0,
            currentTime: max(currentTime, 0),
            duration: max(duration, 0),
            totalSongs: totalSongs,
            favoriteCount: favoriteCount,
            totalPlays: totalPlays,
            listenedMinutes: Int((listenedSeconds / 60.0).rounded()),
            updatedAt: Date()
        )

        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: snapshotKey)
        }

        #if os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
