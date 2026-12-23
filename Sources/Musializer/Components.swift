import SwiftUI
#if os(iOS)
import AVKit
import UIKit
#endif

extension Color {
    static let musicAccent = Color(red: 0.98, green: 0.24, blue: 0.36)
}

struct ArtworkView: View {
    let cacheKey: String?
    var title: String = ""
    var size: CGFloat = 48
    var cornerRadius: CGFloat = 10

    var body: some View {
        Group {
            #if os(iOS)
            if let image = ArtworkCache.shared.image(forKey: cacheKey) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder
            }
            #else
            placeholder
            #endif
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var placeholder: some View {
        let hash = abs(title.hashValue)
        let hue = Double(hash % 360) / 360.0
        let accentGlow = Color(hue: hue, saturation: 0.58, brightness: 0.45)

        return ZStack {
            LinearGradient(
                colors: [Color(red: 0.09, green: 0.08, blue: 0.14), Color(red: 0.04, green: 0.04, blue: 0.07)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [accentGlow.opacity(0.42), .clear],
                center: .center,
                startRadius: 0,
                endRadius: max(size * 0.65, 24)
            )
            ZStack {
                if size >= 64 {
                    Circle()
                        .fill(.white.opacity(0.08))
                        .frame(width: size * 0.44, height: size * 0.44)
                        .overlay(
                            Circle()
                                .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
                        )
                }
                Image(systemName: "music.note")
                    .font(.system(size: max(size * (size >= 64 ? 0.24 : 0.38), 14), weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
            }
        }
    }
}

struct VisualizerBarsView: View {
    let isPlaying: Bool
    var barCount: Int = 24
    var maxHeight: CGFloat = 34
    var color: Color = .musicAccent
    var liveBands: [Float]? = nil
    var style: VisualizerStyle = .mirror
    var sensitivity: Double = 1.0

    var body: some View {
        if style == .hidden {
            EmptyView()
        } else {
            let bands = liveBands ?? []
            HStack(alignment: style == .mirror ? .center : .bottom, spacing: 3) {
                ForEach(0..<barCount, id: \.self) { index in
                    let raw = (isPlaying && index < bands.count) ? Double(bands[index]) : 0
                    let shaped = min(max(raw * sensitivity, 0), 1)
                    let height = max(3, CGFloat(shaped) * maxHeight)
                    Capsule()
                        .fill(color.opacity(isPlaying ? (0.40 + 0.55 * shaped) : 0.22))
                        .frame(width: 3, height: height)
                        .animation(.linear(duration: 0.045), value: height)
                }
            }
            .frame(height: maxHeight, alignment: style == .mirror ? .center : .bottom)
        }
    }
}

#if os(iOS)
struct AirPlayButton: UIViewRepresentable {
    var tintColor: UIColor = .label

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.activeTintColor = UIColor(Color.musicAccent)
        picker.tintColor = tintColor
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tintColor
    }
}
#else
struct AirPlayButton: View {
    var body: some View {
        Image(systemName: "airplayaudio")
    }
}
#endif

struct TrackRowView: View {
    let track: Track
    let isCurrent: Bool
    let isPlaying: Bool
    var onTap: () -> Void
    var onFavorite: () -> Void
    var onPlayNext: () -> Void
    var onAddToQueue: () -> Void
    var onAddToPlaylist: () -> Void
    var onDelete: (() -> Void)? = nil

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                ZStack {
                    ArtworkView(cacheKey: track.artworkCacheKey, title: track.title, size: 50, cornerRadius: 8)
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.black.opacity(0.45))
                            .frame(width: 50, height: 50)
                        VisualizerBarsView(isPlaying: isPlaying, barCount: 4, maxHeight: 18, color: .white)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.body.weight(isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? Color.musicAccent : .primary)
                        .lineLimit(1)

                    HStack(spacing: 4) {
                        if track.isFavorite {
                            Image(systemName: "heart.fill")
                                .font(.caption2)
                                .foregroundStyle(Color.musicAccent)
                        }
                        Text("\(track.artist) • \(track.album)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Text(track.formattedDuration)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                Menu {
                    Button {
                        onFavorite()
                    } label: {
                        Label(
                            track.isFavorite ? "Unfavorite" : "Favorite",
                            systemImage: track.isFavorite ? "heart.slash" : "heart"
                        )
                    }

                    Button {
                        onPlayNext()
                    } label: {
                        Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                    }

                    Button {
                        onAddToQueue()
                    } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }

                    Button {
                        onAddToPlaylist()
                    } label: {
                        Label("Add to Playlist", systemImage: "plus.rectangle.on.folder")
                    }

                    if let onDelete {
                        Divider()
                        Button(role: .destructive) {
                            onDelete()
                        } label: {
                            Label("Delete Song", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 32)
                        .contentShape(Rectangle())
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                onPlayNext()
            } label: {
                Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            .tint(.indigo)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if let onDelete {
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            Button {
                onFavorite()
            } label: {
                Label(track.isFavorite ? "Unfavorite" : "Favorite", systemImage: track.isFavorite ? "heart.slash" : "heart")
            }
            .tint(Color.musicAccent)
        }
    }
}

struct AddToPlaylistSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var library: LibraryStore
    let track: Track
    @State private var newPlaylistName = ""
    @State private var showingNewField = false

    var body: some View {
        NavigationStack {
            List {
                if showingNewField {
                    Section("New Playlist") {
                        HStack {
                            TextField("Playlist name", text: $newPlaylistName)
                            Button("Create") {
                                let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                library.createPlaylist(name: name)
                                if let created = library.playlists.last {
                                    library.addTrack(track.id, to: created.id)
                                }
                                newPlaylistName = ""
                                showingNewField = false
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.musicAccent)
                        }
                    }
                } else {
                    Section {
                        Button {
                            showingNewField = true
                        } label: {
                            Label("New Playlist", systemImage: "plus.circle.fill")
                                .foregroundStyle(Color.musicAccent)
                        }
                    }
                }

                Section("Add \"\(track.title)\" to") {
                    if library.playlists.isEmpty {
                        Text("No playlists yet. Create one above.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(library.playlists) { playlist in
                            let alreadyAdded = playlist.trackIDs.contains(track.id)
                            Button {
                                library.addTrack(track.id, to: playlist.id)
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(playlist.name)
                                            .foregroundStyle(.primary)
                                        Text("\(playlist.trackIDs.count) song\(playlist.trackIDs.count == 1 ? "" : "s")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if alreadyAdded {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Color.musicAccent)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add to Playlist")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
