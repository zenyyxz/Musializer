import SwiftUI

struct ListeningStatsView: View {
    @Bindable var library: LibraryStore
    @Bindable var player: AudioPlayerService
    let accentColor: Color

    private var totalPlays: Int {
        library.tracks.reduce(0) { $0 + $1.playCount }
    }

    private var totalListeningMinutes: Int {
        let seconds = library.tracks.reduce(0.0) { $0 + ($1.listenedSeconds ?? 0) }
        return Int((seconds / 60.0).rounded())
    }

    private var totalListeningSeconds: TimeInterval {
        library.tracks.reduce(0.0) { $0 + ($1.listenedSeconds ?? 0) }
    }

    private var formattedTotalListening: String {
        if totalListeningSeconds < 60 {
            return "\(Int(totalListeningSeconds.rounded())) sec"
        }
        if totalListeningMinutes >= 60 {
            return String(format: "%.1f hr", Double(totalListeningMinutes) / 60.0)
        }
        return "\(totalListeningMinutes) min"
    }

    private var topArtist: (name: String, plays: Int)? {
        var counts: [String: Int] = [:]
        for track in library.tracks where track.playCount > 0 {
            counts[track.artist, default: 0] += track.playCount
        }
        return counts.max(by: { $0.value < $1.value }).map { ($0.key, $0.value) }
    }

    private var topTracks: [Track] {
        library.tracks
            .filter { $0.playCount > 0 }
            .sorted { $0.playCount > $1.playCount }
            .prefix(5)
            .map { $0 }
    }

    private var formatBreakdown: [(format: String, count: Int)] {
        var counts: [String: Int] = [:]
        for track in library.tracks {
            let fmt: String
            switch track.source {
            case .mediaLibrary:
                fmt = "Apple Music"
            case .localFile:
                let ext = URL(fileURLWithPath: track.location).pathExtension.uppercased()
                fmt = ext.isEmpty ? "Other" : ext
            }
            counts[fmt, default: 0] += 1
        }
        return counts
            .map { ($0.key, $0.value) }
            .sorted { $0.count > $1.count }
    }

    var body: some View {
        List {
            // Hero summary cards
            Section {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    replayCard(
                        title: "Time Listened",
                        value: formattedTotalListening,
                        icon: "clock.fill"
                    )
                    replayCard(title: "Total Plays", value: "\(totalPlays)", icon: "play.circle.fill")
                    replayCard(title: "Songs", value: "\(library.tracks.count)", icon: "music.note")
                    replayCard(title: "Favorites", value: "\(library.favoriteTracks.count)", icon: "heart.fill")
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                .listRowBackground(Color.clear)
            }

            if let topArtist {
                Section("Top Artist") {
                    HStack(spacing: 12) {
                        let artKey = library.tracks.first(where: { $0.artist == topArtist.name && $0.artworkCacheKey != nil })?.artworkCacheKey
                        ArtworkView(cacheKey: artKey, title: topArtist.name, size: 54, cornerRadius: 27)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(topArtist.name)
                                .font(.headline.weight(.bold))
                            Text("\(topArtist.plays) play\(topArtist.plays == 1 ? "" : "s")")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "crown.fill")
                            .foregroundStyle(accentColor)
                    }
                    .padding(.vertical, 4)
                }
            }

            if !topTracks.isEmpty {
                Section("Most Played Songs") {
                    ForEach(Array(topTracks.enumerated()), id: \.element.id) { index, track in
                        Button {
                            player.play(track: track, in: topTracks)
                        } label: {
                            HStack(spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(index == 0 ? accentColor : .secondary)
                                    .frame(width: 22)

                                ArtworkView(cacheKey: track.artworkCacheKey, title: track.title, size: 42, cornerRadius: 8)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(track.artist)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Text("\(track.playCount)×")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(accentColor)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Section("Most Played Songs") {
                    Text("Play some music to build your Replay stats.")
                        .foregroundStyle(.secondary)
                }
            }

            if !formatBreakdown.isEmpty {
                Section("Audio Formats") {
                    ForEach(formatBreakdown, id: \.format) { item in
                        HStack {
                            Text(item.format)
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(item.count) song\(item.count == 1 ? "" : "s")")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Your Replay")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func replayCard(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundStyle(accentColor)
            Text(value)
                .font(.title2.bold().monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.secondary.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
