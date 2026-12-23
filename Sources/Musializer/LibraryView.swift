import SwiftUI

enum LibraryFilterTab: String, CaseIterable, Identifiable {
    case songs = "Songs"
    case albums = "Albums"
    case artists = "Artists"
    case favorites = "Favorites"

    var id: String { rawValue }
}

struct LibraryView: View {
    @Bindable var library: LibraryStore
    @Bindable var player: AudioPlayerService
    let onImportFiles: () -> Void
    let onSyncDeviceLibrary: () -> Void

    @State private var selectedFilter: LibraryFilterTab = .songs
    @State private var sortOption: SortOption = .title
    @State private var playlistTargetTrack: Track?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $selectedFilter) {
                    ForEach(LibraryFilterTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                switch selectedFilter {
                case .songs:
                    songsList(library.sortedTracks(sortOption))
                case .albums:
                    albumsGrid
                case .artists:
                    artistsList
                case .favorites:
                    songsList(library.favoriteTracks, emptyTitle: "No Favorites Yet", emptySubtitle: "Tap the heart on any song to save it here.")
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button(action: onImportFiles) {
                            Label("Import Audio Files", systemImage: "folder.badge.plus")
                        }
                        Button(action: onSyncDeviceLibrary) {
                            Label("Sync iPhone Music Library", systemImage: "music.note.house")
                        }
                        Divider()
                        Picker("Sort By", selection: $sortOption) {
                            ForEach(SortOption.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        Divider()
                        Button {
                            Task { await library.rescanLocalFolders() }
                        } label: {
                            Label("Rescan Musializer Folder", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                    }
                }
            }
            .sheet(item: $playlistTargetTrack) { track in
                AddToPlaylistSheet(library: library, track: track)
            }
        }
    }

    @ViewBuilder
    private func songsList(
        _ tracks: [Track],
        emptyTitle: String = "No Songs Yet",
        emptySubtitle: String = "Import audio files or sync your iPhone Music Library."
    ) -> some View {
        if tracks.isEmpty {
            ContentUnavailableView {
                Label(emptyTitle, systemImage: "music.note")
            } description: {
                Text(emptySubtitle)
            } actions: {
                Button("Import Audio Files", action: onImportFiles)
                    .buttonStyle(.borderedProminent)
                    .tint(Color.musicAccent)
            }
        } else {
            List {
                Section {
                    HStack(spacing: 12) {
                        Button {
                            if let first = tracks.first {
                                player.play(track: first, in: tracks)
                            }
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.musicAccent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.playShuffled(list: tracks)
                        } label: {
                            Label("Shuffle", systemImage: "shuffle")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                Section {
                    ForEach(tracks) { track in
                        TrackRowView(
                            track: track,
                            isCurrent: player.currentTrack?.id == track.id,
                            isPlaying: player.isPlaying,
                            onTap: { player.play(track: track, in: tracks) },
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
                } footer: {
                    Text("\(tracks.count) song\(tracks.count == 1 ? "" : "s")")
                        .padding(.bottom, player.currentTrack != nil ? 80 : 12)
                }
            }
            .listStyle(.plain)
        }
    }

    @ViewBuilder
    private var albumsGrid: some View {
        if library.albums.isEmpty {
            ContentUnavailableView("No Albums Yet", systemImage: "square.stack")
        } else {
            let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]
            ScrollView {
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
    }

    @ViewBuilder
    private var artistsList: some View {
        if library.artists.isEmpty {
            ContentUnavailableView("No Artists Yet", systemImage: "person.2")
        } else {
            List(library.artists) { artist in
                NavigationLink {
                    TrackCollectionDetailView(
                        title: artist.name,
                        subtitle: "\(artist.tracks.count) song\(artist.tracks.count == 1 ? "" : "s")",
                        artworkKey: artist.artworkCacheKey,
                        tracks: artist.tracks,
                        library: library,
                        player: player
                    )
                } label: {
                    HStack(spacing: 12) {
                        ArtworkView(
                            cacheKey: artist.artworkCacheKey,
                            title: artist.name,
                            size: 46,
                            cornerRadius: 23
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(artist.name)
                                .font(.body.weight(.medium))
                            Text("\(artist.tracks.count) song\(artist.tracks.count == 1 ? "" : "s")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .safeAreaInset(edge: .bottom) {
                if player.currentTrack != nil {
                    Color.clear.frame(height: 80)
                }
            }
        }
    }
}

struct TrackCollectionDetailView: View {
    let title: String
    let subtitle: String
    let artworkKey: String?
    let tracks: [Track]
    @Bindable var library: LibraryStore
    @Bindable var player: AudioPlayerService

    @State private var playlistTargetTrack: Track?

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    ArtworkView(cacheKey: artworkKey, title: title, size: 190, cornerRadius: 16)
                        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                    Text(title)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 12) {
                        Button {
                            if let first = tracks.first {
                                player.play(track: first, in: tracks)
                            }
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.musicAccent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.playShuffled(list: tracks)
                        } label: {
                            Label("Shuffle", systemImage: "shuffle")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            Section {
                ForEach(tracks) { track in
                    TrackRowView(
                        track: track,
                        isCurrent: player.currentTrack?.id == track.id,
                        isPlaying: player.isPlaying,
                        onTap: { player.play(track: track, in: tracks) },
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
        }
        .listStyle(.plain)
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .safeAreaInset(edge: .bottom) {
            if player.currentTrack != nil {
                Color.clear.frame(height: 80)
            }
        }
        .sheet(item: $playlistTargetTrack) { track in
            AddToPlaylistSheet(library: library, track: track)
        }
    }
}
