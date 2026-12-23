import Foundation

enum TrackSource: String, Codable, Sendable {
    case localFile
    case mediaLibrary
}

struct Track: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval
    var source: TrackSource
    /// Relative path inside Documents directory for `.localFile`, or persistentID string for `.mediaLibrary`
    var location: String
    var artworkCacheKey: String?
    var dateAdded: Date
    var playCount: Int
    var lastPlayed: Date?
    var isFavorite: Bool
    var lyrics: String?
    /// Total actual seconds listened (excludes skipped time). Optional for backwards-compatible JSON decoding.
    var listenedSeconds: TimeInterval?

    init(
        id: UUID = UUID(),
        title: String,
        artist: String = "Unknown Artist",
        album: String = "Unknown Album",
        duration: TimeInterval = 0,
        source: TrackSource,
        location: String,
        artworkCacheKey: String? = nil,
        dateAdded: Date = Date(),
        playCount: Int = 0,
        lastPlayed: Date? = nil,
        isFavorite: Bool = false,
        lyrics: String? = nil,
        listenedSeconds: TimeInterval? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.source = source
        self.location = location
        self.artworkCacheKey = artworkCacheKey
        self.dateAdded = dateAdded
        self.playCount = playCount
        self.lastPlayed = lastPlayed
        self.isFavorite = isFavorite
        self.lyrics = lyrics
        self.listenedSeconds = listenedSeconds
    }

    var formattedDuration: String {
        Self.formatTime(duration)
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let mins = total / 60
        let secs = total % 60
        if mins >= 60 {
            let hrs = mins / 60
            let remMins = mins % 60
            return String(format: "%d:%02d:%02d", hrs, remMins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }
}

struct Playlist: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var name: String
    var trackIDs: [UUID]
    var createdAt: Date

    init(id: UUID = UUID(), name: String, trackIDs: [UUID] = [], createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.trackIDs = trackIDs
        self.createdAt = createdAt
    }
}

enum RepeatMode: String, CaseIterable, Codable, Sendable {
    case off
    case all
    case one

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var systemImage: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    var label: String {
        switch self {
        case .off: return "Repeat Off"
        case .all: return "Repeat All"
        case .one: return "Repeat One"
        }
    }
}

enum SortOption: String, CaseIterable, Identifiable, Sendable {
    case title = "Title"
    case artist = "Artist"
    case album = "Album"
    case recentlyAdded = "Recently Added"
    case mostPlayed = "Most Played"
    case duration = "Duration"

    var id: String { rawValue }
}

enum SleepTimerOption: Identifiable, Equatable, Sendable {
    case off
    case minutes(Int)
    case endOfTrack

    var id: String {
        switch self {
        case .off: return "off"
        case .minutes(let m): return "m\(m)"
        case .endOfTrack: return "eot"
        }
    }

    var label: String {
        switch self {
        case .off: return "Off"
        case .minutes(let m): return "\(m) min"
        case .endOfTrack: return "End of Track"
        }
    }

    static let presets: [SleepTimerOption] = [
        .off,
        .minutes(5),
        .minutes(15),
        .minutes(30),
        .minutes(45),
        .minutes(60),
        .endOfTrack,
    ]
}

struct AlbumGroup: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let artist: String
    let tracks: [Track]
    var artworkCacheKey: String? { tracks.first(where: { $0.artworkCacheKey != nil })?.artworkCacheKey }
}

struct ArtistGroup: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let tracks: [Track]
    var artworkCacheKey: String? { tracks.first(where: { $0.artworkCacheKey != nil })?.artworkCacheKey }
}

struct PersistedLibrary: Codable, Sendable {
    var tracks: [Track]
    var playlists: [Playlist]
    var recentTrackIDs: [UUID]
}
