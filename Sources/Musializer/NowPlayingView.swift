import SwiftUI
#if os(iOS)
import AVFoundation
import MediaPlayer
import UIKit
#endif

enum NowPlayingMode: String, Sendable {
    case player
    case lyrics
    case queue
    case songCard
    case artist
}

struct MiniPlayerBar: View {
    @Bindable var player: AudioPlayerService
    var showProgress: Bool = true
    var accentColor: Color = .musicAccent
    let onOpen: () -> Void

    var body: some View {
        if let track = player.currentTrack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ArtworkView(cacheKey: track.artworkCacheKey, title: track.title, size: 42, cornerRadius: 7)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                            player.togglePlayPause()
                        }
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .foregroundStyle(.primary)
                            .frame(width: 36, height: 36)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain)

                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.body)
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 36)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                if showProgress {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.secondary.opacity(0.2))
                                .frame(height: 2.5)
                            Capsule()
                                .fill(accentColor)
                                .frame(width: geo.size.width * player.progress, height: 2.5)
                                .animation(.linear(duration: 0.08), value: player.progress)
                        }
                    }
                    .frame(height: 2.5)
                }
            }
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)
        }
    }
}

struct NowPlayingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var player: AudioPlayerService
    @Bindable var library: LibraryStore
    @Bindable var settings: AppSettings

    @State private var mode: NowPlayingMode = .player
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0
    @State private var showAddToPlaylist = false
    @State private var showSettings = false
    @State private var selectedArtistName: String = ""

    // Animations
    @State private var slideDirection: Int = 1 // 1 = next, -1 = previous
    @State private var playButtonScale: CGFloat = 1.0
    @State private var prevButtonOffset: CGFloat = 0
    @State private var nextButtonOffset: CGFloat = 0
    @State private var dragDismissOffset: CGFloat = 0
    @State private var artworkDragOffset: CGFloat = 0

    private let rates: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]

    private var activeAccent: Color {
        if settings.matchArtworkAccent {
            return ArtworkColorExtractor.dominantColor(
                forCacheKey: player.currentTrack?.artworkCacheKey,
                fallback: settings.accentTheme.color
            )
        }
        return settings.accentTheme.color
    }

    var body: some View {
        let track = player.currentTrack
        let liveTrack = track.flatMap { library.track(for: $0.id) } ?? track

        GeometryReader { geo in
            let artworkSize = min(geo.size.width - 52, geo.size.height * 0.42, 340)

            ZStack {
                if let liveTrack {
                    VStack(spacing: 0) {
                        // Top Header
                        topHeader(for: liveTrack)
                            .padding(.horizontal, 22)
                            .padding(.top, 6)
                            .padding(.bottom, mode == .player ? 10 : 12)

                        // Animated Center Stage (Player / Lyrics / Queue — all inline!)
                        Group {
                            switch mode {
                            case .player:
                                playerStage(for: liveTrack, artworkSize: artworkSize)
                                    .transition(
                                        .asymmetric(
                                            insertion: .opacity.combined(with: .scale(scale: 0.96)),
                                            removal: .opacity.combined(with: .scale(scale: 0.96))
                                        )
                                    )

                            case .lyrics:
                                VStack(spacing: 12) {
                                    compactTrackHeader(for: liveTrack)
                                        .padding(.horizontal, 26)
                                    InlineLyricsView(
                                        player: player,
                                        library: library,
                                        track: liveTrack,
                                        autoFetchOnline: settings.autoFetchLyricsOnline
                                    )
                                }
                                .frame(maxHeight: .infinity)
                                .transition(
                                    .asymmetric(
                                        insertion: .opacity.combined(with: .move(edge: .bottom)),
                                        removal: .opacity.combined(with: .move(edge: .bottom))
                                    )
                                )

                            case .queue:
                                VStack(spacing: 12) {
                                    compactTrackHeader(for: liveTrack)
                                        .padding(.horizontal, 26)
                                    InlineQueueView(
                                        player: player,
                                        accentColor: settings.accentTheme.color,
                                        hapticsEnabled: settings.hapticsEnabled
                                    )
                                }
                                .frame(maxHeight: .infinity)
                                .transition(
                                    .asymmetric(
                                        insertion: .opacity.combined(with: .move(edge: .bottom)),
                                        removal: .opacity.combined(with: .move(edge: .bottom))
                                    )
                                )

                            case .songCard:
                                InlineSongCardView(
                                    player: player,
                                    library: library,
                                    track: liveTrack,
                                    accentColor: settings.accentTheme.color,
                                    onOpenArtist: { artist in
                                        selectedArtistName = artist
                                        withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                                            mode = .artist
                                        }
                                    },
                                    onAddToPlaylist: { showAddToPlaylist = true },
                                    onOpenLyrics: {
                                        withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                                            mode = .lyrics
                                        }
                                    },
                                    onDeleted: {
                                        if player.currentTrack == nil {
                                            dismiss()
                                        } else {
                                            withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                                                mode = .player
                                            }
                                        }
                                    }
                                )
                                .frame(maxHeight: .infinity)
                                .transition(
                                    .asymmetric(
                                        insertion: .opacity.combined(with: .move(edge: .bottom)),
                                        removal: .opacity.combined(with: .move(edge: .bottom))
                                    )
                                )

                            case .artist:
                                InlineArtistProfileView(
                                    artistName: selectedArtistName.isEmpty ? liveTrack.artist : selectedArtistName,
                                    player: player,
                                    library: library,
                                    accentColor: settings.accentTheme.color,
                                    onSelectSong: {
                                        withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                                            mode = .player
                                        }
                                    }
                                )
                                .frame(maxHeight: .infinity)
                                .transition(
                                    .asymmetric(
                                        insertion: .opacity.combined(with: .move(edge: .trailing)),
                                        removal: .opacity.combined(with: .move(edge: .trailing))
                                    )
                                )
                            }
                        }
                        .animation(.spring(response: 0.42, dampingFraction: 0.85), value: mode)

                        // Persistent Progress Bar + Transport + Volume + Bottom Bar
                        VStack(spacing: mode == .player ? 20 : 14) {
                            progressSection
                                .padding(.horizontal, 26)

                            transportSection
                                .padding(.horizontal, 18)

                            volumeSection
                                .padding(.horizontal, 26)

                            bottomActionBar
                                .padding(.horizontal, 26)
                        }
                        .padding(.top, mode == .player ? 12 : 10)
                        .padding(.bottom, 10)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .offset(y: dragDismissOffset)
                    .gesture(
                        mode == .player
                        ? DragGesture(minimumDistance: 24, coordinateSpace: .local)
                            .onChanged { value in
                                if value.translation.height > 0 && abs(value.translation.height) > abs(value.translation.width) {
                                    dragDismissOffset = value.translation.height * 0.85
                                }
                            }
                            .onEnded { value in
                                if value.translation.height > 140 {
                                    dismiss()
                                } else {
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                                        dragDismissOffset = 0
                                    }
                                }
                            }
                        : nil
                    )
                } else {
                    VStack(spacing: 14) {
                        Text("Nothing Playing")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.8))
                        Button("Close") { dismiss() }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.musicAccent)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background {
            GeometryReader { bgGeo in
                ambientBackground(for: liveTrack)
                    .frame(width: bgGeo.size.width, height: bgGeo.size.height)
                    .clipped()
                    .animation(.easeInOut(duration: 0.55), value: liveTrack?.id)
            }
            .ignoresSafeArea()
        }
        // . . . .
        // Came from AudioPlayerService.swift?
        // . . . .

        /*
            I never meant to cause you any sorrow
            I never meant to cause you any pain
            I only wanted one time to see you laughing
            I only wanted to see you laughing in the purple rain
            Purple rain, purple rain
            Purple rain, purple rain
            Purple rain, purple rain
            I only wanted to see you bathing in the purple rain
            Honey, I know, I know, I know times are changing
            It's time we reach out for something new
            Let me guide you to that purple rain
            Purple rain, purple rain
            Purple rain, purple rain
            Purple rain, purple rain
            I only wanted to see you laughing in the purple rain
            Purple rain, purple rain
            Purple rain, purple rain
            Purple rain, purple rain
            I only wanted to see you dancing in the purple rain
        */

        // . . . .
        // End of trail. Go back and enjoy the music.
        // . . . .

        .preferredColorScheme(.dark)
        .sheet(isPresented: $showAddToPlaylist) {
            if let current = liveTrack {
                AddToPlaylistSheet(library: library, track: current)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(settings: settings, library: library, player: player)
        }
    }

    // MARK: - Header

    private func topHeader(for liveTrack: Track) -> some View {
        HStack(alignment: .center) {
            Button {
                if mode != .player {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                        mode = .player
                    }
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: mode == .player ? "chevron.down" : "chevron.left")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 38, height: 38)
                    .background(.white.opacity(0.14), in: Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)

            Spacer()

            VStack(spacing: 2) {
                Text(headerTitle)
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.6)
                    .foregroundStyle(.white.opacity(0.58))
                Text(liveTrack.album == "Unknown Album" ? "Local Library" : liveTrack.album)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .animation(.easeInOut(duration: 0.25), value: mode)

            Spacer()

            Menu {
                Button {
                    showAddToPlaylist = true
                } label: {
                    Label("Add to Playlist", systemImage: "text.badge.plus")
                }

                Menu {
                    ForEach(rates, id: \.self) { rate in
                        Button {
                            player.setPlaybackRate(rate)
                        } label: {
                            HStack {
                                Text(rate == 1.0 ? "1.0x (Normal)" : String(format: "%.2gx", rate))
                                if player.playbackRate == rate {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label("Playback Speed (\(String(format: "%.2gx", player.playbackRate)))", systemImage: "gauge.with.dots.needle.67percent")
                }

                Menu {
                    ForEach(SleepTimerOption.presets) { option in
                        Button {
                            player.setSleepTimer(option)
                        } label: {
                            HStack {
                                Text(option.label)
                                if player.sleepTimerOption == option {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label("Sleep Timer", systemImage: "moon.zzz")
                }

                Divider()

                Button {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                        mode = (mode == .lyrics) ? .player : .lyrics
                    }
                } label: {
                    Label(mode == .lyrics ? "Back to Player" : "Show Lyrics", systemImage: "quote.bubble")
                }

                Button {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                        mode = (mode == .queue) ? .player : .queue
                    }
                } label: {
                    Label(mode == .queue ? "Back to Player" : "Up Next Queue", systemImage: "list.bullet")
                }

                Divider()

                Button {
                    showSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 38, height: 38)
                    .background(.white.opacity(0.14), in: Circle())
            }
        }
    }

    private var headerTitle: String {
        switch mode {
        case .player: return "NOW PLAYING"
        case .lyrics: return "LYRICS"
        case .queue: return "PLAYING NEXT"
        case .songCard: return "SONG INFO"
        case .artist: return "ARTIST"
        }
    }

    // MARK: - Player Center Stage

    private func playerStage(for liveTrack: Track, artworkSize: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)

            // Animated Hero Artwork Card
            ZStack {
                ArtworkView(
                    cacheKey: liveTrack.artworkCacheKey,
                    title: liveTrack.title,
                    size: max(artworkSize, 220),
                    cornerRadius: 24
                )
                .id(liveTrack.id)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(player.isPlaying ? 0.46 : 0.28), radius: player.isPlaying ? 28 : 16, y: player.isPlaying ? 16 : 8)
                .scaleEffect(player.isPlaying ? 1.0 : 0.89)
                .offset(x: artworkDragOffset)
                .rotationEffect(.degrees(Double(artworkDragOffset) * 0.025))
                .opacity(max(0.55, 1.0 - abs(Double(artworkDragOffset)) / 380.0))
                .gesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { value in
                            let dx = value.translation.width
                            let dy = value.translation.height
                            if abs(dx) >= abs(dy) {
                                artworkDragOffset = dx
                                dragDismissOffset = 0
                            } else if dy > 0 {
                                dragDismissOffset = dy * 0.85
                                artworkDragOffset = 0
                            }
                        }
                        .onEnded { value in
                            let dx = value.translation.width
                            let dy = value.translation.height
                            let predictedX = value.predictedEndTranslation.width
                            let predictedY = value.predictedEndTranslation.height

                            if abs(dx) >= abs(dy) {
                                if dx < -55 || predictedX < -140 {
                                    withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) {
                                        artworkDragOffset = 0
                                    }
                                    triggerNext()
                                } else if dx > 55 || predictedX > 140 {
                                    withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) {
                                        artworkDragOffset = 0
                                    }
                                    triggerPrevious()
                                } else {
                                    withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                                        artworkDragOffset = 0
                                    }
                                }
                            } else if dy > 110 || predictedY > 200 {
                                dismiss()
                            } else {
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                                    dragDismissOffset = 0
                                }
                            }
                        }
                )
                .transition(
                    .asymmetric(
                        insertion: .move(edge: slideDirection >= 0 ? .trailing : .leading)
                            .combined(with: .opacity)
                            .combined(with: .scale(scale: 0.92)),
                        removal: .move(edge: slideDirection >= 0 ? .leading : .trailing)
                            .combined(with: .opacity)
                            .combined(with: .scale(scale: 0.92))
                    )
                )
            }
            .animation(.spring(response: 0.46, dampingFraction: 0.76), value: player.isPlaying)
            .animation(.spring(response: 0.44, dampingFraction: 0.82), value: liveTrack.id)

            Spacer(minLength: 10)

            // Real-time FFT Cava-style Visualizer Strip
            if settings.visualizerStyle != .hidden {
                VisualizerBarsView(
                    isPlaying: player.isPlaying,
                    barCount: settings.visualizerBarCount,
                    maxHeight: 28,
                    color: settings.matchArtworkAccent ? activeAccent.opacity(0.92) : .white.opacity(0.88),
                    liveBands: player.spectrum.resample(to: settings.visualizerBarCount, sensitivity: 1.0),
                    style: settings.visualizerStyle,
                    sensitivity: settings.visualizerSensitivity
                )
                .padding(.bottom, 14)
            }

            // Track Info & Favorite (tap song title → Song Card, tap artist → Artist Profile)
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                            mode = .songCard
                        }
                    } label: {
                        Text(liveTrack.title)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)

                    Button {
                        selectedArtistName = liveTrack.artist
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                            mode = .artist
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(liveTrack.artist)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.white.opacity(0.75))
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                    .buttonStyle(.plain)
                }
                .id(liveTrack.id)
                .transition(
                    .asymmetric(
                        insertion: .move(edge: slideDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: slideDirection >= 0 ? .leading : .trailing).combined(with: .opacity)
                    )
                )
                .animation(.spring(response: 0.38, dampingFraction: 0.84), value: liveTrack.id)

                Spacer(minLength: 8)

                Button {
                    library.toggleFavorite(liveTrack.id)
                    player.syncTrackMetadata(from: library)
                } label: {
                    Image(systemName: liveTrack.isFavorite ? "heart.fill" : "heart")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(liveTrack.isFavorite ? Color.musicAccent : .white.opacity(0.9))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.12), in: Circle())
                        .symbolEffect(.bounce, value: liveTrack.isFavorite)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 6)
        }
    }

    // MARK: - Compact Track Header (used in Lyrics & Queue modes)

    private func compactTrackHeader(for liveTrack: Track) -> some View {
        HStack(spacing: 12) {
            ArtworkView(cacheKey: liveTrack.artworkCacheKey, title: liveTrack.title, size: 48, cornerRadius: 10)
                .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                .id(liveTrack.id)
                .transition(.opacity.combined(with: .scale(scale: 0.9)))

            VStack(alignment: .leading, spacing: 2) {
                Button {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                        mode = .songCard
                    }
                } label: {
                    Text(liveTrack.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)

                Button {
                    selectedArtistName = liveTrack.artist
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                        mode = .artist
                    }
                } label: {
                    Text(liveTrack.artist)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
            .id(liveTrack.id)
            .transition(.opacity)

            Spacer()

            Button {
                library.toggleFavorite(liveTrack.id)
                player.syncTrackMetadata(from: library)
            } label: {
                Image(systemName: liveTrack.isFavorite ? "heart.fill" : "heart")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(liveTrack.isFavorite ? Color.musicAccent : .white.opacity(0.85))
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.12), in: Circle())
                    .symbolEffect(.bounce, value: liveTrack.isFavorite)
            }
            .buttonStyle(.plain)
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.82), value: liveTrack.id)
    }

    // MARK: - Progress, Transport, Volume & Bottom Bar

    private var progressSection: some View {
        VStack(spacing: 6) {
            SmoothProgressBar(
                value: Binding(
                    get: { isScrubbing ? scrubValue : player.currentTime },
                    set: { scrubValue = $0 }
                ),
                duration: max(player.duration, 1),
                isDragging: $isScrubbing,
                onCommit: { finalTime in
                    player.seek(to: finalTime)
                }
            )

            HStack {
                Text(Track.formatTime(isScrubbing ? scrubValue : player.currentTime))
                Spacer()
                if let remaining = player.sleepTimerRemaining {
                    Label(Track.formatTime(remaining), systemImage: "moon.zzz.fill")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.14), in: Capsule())
                    Spacer()
                } else if player.sleepTimerOption == .endOfTrack {
                    Label("End of track", systemImage: "moon.zzz.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.14), in: Capsule())
                    Spacer()
                }
                Text("-" + Track.formatTime(max(player.duration - (isScrubbing ? scrubValue : player.currentTime), 0)))
            }
            .font(.caption.monospacedDigit().weight(.medium))
            .foregroundStyle(.white.opacity(0.65))
        }
    }

    private var transportSection: some View {
        HStack(spacing: mode == .player ? 36 : 32) {
            Button {
                triggerPrevious()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: mode == .player ? 32 : 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .offset(x: prevButtonOffset)
            }

            Button {
                triggerPlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(.white)
                        .frame(width: mode == .player ? 76 : 62, height: mode == .player ? 76 : 62)
                        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: mode == .player ? 28 : 22, weight: .bold))
                        .foregroundStyle(.black)
                        .offset(x: player.isPlaying ? 0 : 2)
                        .contentTransition(.symbolEffect(.replace.downUp))
                }
                .scaleEffect(playButtonScale)
            }

            Button {
                triggerNext()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: mode == .player ? 32 : 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .offset(x: nextButtonOffset)
            }
        }
        .buttonStyle(.plain)
    }

    private var volumeSection: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 16, height: 22, alignment: .center)

            SystemVolumeSlider()
                .frame(height: 22)

            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 18, height: 22, alignment: .center)
        }
        .frame(height: 22)
    }

    private var bottomActionBar: some View {
        HStack(spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                    mode = (mode == .lyrics) ? .player : .lyrics
                }
            } label: {
                Label("Lyrics", systemImage: mode == .lyrics ? "quote.bubble.fill" : "quote.bubble")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(mode == .lyrics ? Color.musicAccent : .white.opacity(0.92))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(.white.opacity(0.14))
                .frame(width: 0.5, height: 22)

            #if os(iOS)
            AirPlayButton(tintColor: .white)
                .frame(width: 68, height: 36)
            #else
            Image(systemName: "airplayaudio")
                .foregroundStyle(.white.opacity(0.92))
                .frame(width: 68, height: 36)
            #endif

            Rectangle()
                .fill(.white.opacity(0.14))
                .frame(width: 0.5, height: 22)

            Button {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                    mode = (mode == .queue) ? .player : .queue
                }
            } label: {
                Label("Queue", systemImage: mode == .queue ? "list.bullet.circle.fill" : "list.bullet")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(mode == .queue ? settings.accentTheme.color : .white.opacity(0.92))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .overlay(alignment: .topTrailing) {
                        if player.isShuffleEnabled || player.repeatMode != .off {
                            HStack(spacing: 3) {
                                if player.isShuffleEnabled {
                                    Image(systemName: "shuffle")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                if player.repeatMode != .off {
                                    Image(systemName: player.repeatMode.systemImage)
                                        .font(.system(size: 9, weight: .bold))
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(activeAccent, in: Capsule())
                            .offset(x: -4, y: -4)
                            .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.28, dampingFraction: 0.72), value: player.isShuffleEnabled)
                    .animation(.spring(response: 0.28, dampingFraction: 0.72), value: player.repeatMode)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .background(.ultraThinMaterial.opacity(0.68), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.6)
        )
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Control Animations

    private func triggerPlayPause() {
        if settings.hapticsEnabled {
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            #endif
        }
        withAnimation(.spring(response: 0.16, dampingFraction: 0.55)) {
            playButtonScale = 0.86
        }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
            player.togglePlayPause()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.62)) {
                playButtonScale = 1.0
            }
        }
    }

    private func triggerNext() {
        if settings.hapticsEnabled {
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            #endif
        }
        slideDirection = 1
        withAnimation(.spring(response: 0.14, dampingFraction: 0.6)) {
            nextButtonOffset = 6
        }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
            player.next()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.65)) {
                nextButtonOffset = 0
            }
        }
    }

    private func triggerPrevious() {
        if settings.hapticsEnabled {
            #if os(iOS)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            #endif
        }
        slideDirection = -1
        withAnimation(.spring(response: 0.14, dampingFraction: 0.6)) {
            prevButtonOffset = -6
        }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
            player.previous()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.65)) {
                prevButtonOffset = 0
            }
        }
    }

    // MARK: - Ambient Backdrop

    @ViewBuilder
    private func ambientBackground(for track: Track?) -> some View {
        ZStack {
            #if os(iOS)
            if let image = ArtworkCache.shared.image(forKey: track?.artworkCacheKey) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 85)
                    .scaleEffect(1.25)
                    .saturation(1.25)
            } else {
                backgroundGradient(for: track?.title ?? "")
            }
            #else
            backgroundGradient(for: track?.title ?? "")
            #endif

            LinearGradient(
                colors: [
                    .black.opacity(0.28),
                    .black.opacity(0.50),
                    .black.opacity(0.80),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private func backgroundGradient(for seed: String) -> LinearGradient {
        let hash = abs(seed.hashValue)
        let hue = Double(hash % 360) / 360.0
        let c1 = Color(hue: hue, saturation: 0.56, brightness: 0.34)
        let c2 = Color(hue: (hue + 0.09).truncatingRemainder(dividingBy: 1.0), saturation: 0.62, brightness: 0.16)
        let c3 = Color(red: 0.05, green: 0.05, blue: 0.08)
        return LinearGradient(colors: [c1, c2, c3], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Inline Queue View (no external sheet)

struct InlineQueueView: View {
    @Bindable var player: AudioPlayerService
    var accentColor: Color = .musicAccent
    var hapticsEnabled: Bool = true

    var body: some View {
        VStack(spacing: 10) {
            // Shuffle & Repeat Controls inside Queue
            HStack(spacing: 10) {
                Button {
                    if hapticsEnabled {
                        #if os(iOS)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        #endif
                    }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
                        player.toggleShuffle()
                    }
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(player.isShuffleEnabled ? .white : .white.opacity(0.8))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            player.isShuffleEnabled ? accentColor : Color.white.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    if hapticsEnabled {
                        #if os(iOS)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        #endif
                    }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
                        player.cycleRepeatMode()
                    }
                } label: {
                    Label(
                        player.repeatMode == .off ? "Repeat" : (player.repeatMode == .one ? "Repeat One" : "Repeat All"),
                        systemImage: player.repeatMode.systemImage
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.8) : .white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        player.repeatMode == .off ? Color.white.opacity(0.12) : accentColor,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 26)

            HStack {
                let upNextCount = max(player.queue.count - player.currentIndex - 1, 0)
                Text(upNextCount > 0 ? "UP NEXT • \(upNextCount)" : "UP NEXT")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
                if upNextCount > 0 {
                    Button("Clear") {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            player.clearUpNext()
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 26)

            let upNextStart = player.currentIndex + 1
            if player.queue.isEmpty || upNextStart >= player.queue.count {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "music.note.list")
                        .font(.system(size: 42))
                        .foregroundStyle(.white.opacity(0.4))
                    Text("No Upcoming Songs")
                        .font(.headline)
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Add songs from your Library using Play Next or Add to Queue.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                    Spacer()
                }
            } else {
                List {
                    ForEach(Array(player.queue[upNextStart...].enumerated()), id: \.element.id) { offset, track in
                        let actualIndex = upNextStart + offset
                        Button {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
                                player.jumpToQueueIndex(actualIndex)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                ArtworkView(cacheKey: track.artworkCacheKey, title: track.title, size: 46, cornerRadius: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text(track.artist)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.65))
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(track.formattedDuration)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                            .padding(.vertical, 3)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(.white.opacity(0.10))
                    }
                    .onDelete { offsets in
                        let shifted = IndexSet(offsets.map { $0 + upNextStart })
                        player.removeFromQueue(at: shifted)
                    }
                    .onMove { source, dest in
                        let shiftedSource = IndexSet(source.map { $0 + upNextStart })
                        player.moveInQueue(from: shiftedSource, to: dest + upNextStart)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.04),
                            .init(color: .black, location: 0.94),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
    }
}

// MARK: - Shared Relative Pill Bar (used by both Music & Volume bars)

struct RelativePillBar: View {
    @Binding var value: Double
    let maxValue: Double
    @Binding var isDragging: Bool
    var onChanged: ((Double) -> Void)? = nil
    var onCommit: ((Double) -> Void)? = nil

    @State private var dragStartValue: Double = 0

    private var clampedFraction: Double {
        guard maxValue > 0 else { return 0 }
        return min(max(value / maxValue, 0), 1)
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let barHeight: CGFloat = isDragging ? 11 : 6

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.24))
                    .frame(height: barHeight)

                Capsule()
                    .fill(.white.opacity(isDragging ? 1.0 : 0.92))
                    .frame(width: clampedFraction > 0 ? max(barHeight, width * clampedFraction) : 0, height: barHeight)
                    .animation(isDragging ? nil : .linear(duration: 0.06), value: clampedFraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isDragging)
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { gesture in
                        if !isDragging {
                            isDragging = true
                            dragStartValue = value
                            #if os(iOS)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            #endif
                        }
                        let delta = (gesture.translation.width / width) * maxValue
                        let next = min(max(dragStartValue + delta, 0), maxValue)
                        value = next
                        onChanged?(next)
                    }
                    .onEnded { gesture in
                        let delta = (gesture.translation.width / width) * maxValue
                        let finalValue = min(max(dragStartValue + delta, 0), maxValue)
                        value = finalValue
                        isDragging = false
                        onCommit?(finalValue)
                    }
            )
        }
        .frame(height: 28)
    }
}

// MARK: - Smooth Progress Bar

struct SmoothProgressBar: View {
    @Binding var value: Double
    let duration: Double
    @Binding var isDragging: Bool
    var onCommit: (Double) -> Void

    var body: some View {
        RelativePillBar(
            value: $value,
            maxValue: max(duration, 1),
            isDragging: $isDragging,
            onCommit: onCommit
        )
    }
}

// MARK: - Matching System Volume Pill Bar

#if os(iOS)
private struct HiddenVolumeView: UIViewRepresentable {
    let onSliderReady: (UISlider) -> Void

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        view.showsVolumeSlider = true
        view.isUserInteractionEnabled = false
        if let slider = view.subviews.first(where: { $0 is UISlider }) as? UISlider {
            DispatchQueue.main.async {
                onSliderReady(slider)
            }
        }
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        if let slider = uiView.subviews.first(where: { $0 is UISlider }) as? UISlider {
            DispatchQueue.main.async {
                onSliderReady(slider)
            }
        }
    }
}

struct SystemVolumeSlider: View {
    @State private var volume: Double = Double(AVAudioSession.sharedInstance().outputVolume)
    @State private var isDragging = false
    @State private var systemSlider: UISlider?
    @State private var volumeObservation: NSKeyValueObservation?

    var body: some View {
        ZStack {
            HiddenVolumeView { slider in
                if systemSlider !== slider {
                    systemSlider = slider
                }
            }
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .allowsHitTesting(false)

            RelativePillBar(
                value: $volume,
                maxValue: 1.0,
                isDragging: $isDragging,
                onChanged: { newVal in
                    systemSlider?.setValue(Float(newVal), animated: false)
                },
                onCommit: { finalVal in
                    systemSlider?.setValue(Float(finalVal), animated: false)
                }
            )
        }
        .onAppear {
            let session = AVAudioSession.sharedInstance()
            volume = Double(session.outputVolume)
            volumeObservation = session.observe(\.outputVolume, options: [.new]) { _, change in
                guard let newVolume = change.newValue else { return }
                Task { @MainActor in
                    if !isDragging {
                        volume = Double(newVolume)
                    }
                }
            }
        }
        .onDisappear {
            volumeObservation?.invalidate()
            volumeObservation = nil
        }
    }
}
#else
struct SystemVolumeSlider: View {
    @State private var volume: Double = 0.7
    @State private var isDragging = false

    var body: some View {
        RelativePillBar(
            value: $volume,
            maxValue: 1.0,
            isDragging: $isDragging
        )
    }
}
#endif
