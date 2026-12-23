import AVFoundation
import Foundation
import Observation
#if os(iOS)
import MediaPlayer
import UIKit
#endif

@MainActor
@Observable
final class LibraryStore {
    var tracks: [Track] = []
    var playlists: [Playlist] = []
    var recentTrackIDs: [UUID] = []
    var isImporting = false
    var statusMessage: String?

    private let fileManager = FileManager.default
    private let documentsURL: URL
    private let musicDirectoryURL: URL
    private let storeURL: URL
    private let appleMusicDisconnectedKey = "library.appleMusicDisconnected"
    private var isScanning = false
    var isAppleMusicDisconnected: Bool = false

    init() {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.documentsURL = docs
        self.musicDirectoryURL = docs.appendingPathComponent("Music", isDirectory: true)
        self.storeURL = docs.appendingPathComponent("library.json")
        self.isAppleMusicDisconnected = UserDefaults.standard.bool(forKey: appleMusicDisconnectedKey)

        try? fileManager.createDirectory(at: musicDirectoryURL, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Derived Collections

    var mediaLibraryTrackCount: Int {
        tracks.filter { $0.source == .mediaLibrary }.count
    }

    var localMusicFolderTrackCount: Int {
        tracks.filter { $0.source == .localFile && $0.location.hasPrefix("Music/") }.count
    }

    var isAppleMusicConnected: Bool {
        if mediaLibraryTrackCount > 0 { return true }
        if isAppleMusicDisconnected { return false }
        #if os(iOS)
        return MPMediaLibrary.authorizationStatus() == .authorized
        #else
        return false
        #endif
    }

    var isAppleMusicPermissionGranted: Bool {
        #if os(iOS)
        return MPMediaLibrary.authorizationStatus() == .authorized
        #else
        return false
        #endif
    }

    var favoriteTracks: [Track] {
        tracks.filter { $0.isFavorite }
    }

    var recentTracks: [Track] {
        let lookup = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        return recentTrackIDs.compactMap { lookup[$0] }
    }

    var mostPlayedTracks: [Track] {
        tracks
            .filter { $0.playCount > 0 }
            .sorted { $0.playCount > $1.playCount }
    }

    var albums: [AlbumGroup] {
        let grouped = Dictionary(grouping: tracks) { "\($0.album.lowercased())|\($0.artist.lowercased())" }
        return grouped.map { key, items in
            let sorted = items.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            let first = sorted[0]
            return AlbumGroup(id: key, name: first.album, artist: first.artist, tracks: sorted)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var artists: [ArtistGroup] {
        let grouped = Dictionary(grouping: tracks) { $0.artist.lowercased() }
        return grouped.map { key, items in
            let sorted = items.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            return ArtistGroup(id: key, name: sorted[0].artist, tracks: sorted)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func sortedTracks(_ option: SortOption, filter query: String = "") -> [Track] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let base: [Track]
        if trimmed.isEmpty {
            base = tracks
        } else {
            let q = trimmed.lowercased()
            base = tracks.filter {
                $0.title.lowercased().contains(q)
                || $0.artist.lowercased().contains(q)
                || $0.album.lowercased().contains(q)
            }
        }

        switch option {
        case .title:
            return base.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist:
            return base.sorted {
                let cmp = $0.artist.localizedCaseInsensitiveCompare($1.artist)
                return cmp == .orderedSame
                    ? $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                    : cmp == .orderedAscending
            }
        case .album:
            return base.sorted {
                let cmp = $0.album.localizedCaseInsensitiveCompare($1.album)
                return cmp == .orderedSame
                    ? $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                    : cmp == .orderedAscending
            }
        case .recentlyAdded:
            return base.sorted { $0.dateAdded > $1.dateAdded }
        case .mostPlayed:
            return base.sorted {
                $0.playCount == $1.playCount
                    ? $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                    : $0.playCount > $1.playCount
            }
        case .duration:
            return base.sorted { $0.duration > $1.duration }
        }
    }

    func track(for id: UUID) -> Track? {
        tracks.first { $0.id == id }
    }

    func tracks(in playlist: Playlist) -> [Track] {
        let lookup = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        return playlist.trackIDs.compactMap { lookup[$0] }
    }

    func url(for track: Track) -> URL? {
        switch track.source {
        case .localFile:
            let fileURL = documentsURL.appendingPathComponent(track.location)
            return fileManager.fileExists(atPath: fileURL.path) ? fileURL : nil
        case .mediaLibrary:
            #if os(iOS)
            guard let pid = UInt64(track.location) else { return nil }
            let predicate = MPMediaPropertyPredicate(
                value: NSNumber(value: pid),
                forProperty: MPMediaItemPropertyPersistentID
            )
            let query = MPMediaQuery.songs()
            query.addFilterPredicate(predicate)
            return query.items?.first?.assetURL
            #else
            return nil
            #endif
        }
    }

    // MARK: - Persistence

    private func load() {
        guard fileManager.fileExists(atPath: storeURL.path) else { return }
        do {
            let data = try Data(contentsOf: storeURL)
            let decoded = try JSONDecoder().decode(PersistedLibrary.self, from: data)
            self.tracks = decoded.tracks
            self.playlists = decoded.playlists
            self.recentTrackIDs = decoded.recentTrackIDs
            if deduplicateLocalTracks() > 0 {
                save()
            }
        } catch {
            // Keep empty defaults if store cannot be decoded
        }
    }

    func save() {
        let snapshot = PersistedLibrary(
            tracks: tracks,
            playlists: playlists,
            recentTrackIDs: recentTrackIDs
        )
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: storeURL, options: .atomic)
        } catch {
            // Non-fatal
        }
    }

    // MARK: - Importing & Scanning Local Files

    func importFiles(from urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isImporting = true
        defer { isImporting = false }

        var importedCount = 0

        for sourceURL in urls {
            let accessing = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if accessing { sourceURL.stopAccessingSecurityScopedResource() }
            }

            let ext = sourceURL.pathExtension.lowercased()
            guard MetadataExtractor.supportedExtensions.contains(ext) else { continue }

            let destinationURL = uniqueDestinationURL(for: sourceURL.lastPathComponent)
            do {
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
                let relativePath = "Music/\(destinationURL.lastPathComponent)"
                if let newTrack = await buildTrack(from: destinationURL, relativePath: relativePath) {
                    tracks.append(newTrack)
                    importedCount += 1
                }
            } catch {
                // Skip unreadable or duplicate failure
            }
        }

        if importedCount > 0 {
            save()
            statusMessage = "Imported \(importedCount) song\(importedCount == 1 ? "" : "s")"
        }
    }

    @discardableResult
    private func deduplicateLocalTracks() -> Int {
        var keptByLocation: [String: Track] = [:]
        var remappedIDs: [UUID: UUID] = [:]
        var result: [Track] = []
        var removedCount = 0

        for track in tracks {
            guard track.source == .localFile else {
                result.append(track)
                continue
            }

            if let existing = keptByLocation[track.location],
               let existingIdx = result.firstIndex(where: { $0.id == existing.id }) {
                // Keep the richer entry (more plays, listened time, favorite, lyrics)
                let keepNew = (track.playCount > existing.playCount)
                    || (track.playCount == existing.playCount && (track.listenedSeconds ?? 0) > (existing.listenedSeconds ?? 0))
                    || (track.isFavorite && !existing.isFavorite)

                if keepNew {
                    var merged = track
                    merged.isFavorite = track.isFavorite || existing.isFavorite
                    merged.playCount = max(track.playCount, existing.playCount)
                    merged.listenedSeconds = max(track.listenedSeconds ?? 0, existing.listenedSeconds ?? 0)
                    if merged.lyrics == nil { merged.lyrics = existing.lyrics }
                    #if os(iOS)
                    ArtworkCache.shared.remove(forKey: existing.artworkCacheKey)
                    #endif
                    remappedIDs[existing.id] = merged.id
                    result[existingIdx] = merged
                    keptByLocation[track.location] = merged
                } else {
                    var merged = existing
                    merged.isFavorite = existing.isFavorite || track.isFavorite
                    merged.playCount = max(existing.playCount, track.playCount)
                    merged.listenedSeconds = max(existing.listenedSeconds ?? 0, track.listenedSeconds ?? 0)
                    if merged.lyrics == nil { merged.lyrics = track.lyrics }
                    #if os(iOS)
                    ArtworkCache.shared.remove(forKey: track.artworkCacheKey)
                    #endif
                    remappedIDs[track.id] = merged.id
                    result[existingIdx] = merged
                    keptByLocation[track.location] = merged
                }
                removedCount += 1
            } else {
                keptByLocation[track.location] = track
                result.append(track)
            }
        }

        if removedCount > 0 {
            tracks = result
            recentTrackIDs = recentTrackIDs.map { remappedIDs[$0] ?? $0 }
            var seenRecent = Set<UUID>()
            recentTrackIDs = recentTrackIDs.filter { seenRecent.insert($0).inserted }

            for i in playlists.indices {
                var seen = Set<UUID>()
                playlists[i].trackIDs = playlists[i].trackIDs
                    .map { remappedIDs[$0] ?? $0 }
                    .filter { seen.insert($0).inserted }
            }
        }

        return removedCount
    }

    func rescanLocalFolders() async {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }

        var existingLocalPaths = Set(tracks.filter { $0.source == .localFile }.map(\.location))
        var discovered: [(URL, String)] = []

        // Scan both Documents root (Files app drops) and Documents/Music
        for (folder, prefix) in [(musicDirectoryURL, "Music"), (documentsURL, "")] {
            guard let entries = try? fileManager.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for entry in entries {
                let ext = entry.pathExtension.lowercased()
                guard MetadataExtractor.supportedExtensions.contains(ext) else { continue }
                let rel = prefix.isEmpty ? entry.lastPathComponent : "\(prefix)/\(entry.lastPathComponent)"
                if !existingLocalPaths.contains(rel) {
                    existingLocalPaths.insert(rel)
                    discovered.append((entry, rel))
                }
            }
        }

        var added = 0
        if !discovered.isEmpty {
            isImporting = true
            defer { isImporting = false }

            for (url, rel) in discovered {
                // Re-check before appending to guarantee no duplicate paths
                if tracks.contains(where: { $0.source == .localFile && $0.location == rel }) {
                    continue
                }
                if let track = await buildTrack(from: url, relativePath: rel) {
                    tracks.append(track)
                    added += 1
                }
            }
        }

        // Also deduplicate any previously duplicated local tracks
        let deduped = deduplicateLocalTracks()

        // Prune local file tracks whose files were removed via Files app
        let validBefore = tracks.count
        tracks.removeAll { track in
            guard track.source == .localFile else { return false }
            let path = documentsURL.appendingPathComponent(track.location).path
            return !fileManager.fileExists(atPath: path)
        }
        let removed = validBefore - tracks.count

        if added > 0 || removed > 0 || deduped > 0 {
            let validIDs = Set(tracks.map(\.id))
            recentTrackIDs.removeAll { !validIDs.contains($0) }
            for i in playlists.indices {
                playlists[i].trackIDs.removeAll { !validIDs.contains($0) }
            }
            save()
            if added > 0 {
                statusMessage = "Added \(added) new song\(added == 1 ? "" : "s") from Files"
            } else if deduped > 0 {
                statusMessage = "Removed \(deduped) duplicate\(deduped == 1 ? "" : "s")"
            }
        }
    }

    private func buildTrack(from url: URL, relativePath: String) async -> Track? {
        let meta = await MetadataExtractor.extract(from: url)
        let id = UUID()
        var artworkKey: String?

        #if os(iOS)
        if let artworkData = meta.artworkData {
            artworkKey = id.uuidString
            ArtworkCache.shared.save(data: artworkData, forKey: id.uuidString)
        }
        #endif

        return Track(
            id: id,
            title: meta.title,
            artist: meta.artist,
            album: meta.album,
            duration: meta.duration,
            source: .localFile,
            location: relativePath,
            artworkCacheKey: artworkKey
        )
    }

    private func uniqueDestinationURL(for fileName: String) -> URL {
        let cleanName = fileName.isEmpty ? "track.mp3" : fileName
        let candidate = musicDirectoryURL.appendingPathComponent(cleanName)
        if !fileManager.fileExists(atPath: candidate.path) {
            return candidate
        }
        let base = candidate.deletingPathExtension().lastPathComponent
        let ext = candidate.pathExtension
        var index = 1
        while true {
            let nextName = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
            let nextURL = musicDirectoryURL.appendingPathComponent(nextName)
            if !fileManager.fileExists(atPath: nextURL.path) {
                return nextURL
            }
            index += 1
        }
    }

    // MARK: - Device Music Library (MPMediaLibrary)

    func syncDeviceMediaLibrary() async {
        #if os(iOS)
        let status = await MPMediaLibrary.requestAuthorization()
        guard status == .authorized else {
            statusMessage = "Allow Media Library access in Settings to import downloaded Apple Music songs."
            return
        }

        isAppleMusicDisconnected = false
        UserDefaults.standard.set(false, forKey: appleMusicDisconnectedKey)

        isImporting = true
        defer { isImporting = false }

        let existingIDs = Set(tracks.filter { $0.source == .mediaLibrary }.map(\.location))
        let query = MPMediaQuery.songs()
        let items = query.items ?? []
        var added = 0

        for item in items {
            // Skip DRM-protected or cloud-only items that have no playable local assetURL
            guard !item.isCloudItem, item.assetURL != nil else { continue }
            let pidString = String(item.persistentID)
            guard !existingIDs.contains(pidString) else { continue }

            let id = UUID()
            var artworkKey: String?
            if let artImage = item.artwork?.image(at: CGSize(width: 512, height: 512)),
               let jpeg = artImage.jpegData(compressionQuality: 0.8) {
                artworkKey = id.uuidString
                ArtworkCache.shared.save(data: jpeg, forKey: id.uuidString)
            }

            let track = Track(
                id: id,
                title: item.title ?? "Untitled Track",
                artist: item.artist ?? "Unknown Artist",
                album: item.albumTitle ?? "Unknown Album",
                duration: item.playbackDuration,
                source: .mediaLibrary,
                location: pidString,
                artworkCacheKey: artworkKey
            )
            tracks.append(track)
            added += 1
        }

        if added > 0 {
            save()
            statusMessage = "Synced \(added) song\(added == 1 ? "" : "s") from iPhone Library"
        } else {
            statusMessage = "No new local songs found in iPhone Library"
        }
        #else
        statusMessage = "Device Music Library sync is available on iPhone."
        #endif
    }

    func disconnectAppleMusic() -> Int {
        let removedTracks = tracks.filter { $0.source == .mediaLibrary }
        #if os(iOS)
        for track in removedTracks {
            ArtworkCache.shared.remove(forKey: track.artworkCacheKey)
        }
        #endif
        tracks.removeAll { $0.source == .mediaLibrary }
        isAppleMusicDisconnected = true
        UserDefaults.standard.set(true, forKey: appleMusicDisconnectedKey)

        let validIDs = Set(tracks.map(\.id))
        recentTrackIDs.removeAll { !validIDs.contains($0) }
        for i in playlists.indices {
            playlists[i].trackIDs.removeAll { !validIDs.contains($0) }
        }

        save()
        if removedTracks.isEmpty {
            statusMessage = "Removed Apple Music connection in app"
        } else {
            statusMessage = "Removed \(removedTracks.count) Apple Music song\(removedTracks.count == 1 ? "" : "s")"
        }
        return removedTracks.count
    }

    func musicFolderFileCount() -> Int {
        guard let entries = try? fileManager.contentsOfDirectory(
            at: musicDirectoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        return entries.count
    }

    func clearMusicFolder() -> Int {
        var deletedFiles = 0
        if let entries = try? fileManager.contentsOfDirectory(
            at: musicDirectoryURL,
            includingPropertiesForKeys: nil,
            options: []
        ) {
            for entry in entries {
                if (try? fileManager.removeItem(at: entry)) != nil {
                    deletedFiles += 1
                }
            }
        }
        try? fileManager.createDirectory(at: musicDirectoryURL, withIntermediateDirectories: true)

        let removedTracks = tracks.filter { $0.source == .localFile && $0.location.hasPrefix("Music/") }
        #if os(iOS)
        for track in removedTracks {
            ArtworkCache.shared.remove(forKey: track.artworkCacheKey)
        }
        #endif
        tracks.removeAll { $0.source == .localFile && $0.location.hasPrefix("Music/") }

        let validIDs = Set(tracks.map(\.id))
        recentTrackIDs.removeAll { !validIDs.contains($0) }
        for i in playlists.indices {
            playlists[i].trackIDs.removeAll { !validIDs.contains($0) }
        }

        save()
        let count = max(deletedFiles, removedTracks.count)
        if count > 0 {
            statusMessage = "Cleared \(count) item\(count == 1 ? "" : "s") from Musializer/Music"
        } else {
            statusMessage = "Musializer/Music folder is already empty"
        }
        return count
    }

    // MARK: - Track Mutations

    func toggleFavorite(_ trackID: UUID) {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[index].isFavorite.toggle()
        save()
    }

    func updateLyrics(for trackID: UUID, lyrics: String?) {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        let trimmed = lyrics?.trimmingCharacters(in: .whitespacesAndNewlines)
        tracks[index].lyrics = (trimmed?.isEmpty == false) ? trimmed : nil
        save()
    }

    func loadLyrics(for track: Track, forceOnlineRefresh: Bool = false, allowOnlineFetch: Bool = true) async -> LyricsResult? {
        if !forceOnlineRefresh {
            // 1. Always prefer local embedded lyrics inside the MP3 / M4A file
            if let assetURL = url(for: track) {
                if let embedded = await extractEmbeddedLyrics(from: assetURL) {
                    return LyricsResult(text: embedded, source: .embedded)
                }

                // 2. Check sidecar .lrc or .txt file next to local audio file
                if track.source == .localFile {
                    let baseURL = assetURL.deletingPathExtension()
                    for ext in ["lrc", "txt"] {
                        let candidate = baseURL.appendingPathExtension(ext)
                        if let content = try? String(contentsOf: candidate, encoding: .utf8) {
                            let cleaned = content.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !cleaned.isEmpty {
                                return LyricsResult(text: cleaned, source: .sidecar)
                            }
                        }
                    }
                }
            }

            // 3. Use cached / manually saved lyrics
            if let saved = self.track(for: track.id)?.lyrics,
               !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return LyricsResult(text: saved, source: .cached)
            }
        }

        guard allowOnlineFetch || forceOnlineRefresh else {
            return nil
        }

        // 4. Fetch online from LRCLIB and cache locally in library.json
        if let online = await OnlineLyricsService.fetch(
            title: track.title,
            artist: track.artist,
            album: track.album,
            duration: track.duration
        ) {
            updateLyrics(for: track.id, lyrics: online)
            return LyricsResult(text: online, source: .online)
        }

        // If force refresh failed, fall back to any previously cached lyrics
        if forceOnlineRefresh,
           let saved = self.track(for: track.id)?.lyrics,
           !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return LyricsResult(text: saved, source: .cached)
        }

        return nil
    }

    private func extractEmbeddedLyrics(from assetURL: URL) async -> String? {
        let asset = AVURLAsset(url: assetURL)

        if let embedded = try? await asset.load(.lyrics) {
            let cleaned = embedded.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                return cleaned
            }
        }

        // Fallback: explicitly inspect ID3 (USLT) / iTunes (©lyr) metadata items
        if let items = try? await asset.load(.metadata) {
            for item in items {
                let idString = item.identifier?.rawValue.lowercased() ?? ""
                if idString.contains("uslt") || idString.contains("lyr") || idString.contains("lyrics") {
                    if let value = try? await item.load(.stringValue) {
                        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty {
                            return cleaned
                        }
                    }
                }
            }
        }

        return nil
    }

    func addListenedTime(_ seconds: TimeInterval, for trackID: UUID) {
        guard seconds > 0, seconds.isFinite,
              let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[index].listenedSeconds = (tracks[index].listenedSeconds ?? 0) + seconds
        tracks[index].lastPlayed = Date()
        save()
    }

    func recordRecent(for trackID: UUID) {
        guard tracks.contains(where: { $0.id == trackID }) else { return }
        recentTrackIDs.removeAll { $0 == trackID }
        recentTrackIDs.insert(trackID, at: 0)
        if recentTrackIDs.count > 30 {
            recentTrackIDs = Array(recentTrackIDs.prefix(30))
        }
        save()
    }

    func recordPlay(for trackID: UUID) {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[index].playCount += 1
        tracks[index].lastPlayed = Date()

        recentTrackIDs.removeAll { $0 == trackID }
        recentTrackIDs.insert(trackID, at: 0)
        if recentTrackIDs.count > 30 {
            recentTrackIDs = Array(recentTrackIDs.prefix(30))
        }
        save()
    }

    func deleteTrack(_ track: Track) {
        if track.source == .localFile {
            let fileURL = documentsURL.appendingPathComponent(track.location)
            try? fileManager.removeItem(at: fileURL)
        }
        #if os(iOS)
        ArtworkCache.shared.remove(forKey: track.artworkCacheKey)
        #endif
        tracks.removeAll { $0.id == track.id }
        recentTrackIDs.removeAll { $0 == track.id }
        for i in playlists.indices {
            playlists[i].trackIDs.removeAll { $0 == track.id }
        }
        save()
    }

    // MARK: - Playlists

    func createPlaylist(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        playlists.append(Playlist(name: trimmed))
        save()
    }

    func renamePlaylist(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].name = trimmed
        save()
    }

    func deletePlaylist(id: UUID) {
        playlists.removeAll { $0.id == id }
        save()
    }

    func addTrack(_ trackID: UUID, to playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        if !playlists[index].trackIDs.contains(trackID) {
            playlists[index].trackIDs.append(trackID)
            save()
        }
    }

    func removeTrack(at offsets: IndexSet, from playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].trackIDs.remove(atOffsets: offsets)
        save()
    }

    func moveTrack(from source: IndexSet, to destination: Int, in playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].trackIDs.move(fromOffsets: source, toOffset: destination)
        save()
    }
}
