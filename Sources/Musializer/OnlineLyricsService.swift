import Foundation

enum LyricsSource: String, Codable, Sendable {
    case embedded = "Embedded"
    case sidecar = "Local File"
    case cached = "Cached"
    case online = "Online (LRCLIB)"
    case manual = "Custom"
}

struct LyricsResult: Sendable {
    let text: String
    let source: LyricsSource
}

enum OnlineLyricsService {
    private struct LRCLibEntry: Decodable, Sendable {
        let trackName: String?
        let artistName: String?
        let albumName: String?
        let duration: Double?
        let syncedLyrics: String?
        let plainLyrics: String?

        var bestLyrics: String? {
            if let synced = syncedLyrics?.trimmingCharacters(in: .whitespacesAndNewlines), !synced.isEmpty {
                return synced
            }
            if let plain = plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines), !plain.isEmpty {
                return plain
            }
            return nil
        }
    }

    static func fetch(
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval
    ) async -> String? {
        let cleanTitle = cleanQuery(title)
        let cleanArtist = cleanQuery(artist == "Unknown Artist" ? "" : artist)
        let cleanAlbum = cleanQuery(album == "Unknown Album" ? "" : album)

        // 1. Try exact match endpoint first
        if !cleanTitle.isEmpty, !cleanArtist.isEmpty,
           let exact = await fetchExact(title: cleanTitle, artist: cleanArtist, album: cleanAlbum, duration: duration) {
            return exact
        }

        // 2. Fallback to search endpoint (handles missing album or slightly different artist/title tags)
        if !cleanTitle.isEmpty,
           let searched = await fetchSearch(title: cleanTitle, artist: cleanArtist, duration: duration) {
            return searched
        }

        return nil
    }

    private static func fetchExact(
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval
    ) async -> String? {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        if !album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        if duration > 1 {
            items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        components.queryItems = items

        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Musializer/1.0 (iOS local music player)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let entry = try? JSONDecoder().decode(LRCLibEntry.self, from: data) else {
            return nil
        }
        return entry.bestLyrics
    }

    private static func fetchSearch(
        title: String,
        artist: String,
        duration: TimeInterval
    ) async -> String? {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        components.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist.isEmpty ? nil : artist),
        ].filter { $0.value != nil }

        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Musializer/1.0 (iOS local music player)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let entries = try? JSONDecoder().decode([LRCLibEntry].self, from: data),
              !entries.isEmpty else {
            return nil
        }

        // Prefer synced lyrics and closest duration match
        let candidates = entries.filter { $0.bestLyrics != nil }
        guard !candidates.isEmpty else { return nil }

        let sorted = candidates.sorted { a, b in
            let aSynced = (a.syncedLyrics?.isEmpty == false)
            let bSynced = (b.syncedLyrics?.isEmpty == false)
            if aSynced != bSynced { return aSynced }
            if duration > 1 {
                let da = abs((a.duration ?? duration) - duration)
                let db = abs((b.duration ?? duration) - duration)
                return da < db
            }
            return false
        }
        return sorted.first?.bestLyrics
    }

    private static func cleanQuery(_ input: String) -> String {
        input
            .replacingOccurrences(of: #"\s*\(.*?(official|audio|video|lyrics|visualizer|hd|hq).*?\)"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s*\[.*?(official|audio|video|lyrics|visualizer|hd|hq).*?\]"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
