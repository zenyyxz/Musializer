import Foundation
import SwiftUI

/// Inline Song Card rendered inside the full-screen Now Playing UI.
struct InlineSongCardView: View {
    @Bindable var player: AudioPlayerService
    @Bindable var library: LibraryStore
    let track: Track
    let accentColor: Color
    var onOpenArtist: (String) -> Void
    var onAddToPlaylist: () -> Void
    var onOpenLyrics: () -> Void
    var onDeleted: () -> Void = {}

    @State private var showDeleteConfirm = false

    private var fileFormatText: String {
        switch track.source {
        case .mediaLibrary:
            return "Apple Music Library"
        case .localFile:
            let ext = URL(fileURLWithPath: track.location).pathExtension.uppercased()
            return ext.isEmpty ? "Local Audio" : ext
        }
    }

    private var fileSizeText: String? {
        guard track.source == .localFile,
              let url = library.url(for: track),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let bytes = attrs[.size] as? Int64 else {
            return nil
        }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private var formattedDateAdded: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: track.dateAdded)
    }

    private var formattedLastPlayed: String {
        guard let last = track.lastPlayed else { return "Never" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: last, relativeTo: Date())
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                // Hero mini artwork & title
                VStack(spacing: 12) {
                    ArtworkView(
                        cacheKey: track.artworkCacheKey,
                        title: track.title,
                        size: 132,
                        cornerRadius: 20
                    )
                    .shadow(color: .black.opacity(0.4), radius: 18, y: 10)

                    Text(track.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)

                    Button {
                        onOpenArtist(track.artist)
                    } label: {
                        HStack(spacing: 5) {
                            Text(track.artist)
                                .font(.subheadline.weight(.semibold))
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)

                // Quick actions grid
                HStack(spacing: 10) {
                    quickActionButton(
                        title: track.isFavorite ? "Favorited" : "Favorite",
                        icon: track.isFavorite ? "heart.fill" : "heart",
                        tint: track.isFavorite ? accentColor : .white
                    ) {
                        library.toggleFavorite(track.id)
                        player.syncTrackMetadata(from: library)
                    }

                    quickActionButton(
                        title: "Playlist",
                        icon: "text.badge.plus",
                        tint: .white
                    ) {
                        onAddToPlaylist()
                    }

                    quickActionButton(
                        title: "Lyrics",
                        icon: "quote.bubble",
                        tint: .white
                    ) {
                        onOpenLyrics()
                    }
                }
                .padding(.horizontal, 26)

                // Track Details Card
                VStack(spacing: 0) {
                    infoRow(label: "Album", value: track.album)
                    divider
                    infoRow(label: "Duration", value: track.formattedDuration)
                    divider
                    infoRow(label: "Format", value: fileFormatText)
                    if let fileSizeText {
                        divider
                        infoRow(label: "File Size", value: fileSizeText)
                    }
                    divider
                    infoRow(label: "Plays", value: "\(track.playCount)")
                    divider
                    infoRow(label: "Last Played", value: formattedLastPlayed)
                    divider
                    infoRow(label: "Added", value: formattedDateAdded)
                    divider
                    infoRow(
                        label: "Cached Lyrics",
                        value: (track.lyrics?.isEmpty == false) ? "Available Offline" : "None"
                    )
                }
                .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(.white.opacity(0.10), lineWidth: 0.6)
                )
                .padding(.horizontal, 26)

                // Delete Song Button
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("Delete Song", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.red.opacity(0.95))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.red.opacity(0.24), lineWidth: 0.6)
                        )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 26)
                .padding(.bottom, 16)
            }
        }
        .alert("Delete \"\(track.title)\"?", isPresented: $showDeleteConfirm) {
            Button("Delete Song", role: .destructive) {
                library.deleteTrack(track)
                player.pruneDeletedTracks(using: library)
                onDeleted()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(track.source == .localFile
                 ? "This permanently deletes the audio file from your iPhone and removes it from your library and playlists."
                 : "This removes the song from Musializer and your playlists. It will stay in your Apple Music app.")
        }
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.03),
                    .init(color: .black, location: 0.94),
                    .init(color: .clear, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func quickActionButton(title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.60))
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private var divider: some View {
        Rectangle()
            .fill(.white.opacity(0.08))
            .frame(height: 0.5)
            .padding(.leading, 16)
    }
}

/// Inline Artist Profile rendered inside the full-screen Now Playing UI.
struct InlineArtistProfileView: View {
    let artistName: String
    @Bindable var player: AudioPlayerService
    @Bindable var library: LibraryStore
    let accentColor: Color
    var onSelectSong: () -> Void = {}

    private var artistTracks: [Track] {
        library.tracks
            .filter { $0.artist.caseInsensitiveCompare(artistName) == .orderedSame }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private var albumCount: Int {
        Set(artistTracks.map { $0.album.lowercased() }).count
    }

    private var totalMinutes: Int {
        Int((artistTracks.reduce(0) { $0 + $1.duration } / 60.0).rounded())
    }

    private var heroArtworkKey: String? {
        artistTracks.first(where: { $0.artworkCacheKey != nil })?.artworkCacheKey
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                // Artist Hero Header
                VStack(spacing: 10) {
                    ArtworkView(
                        cacheKey: heroArtworkKey,
                        title: artistName,
                        size: 118,
                        cornerRadius: 59
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(.white.opacity(0.22), lineWidth: 1.5)
                    )
                    .shadow(color: .black.opacity(0.4), radius: 18, y: 8)

                    Text(artistName)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)

                    Text("\(artistTracks.count) song\(artistTracks.count == 1 ? "" : "s") • \(albumCount) album\(albumCount == 1 ? "" : "s") • \(totalMinutes) min")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.65))
                }
                .padding(.top, 4)

                // Play & Shuffle buttons
                if !artistTracks.isEmpty {
                    HStack(spacing: 12) {
                        Button {
                            if let first = artistTracks.first {
                                player.play(track: first, in: artistTracks)
                                onSelectSong()
                            }
                        } label: {
                            Label("Play All", systemImage: "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(accentColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.playShuffled(list: artistTracks)
                            onSelectSong()
                        } label: {
                            Label("Shuffle", systemImage: "shuffle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 26)
                }

                // All Songs List
                VStack(alignment: .leading, spacing: 8) {
                    Text("ALL SONGS")
                        .font(.caption.weight(.bold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 26)

                    if artistTracks.isEmpty {
                        Text("No songs found for this artist.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.55))
                            .padding(.horizontal, 26)
                            .padding(.vertical, 20)
                    } else {
                        VStack(spacing: 4) {
                            ForEach(artistTracks) { song in
                                let isCurrent = player.currentTrack?.id == song.id
                                Button {
                                    player.play(track: song, in: artistTracks)
                                    onSelectSong()
                                } label: {
                                    HStack(spacing: 12) {
                                        ZStack {
                                            ArtworkView(
                                                cacheKey: song.artworkCacheKey,
                                                title: song.title,
                                                size: 46,
                                                cornerRadius: 8
                                            )
                                            if isCurrent {
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(.black.opacity(0.45))
                                                    .frame(width: 46, height: 46)
                                                Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                                                    .font(.caption.bold())
                                                    .foregroundStyle(.white)
                                            }
                                        }

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(song.title)
                                                .font(.body.weight(isCurrent ? .semibold : .regular))
                                                .foregroundStyle(isCurrent ? accentColor : .white)
                                                .lineLimit(1)
                                            Text(song.album)
                                                .font(.caption)
                                                .foregroundStyle(.white.opacity(0.6))
                                                .lineLimit(1)
                                        }

                                        Spacer()

                                        if song.isFavorite {
                                            Image(systemName: "heart.fill")
                                                .font(.caption2)
                                                .foregroundStyle(accentColor)
                                        }

                                        Text(song.formattedDuration)
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.55))
                                    }
                                    .padding(.horizontal, 26)
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.bottom, 16)
            }
        }
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.03),
                    .init(color: .black, location: 0.94),
                    .init(color: .clear, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}
