import SwiftUI

struct PlaylistsView: View {
    @Bindable var library: LibraryStore
    @Bindable var player: AudioPlayerService

    @State private var showCreateAlert = false
    @State private var newPlaylistName = ""
    @State private var renameTarget: Playlist?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            List {
                // Automatic Favorites Smart Playlist
                Section {
                    let favs = library.favoriteTracks
                    NavigationLink {
                        TrackCollectionDetailView(
                            title: "Favorites",
                            subtitle: "\(favs.count) favorite song\(favs.count == 1 ? "" : "s")",
                            artworkKey: favs.first(where: { $0.artworkCacheKey != nil })?.artworkCacheKey,
                            tracks: favs,
                            library: library,
                            player: player
                        )
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(red: 0.99, green: 0.25, blue: 0.42), Color(red: 0.72, green: 0.14, blue: 0.44)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 54, height: 54)
                                Image(systemName: "heart.fill")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Favorites")
                                    .font(.body.weight(.semibold))
                                Text("\(favs.count) song\(favs.count == 1 ? "" : "s") • Automatic")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Custom Playlists
                Section("My Playlists") {
                    if library.playlists.isEmpty {
                        Button {
                            newPlaylistName = ""
                            showCreateAlert = true
                        } label: {
                            Label("Create Your First Playlist", systemImage: "plus.circle.fill")
                                .foregroundStyle(Color.musicAccent)
                        }
                    } else {
                        ForEach(library.playlists) { playlist in
                            let playlistTracks = library.tracks(in: playlist)
                            NavigationLink {
                                PlaylistDetailView(
                                    playlistID: playlist.id,
                                    library: library,
                                    player: player
                                )
                            } label: {
                                HStack(spacing: 12) {
                                    ArtworkView(
                                        cacheKey: playlistTracks.first(where: { $0.artworkCacheKey != nil })?.artworkCacheKey,
                                        title: playlist.name,
                                        size: 54,
                                        cornerRadius: 10
                                    )
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(playlist.name)
                                            .font(.body.weight(.semibold))
                                        Text("\(playlistTracks.count) song\(playlistTracks.count == 1 ? "" : "s")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .contextMenu {
                                Button {
                                    renameTarget = playlist
                                    renameText = playlist.name
                                } label: {
                                    Label("Rename", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    library.deletePlaylist(id: playlist.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                library.deletePlaylist(id: library.playlists[index].id)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .bottom) {
                if player.currentTrack != nil {
                    Color.clear.frame(height: 80)
                }
            }
            .navigationTitle("Playlists")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        newPlaylistName = ""
                        showCreateAlert = true
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(.title3)
                    }
                }
            }
            .alert("New Playlist", isPresented: $showCreateAlert) {
                TextField("Playlist name", text: $newPlaylistName)
                Button("Create") {
                    library.createPlaylist(name: newPlaylistName)
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert(
                "Rename Playlist",
                isPresented: Binding(
                    get: { renameTarget != nil },
                    set: { if !$0 { renameTarget = nil } }
                )
            ) {
                TextField("Playlist name", text: $renameText)
                Button("Save") {
                    if let target = renameTarget {
                        library.renamePlaylist(id: target.id, to: renameText)
                    }
                    renameTarget = nil
                }
                Button("Cancel", role: .cancel) { renameTarget = nil }
            }
        }
    }
}

struct PlaylistDetailView: View {
    let playlistID: UUID
    @Bindable var library: LibraryStore
    @Bindable var player: AudioPlayerService

    @State private var showAddSongs = false

    private var playlist: Playlist? {
        library.playlists.first { $0.id == playlistID }
    }

    var body: some View {
        if let playlist {
            let playlistTracks = library.tracks(in: playlist)
            List {
                Section {
                    VStack(spacing: 12) {
                        ArtworkView(
                            cacheKey: playlistTracks.first(where: { $0.artworkCacheKey != nil })?.artworkCacheKey,
                            title: playlist.name,
                            size: 170,
                            cornerRadius: 16
                        )
                        Text(playlist.name)
                            .font(.title2.bold())
                        Text("\(playlistTracks.count) song\(playlistTracks.count == 1 ? "" : "s")")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 12) {
                            Button {
                                if let first = playlistTracks.first {
                                    player.play(track: first, in: playlistTracks)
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
                            .disabled(playlistTracks.isEmpty)

                            Button {
                                player.playShuffled(list: playlistTracks)
                            } label: {
                                Label("Shuffle", systemImage: "shuffle")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)
                            .disabled(playlistTracks.isEmpty)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                if playlistTracks.isEmpty {
                    Section {
                        Button {
                            showAddSongs = true
                        } label: {
                            Label("Add Songs to Playlist", systemImage: "plus.circle.fill")
                                .foregroundStyle(Color.musicAccent)
                        }
                    }
                } else {
                    Section {
                        ForEach(playlistTracks) { track in
                            Button {
                                player.play(track: track, in: playlistTracks)
                            } label: {
                                HStack(spacing: 12) {
                                    ArtworkView(cacheKey: track.artworkCacheKey, title: track.title, size: 46, cornerRadius: 8)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.title)
                                            .font(.body.weight(player.currentTrack?.id == track.id ? .semibold : .regular))
                                            .foregroundStyle(player.currentTrack?.id == track.id ? Color.musicAccent : .primary)
                                            .lineLimit(1)
                                        Text(track.artist)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(track.formattedDuration)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        .onDelete { offsets in
                            library.removeTrack(at: offsets, from: playlistID)
                        }
                        .onMove { source, dest in
                            library.moveTrack(from: source, to: dest, in: playlistID)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle(playlist.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showAddSongs = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
                #if os(iOS)
                if !playlistTracks.isEmpty {
                    ToolbarItem(placement: .secondaryAction) {
                        EditButton()
                    }
                }
                #endif
            }
            .safeAreaInset(edge: .bottom) {
                if player.currentTrack != nil {
                    Color.clear.frame(height: 80)
                }
            }
            .sheet(isPresented: $showAddSongs) {
                AddSongsPickerSheet(playlistID: playlistID, library: library)
            }
        } else {
            ContentUnavailableView("Playlist Not Found", systemImage: "music.note.list")
        }
    }
}

struct AddSongsPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let playlistID: UUID
    @Bindable var library: LibraryStore
    @State private var query = ""

    private var playlistTrackIDs: Set<UUID> {
        Set(library.playlists.first { $0.id == playlistID }?.trackIDs ?? [])
    }

    var body: some View {
        NavigationStack {
            List(library.sortedTracks(.title, filter: query)) { track in
                let added = playlistTrackIDs.contains(track.id)
                Button {
                    if !added {
                        library.addTrack(track.id, to: playlistID)
                    }
                } label: {
                    HStack(spacing: 12) {
                        ArtworkView(cacheKey: track.artworkCacheKey, title: track.title, size: 42, cornerRadius: 7)
                        VStack(alignment: .leading) {
                            Text(track.title)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(track.artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                            .foregroundStyle(added ? Color.musicAccent : .secondary)
                    }
                }
            }
            .searchable(text: $query, prompt: "Filter songs")
            .navigationTitle("Add Songs")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
