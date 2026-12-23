import SwiftUI

struct SearchView: View {
    @Bindable var library: LibraryStore
    @Bindable var player: AudioPlayerService
    @State private var query = ""
    @State private var playlistTargetTrack: Track?

    private var trimmed: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchingTracks: [Track] {
        guard !trimmed.isEmpty else { return [] }
        return library.sortedTracks(.title, filter: trimmed)
    }

    private var matchingAlbums: [AlbumGroup] {
        guard !trimmed.isEmpty else { return [] }
        let q = trimmed.lowercased()
        return library.albums.filter {
            $0.name.lowercased().contains(q) || $0.artist.lowercased().contains(q)
        }
    }

    private var matchingPlaylists: [Playlist] {
        guard !trimmed.isEmpty else { return [] }
        let q = trimmed.lowercased()
        return library.playlists.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if trimmed.isEmpty {
                    Section("Browse Library") {
                        HStack {
                            Label("Total Songs", systemImage: "music.note")
                            Spacer()
                            Text("\(library.tracks.count)")
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Label("Albums", systemImage: "square.stack")
                            Spacer()
                            Text("\(library.albums.count)")
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Label("Artists", systemImage: "person.2")
                            Spacer()
                            Text("\(library.artists.count)")
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Label("Playlists", systemImage: "music.note.list")
                            Spacer()
                            Text("\(library.playlists.count)")
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if matchingTracks.isEmpty && matchingAlbums.isEmpty && matchingPlaylists.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    if !matchingTracks.isEmpty {
                        Section("Songs") {
                            ForEach(matchingTracks) { track in
                                TrackRowView(
                                    track: track,
                                    isCurrent: player.currentTrack?.id == track.id,
                                    isPlaying: player.isPlaying,
                                    onTap: { player.play(track: track, in: matchingTracks) },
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

                    if !matchingAlbums.isEmpty {
                        Section("Albums") {
                            ForEach(matchingAlbums) { album in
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
                                    HStack(spacing: 12) {
                                        ArtworkView(cacheKey: album.artworkCacheKey, title: album.name, size: 46, cornerRadius: 8)
                                        VStack(alignment: .leading) {
                                            Text(album.name).font(.body.weight(.medium))
                                            Text(album.artist).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !matchingPlaylists.isEmpty {
                        Section("Playlists") {
                            ForEach(matchingPlaylists) { playlist in
                                NavigationLink {
                                    PlaylistDetailView(
                                        playlistID: playlist.id,
                                        library: library,
                                        player: player
                                    )
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "music.note.list")
                                            .font(.title3)
                                            .foregroundStyle(Color.musicAccent)
                                            .frame(width: 46, height: 46)
                                            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                                        VStack(alignment: .leading) {
                                            Text(playlist.name).font(.body.weight(.medium))
                                            Text("\(playlist.trackIDs.count) songs").font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Songs, albums, artists, playlists")
            .navigationTitle("Search")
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
}
