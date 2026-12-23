import SwiftUI

struct HomeView: View {
    @Bindable var library: LibraryStore
    @Bindable var player: AudioPlayerService
    let onImportFiles: () -> Void
    let onSyncDeviceLibrary: () -> Void
    var onOpenSettings: () -> Void = {}

    @State private var playlistTargetTrack: Track?

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good Morning"
        case 12..<17: return "Good Afternoon"
        case 17..<22: return "Good Evening"
        default: return "Late Night Vibes"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Quick stats header (interactive pills)
                    if !library.tracks.isEmpty {
                        HStack(spacing: 12) {
                            NavigationLink {
                                TrackCollectionDetailView(
                                    title: "All Songs",
                                    subtitle: "\(library.tracks.count) song\(library.tracks.count == 1 ? "" : "s")",
                                    artworkKey: library.tracks.first(where: { $0.artworkCacheKey != nil })?.artworkCacheKey,
                                    tracks: library.sortedTracks(.title),
                                    library: library,
                                    player: player
                                )
                            } label: {
                                statCard(title: "Songs", value: "\(library.tracks.count)", icon: "music.note")
                            }
                            .buttonStyle(.plain)

                            NavigationLink {
                                HomeAlbumsBrowserView(library: library, player: player)
                            } label: {
                                statCard(title: "Albums", value: "\(library.albums.count)", icon: "square.stack")
                            }
                            .buttonStyle(.plain)

                            NavigationLink {
                                let favs = library.favoriteTracks
                                TrackCollectionDetailView(
                                    title: "Favorites",
                                    subtitle: "\(favs.count) favorite song\(favs.count == 1 ? "" : "s")",
                                    artworkKey: favs.first(where: { $0.artworkCacheKey != nil })?.artworkCacheKey,
                                    tracks: favs,
                                    library: library,
                                    player: player
                                )
                            } label: {
                                statCard(title: "Favorites", value: "\(library.favoriteTracks.count)", icon: "heart.fill")
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal)
                    }

                    // Empty State / Import Guide
                    if library.tracks.isEmpty {
                        emptyLibraryCard
                            .padding(.horizontal)
                    } else {
                        // Quick Actions
                        HStack(spacing: 12) {
                            Button {
                                player.playShuffled(list: library.tracks)
                            } label: {
                                Label("Shuffle All", systemImage: "shuffle")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color.musicAccent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)

                            Button {
                                onImportFiles()
                            } label: {
                                Label("Add Music", systemImage: "plus")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal)

                        // Recently Played Carousel
                        if !library.recentTracks.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Recently Played")
                                    .font(.title3.bold())
                                    .padding(.horizontal)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 14) {
                                        ForEach(library.recentTracks.prefix(12)) { track in
                                            Button {
                                                player.play(track: track, in: library.recentTracks)
                                            } label: {
                                                VStack(alignment: .leading, spacing: 6) {
                                                    ArtworkView(
                                                        cacheKey: track.artworkCacheKey,
                                                        title: track.title,
                                                        size: 136,
                                                        cornerRadius: 14
                                                    )
                                                    Text(track.title)
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(1)
                                                    Text(track.artist)
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                }
                                                .frame(width: 136)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }

                        // Favorites Strip
                        if !library.favoriteTracks.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("Favorites")
                                        .font(.title3.bold())
                                    Spacer()
                                    Button("Play All") {
                                        if let first = library.favoriteTracks.first {
                                            player.play(track: first, in: library.favoriteTracks)
                                        }
                                    }
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Color.musicAccent)
                                }
                                .padding(.horizontal)

                                VStack(spacing: 10) {
                                    ForEach(library.favoriteTracks.prefix(5)) { track in
                                        TrackRowView(
                                            track: track,
                                            isCurrent: player.currentTrack?.id == track.id,
                                            isPlaying: player.isPlaying,
                                            onTap: { player.play(track: track, in: library.favoriteTracks) },
                                            onFavorite: {
                                                library.toggleFavorite(track.id)
                                                player.syncTrackMetadata(from: library)
                                            },
                                            onPlayNext: { player.playNext(track) },
                                            onAddToQueue: { player.addToQueue(track) },
                                            onAddToPlaylist: { playlistTargetTrack = track },
                                            onDelete: {
                                                library.deleteTrack(track)
                                                player.pruneDeletedTracks(using: library)
                                            }
                                        )
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }

                        // Most Played
                        if !library.mostPlayedTracks.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Most Played")
                                    .font(.title3.bold())
                                    .padding(.horizontal)

                                VStack(spacing: 10) {
                                    ForEach(library.mostPlayedTracks.prefix(5)) { track in
                                        TrackRowView(
                                            track: track,
                                            isCurrent: player.currentTrack?.id == track.id,
                                            isPlaying: player.isPlaying,
                                            onTap: { player.play(track: track, in: library.mostPlayedTracks) },
                                            onFavorite: {
                                                library.toggleFavorite(track.id)
                                                player.syncTrackMetadata(from: library)
                                            },
                                            onPlayNext: { player.playNext(track) },
                                            onAddToQueue: { player.addToQueue(track) },
                                            onAddToPlaylist: { playlistTargetTrack = track },
                                            onDelete: {
                                                library.deleteTrack(track)
                                                player.pruneDeletedTracks(using: library)
                                            }
                                        )
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, player.currentTrack != nil ? 90 : 24)
            }
            .navigationTitle(greeting)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onOpenSettings) {
                        Image(systemName: "gearshape")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Settings")
                }

                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button(action: onImportFiles) {
                            Label("Import Audio Files", systemImage: "folder.badge.plus")
                        }
                        Button(action: onSyncDeviceLibrary) {
                            Label("Sync iPhone Music Library", systemImage: "music.note.house")
                        }
                        Button {
                            Task { await library.rescanLocalFolders() }
                        } label: {
                            Label("Rescan Musializer Folder", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(.title3)
                    }
                }
            }
            .sheet(item: $playlistTargetTrack) { track in
                AddToPlaylistSheet(library: library, track: track)
            }
        }
    }

    private func statCard(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundStyle(Color.musicAccent)
            Text(value)
                .font(.title2.bold().monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var emptyLibraryCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(Color.musicAccent)

            Text("Welcome to Musializer")
                .font(.title2.bold())

            Text("Add MP3, M4A, WAV, FLAC, or AIFF files from your iPhone, or sync downloaded songs from your Apple Music library.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                Button(action: onImportFiles) {
                    Label("Import Audio Files", systemImage: "folder.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.musicAccent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                }

                Button(action: onSyncDeviceLibrary) {
                    Label("Sync iPhone Music Library", systemImage: "music.note.house")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.primary)
                }
            }
            .buttonStyle(.plain)

            Text("Tip: You can also drop songs directly into\nFiles → On My iPhone → Musializer → Music")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 4)
        }
        .padding(24)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct HomeAlbumsBrowserView: View {
    @Bindable var library: LibraryStore
    @Bindable var player: AudioPlayerService

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]

    var body: some View {
        ScrollView {
            if library.albums.isEmpty {
                ContentUnavailableView("No Albums Yet", systemImage: "square.stack")
                    .padding(.top, 60)
            } else {
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(library.albums) { album in
                        NavigationLink {
                            TrackCollectionDetailView(
                                title: album.name,
                                subtitle: album.artist,
                                artworkKey: album.artworkCacheKey,
                                tracks: album.tracks,
                                library: library,
                                player: player
                            )
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ArtworkView(
                                    cacheKey: album.artworkCacheKey,
                                    title: album.name,
                                    size: 160,
                                    cornerRadius: 12
                                )
                                Text(album.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("\(album.artist) • \(album.tracks.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
                .padding(.bottom, player.currentTrack != nil ? 85 : 16)
            }
        }
        .navigationTitle("Albums")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
