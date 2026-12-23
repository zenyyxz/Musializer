import SwiftUI
#if os(iOS)
import UIKit
#endif

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var settings: AppSettings
    @Bindable var library: LibraryStore
    @Bindable var player: AudioPlayerService

    @State private var showResetConfirm = false
    @State private var showClearLyricsConfirm = false
    @State private var showDisconnectAppleMusicConfirm = false
    @State private var showClearMusicFolderConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                // Appearance
                Section("Appearance") {
                    Picker("Theme", selection: $settings.appearance) {
                        ForEach(AppearancePreference.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Accent Color")
                            .font(.subheadline)
                        HStack(spacing: 12) {
                            ForEach(AccentTheme.allCases) { theme in
                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                                        settings.accentTheme = theme
                                    }
                                } label: {
                                    Circle()
                                        .fill(theme.color)
                                        .frame(width: 30, height: 30)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(.primary.opacity(settings.accentTheme == theme ? 0.9 : 0.15), lineWidth: settings.accentTheme == theme ? 2.5 : 1)
                                        )
                                        .scaleEffect(settings.accentTheme == theme ? 1.12 : 1.0)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(theme.rawValue)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    Toggle("Match Accent to Artwork", isOn: $settings.matchArtworkAccent)

                    Toggle("Show Mini Player Progress", isOn: $settings.showMiniPlayerProgress)
                }

                // Equalizer (Real 5-Band DSP)
                Section {
                    Picker("Preset", selection: $settings.eqPreset) {
                        ForEach(EQPreset.allCases) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }
                    .onChange(of: settings.eqPreset) { _, _ in
                        player.applyEQGains(settings.eqGains)
                    }

                    let labels = ["60 Hz", "230 Hz", "910 Hz", "3.6 kHz", "12 kHz"]
                    ForEach(0..<5, id: \.self) { band in
                        VStack(spacing: 4) {
                            HStack {
                                Text(labels[band])
                                    .font(.caption.weight(.medium))
                                Spacer()
                                let val = settings.eqGains.indices.contains(band) ? settings.eqGains[band] : 0
                                Text(String(format: "%+.1f dB", val))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Slider(
                                value: Binding(
                                    get: { Double(settings.eqGains.indices.contains(band) ? settings.eqGains[band] : 0) },
                                    set: { newVal in
                                        var updated = settings.eqGains
                                        if updated.indices.contains(band) {
                                            updated[band] = Float(newVal)
                                            settings.eqGains = updated
                                            if settings.eqPreset != .custom {
                                                settings.eqPreset = .custom
                                            }
                                            player.applyEQGains(updated)
                                        }
                                    }
                                ),
                                in: -8...8,
                                step: 0.5
                            )
                        }
                    }
                } header: {
                    Text("5-Band Equalizer")
                } footer: {
                    Text("Applied in real time via peaking biquad filters to local audio files.")
                }

                // Visualizer
                Section {
                    Picker("Style", selection: $settings.visualizerStyle) {
                        ForEach(VisualizerStyle.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }

                    if settings.visualizerStyle != .hidden {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Bars")
                                Spacer()
                                Text("\(settings.visualizerBarCount)")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(
                                value: Binding(
                                    get: { Double(settings.visualizerBarCount) },
                                    set: { settings.visualizerBarCount = Int($0.rounded()) }
                                ),
                                in: 12...36,
                                step: 2
                            )
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Sensitivity")
                                Spacer()
                                Text(String(format: "%.1fx", settings.visualizerSensitivity))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(value: $settings.visualizerSensitivity, in: 0.5...2.0, step: 0.1)
                        }

                        // Live preview
                        HStack {
                            Spacer()
                            VisualizerBarsView(
                                isPlaying: player.isPlaying,
                                barCount: settings.visualizerBarCount,
                                maxHeight: 28,
                                color: settings.accentTheme.color,
                                liveBands: player.spectrum.resample(to: settings.visualizerBarCount, sensitivity: 1.0),
                                style: settings.visualizerStyle,
                                sensitivity: settings.visualizerSensitivity
                            )
                            Spacer()
                        }
                        .padding(.vertical, 6)
                    }
                } header: {
                    Text("Visualizer")
                } footer: {
                    Text(player.spectrum.isLiveFFTActive
                         ? "Real-time FFT audio analysis is active for this song."
                         : "Local MP3/M4A/WAV/FLAC files use real-time FFT analysis. Apple Music library tracks fall back to smooth animation.")
                }

                // Playback & Feedback
                Section("Playback") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Crossfade")
                            Spacer()
                            Text(settings.crossfadeDuration < 0.5 ? "Off (Gapless)" : String(format: "%.0f sec", settings.crossfadeDuration))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $settings.crossfadeDuration, in: 0...8, step: 1)
                            .onChange(of: settings.crossfadeDuration) { _, newValue in
                                player.crossfadeDuration = newValue
                            }
                    }

                    Toggle("Haptic Feedback", isOn: $settings.hapticsEnabled)

                    Picker("Default Speed", selection: Binding(
                        get: { player.playbackRate },
                        set: { player.setPlaybackRate($0) }
                    )) {
                        Text("0.75x").tag(Float(0.75))
                        Text("1.0x (Normal)").tag(Float(1.0))
                        Text("1.25x").tag(Float(1.25))
                        Text("1.5x").tag(Float(1.5))
                        Text("2.0x").tag(Float(2.0))
                    }
                }

                // Lyrics
                Section {
                    Toggle("Auto-Fetch Online Lyrics", isOn: $settings.autoFetchLyricsOnline)

                    Button(role: .destructive) {
                        showClearLyricsConfirm = true
                    } label: {
                        Label("Clear Cached Lyrics", systemImage: "trash")
                    }
                } header: {
                    Text("Lyrics")
                } footer: {
                    Text("Embedded lyrics inside your audio files are always used first. When enabled, missing lyrics are fetched from LRCLIB and cached offline.")
                }

                // Library Maintenance
                Section("Library") {
                    NavigationLink {
                        ListeningStatsView(
                            library: library,
                            player: player,
                            accentColor: settings.accentTheme.color
                        )
                    } label: {
                        Label("Your Replay & Stats", systemImage: "chart.bar.fill")
                    }

                    Button {
                        Task { await library.rescanLocalFolders() }
                    } label: {
                        Label("Rescan Musializer Folder", systemImage: "arrow.clockwise")
                    }

                    HStack {
                        Text("Total Songs")
                        Spacer()
                        Text("\(library.tracks.count)")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("Cached Lyrics")
                        Spacer()
                        Text("\(library.tracks.filter { $0.lyrics?.isEmpty == false }.count)")
                            .foregroundStyle(.secondary)
                    }

                    Button(role: .destructive) {
                        showClearMusicFolderConfirm = true
                    } label: {
                        HStack {
                            Label("Clear Musializer/Music Folder", systemImage: "folder.badge.minus")
                            Spacer()
                            let folderCount = library.musicFolderFileCount()
                            if folderCount > 0 {
                                Text("\(folderCount)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Apple Music Connection
                Section {
                    if library.isAppleMusicConnected {
                        HStack {
                            Label("Status", systemImage: "music.note.house.fill")
                            Spacer()
                            Text(library.mediaLibraryTrackCount > 0
                                 ? "Connected (\(library.mediaLibraryTrackCount))"
                                 : "Authorized")
                                .foregroundStyle(.secondary)
                        }

                        Button(role: .destructive) {
                            showDisconnectAppleMusicConfirm = true
                        } label: {
                            Label("Disconnect from Apple Music", systemImage: "minus.circle")
                        }

                        #if os(iOS)
                        Button {
                            if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(settingsURL)
                            }
                        } label: {
                            Label("Manage Permission in iOS Settings", systemImage: "gear")
                        }
                        #endif
                    } else {
                        Button {
                            Task { await library.syncDeviceMediaLibrary() }
                        } label: {
                            Label("Connect & Sync Apple Music", systemImage: "music.note.house")
                        }
                    }
                } header: {
                    Text("Apple Music")
                } footer: {
                    Text(library.isAppleMusicConnected
                         ? "Disconnecting removes all synced Apple Music songs from Musializer. To revoke system access completely, toggle Media & Apple Music off in iOS Settings."
                         : "Syncs local, non-DRM songs already downloaded on your iPhone.")
                }

                // Reset
                Section {
                    Button("Reset Settings to Defaults", role: .destructive) {
                        showResetConfirm = true
                    }
                }
            }
            .navigationTitle("Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Clear Cached Lyrics?", isPresented: $showClearLyricsConfirm) {
                Button("Clear", role: .destructive) {
                    for i in library.tracks.indices {
                        library.tracks[i].lyrics = nil
                    }
                    library.save()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes downloaded/cached lyrics from library storage. Embedded lyrics inside your audio files are never touched.")
            }
            .alert("Reset Settings?", isPresented: $showResetConfirm) {
                Button("Reset", role: .destructive) {
                    settings.resetDefaults()
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Disconnect from Apple Music?", isPresented: $showDisconnectAppleMusicConfirm) {
                Button("Disconnect", role: .destructive) {
                    _ = library.disconnectAppleMusic()
                    player.pruneDeletedTracks(using: library)
                }
                #if os(iOS)
                Button("Open iOS Settings") {
                    _ = library.disconnectAppleMusic()
                    player.pruneDeletedTracks(using: library)
                    if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(settingsURL)
                    }
                }
                #endif
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes \(library.mediaLibraryTrackCount) synced Apple Music song\(library.mediaLibraryTrackCount == 1 ? "" : "s") from Musializer and your playlists. Your songs stay untouched in the Apple Music app.")
            }
            .alert("Clear Musializer/Music Folder?", isPresented: $showClearMusicFolderConfirm) {
                Button("Clear Folder", role: .destructive) {
                    _ = library.clearMusicFolder()
                    player.pruneDeletedTracks(using: library)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                let count = max(library.musicFolderFileCount(), library.localMusicFolderTrackCount)
                Text("This permanently deletes \(count) file\(count == 1 ? "" : "s") inside On My iPhone → Musializer → Music and removes them from your library and playlists. This cannot be undone.")
            }
        }
        .tint(settings.accentTheme.color)
    }
}
