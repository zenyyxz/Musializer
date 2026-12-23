import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var library = LibraryStore()
    @State private var player = AudioPlayerService()
    @State private var settings = AppSettings()
    @State private var showFileImporter = false
    @State private var showSettings = false
    @State private var toastMessage: String?
    @State private var selectedTab: Int = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                HomeView(
                    library: library,
                    player: player,
                    onImportFiles: { showFileImporter = true },
                    onSyncDeviceLibrary: {
                        Task { await library.syncDeviceMediaLibrary() }
                    },
                    onOpenSettings: { showSettings = true }
                )
                .tag(0)
                .tabItem {
                    Label("Home", systemImage: "house.fill")
                }

                LibraryView(
                    library: library,
                    player: player,
                    onImportFiles: { showFileImporter = true },
                    onSyncDeviceLibrary: {
                        Task { await library.syncDeviceMediaLibrary() }
                    }
                )
                .tag(1)
                .tabItem {
                    Label("Library", systemImage: "square.stack.fill")
                }

                PlaylistsView(library: library, player: player)
                    .tag(2)
                    .tabItem {
                        Label("Playlists", systemImage: "music.note.list")
                    }

                SearchView(library: library, player: player)
                    .tag(3)
                    .tabItem {
                        Label("Search", systemImage: "magnifyingglass")
                    }
            }
            .tint(settings.accentTheme.color)

            if player.currentTrack != nil {
                MiniPlayerBar(player: player, showProgress: settings.showMiniPlayerProgress, accentColor: settings.accentTheme.color) {
                    player.showNowPlaying = true
                }
                .padding(.bottom, 56)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if library.isImporting {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(.white)
                    Text("Importing music…")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.black.opacity(0.82), in: Capsule())
                .padding(.bottom, player.currentTrack != nil ? 124 : 72)
            } else if let toastMessage {
                Text(toastMessage)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.82), in: Capsule())
                    .padding(.bottom, player.currentTrack != nil ? 124 : 72)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .animation(.easeInOut(duration: 0.25), value: player.currentTrack != nil)
        .animation(.easeInOut(duration: 0.2), value: toastMessage)
        .onAppear {
            // . . . . .
            /*  Time, it needs time
                To win back your love again
                I will be there
                I will be there
                Love, only love
                Can bring back your love someday
                I will be there
                I will be there
                Fight, babe, I'll fight
                To win back your love again
                I will be there
                I will be there
                Love, only love
                Can bring down the wall someday
                I will be there
                I will be there
                If we'd go again
                All the way from the start
                I would try to change
                Things that killed our love
                Your pride has built a wall
                So strong that I can't get through
                Is there really no chance
                To start once again?
                I'm loving you
                And try, baby, try
                To trust in my love again
                I will be there
                I will be there
                Love, our love
                Shouldn't be thrown away
                I will be there
                I will be there
                If we'd go again
                All the way from the start
                I would try to change
                Things that killed our love
                Your pride has built a wall
                So strong that I can't get through
                Is there really no chance
                To start once again?
                If we'd go again
                All the way from the start
                I would try to change
                Things that killed our love
                Yes, I've hurt your pride
                And I know what you've been through
                You should give me a chance
                This can't be the end
                I'm still loving you
                I'm still loving you
                I'm still loving you
                I need your love
                I'm still loving you
                Still loving you, baby
                I'm still loving you
                I need your love
                I'm still loving you
                I need your love
                I need your love
                I need your love
                Still loving you */
            // . . . .
            // Still thinking of you, darling. I'm sorry for everything I did back then.
            // It's been over three years since our breakup,
            // and I still can't let go. What am I supposed to do?

            // I feel so hollow.

            player.attachLibrary(library)
            player.crossfadeDuration = settings.crossfadeDuration
            player.applyEQGains(settings.eqGains)
            player.restoreLastPlaybackState(from: library)
            Task { await library.rescanLocalFolders() }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { await library.rescanLocalFolders() }
            } else if newPhase == .background || newPhase == .inactive {
                player.savePlaybackState()
            }
        }
        .onChange(of: library.statusMessage) { _, newMessage in
            guard let msg = newMessage else { return }
            toastMessage = msg
            library.statusMessage = nil
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2.8))
                if toastMessage == msg {
                    toastMessage = nil
                }
            }
        }
        .onOpenURL { url in
            guard url.scheme == "musializer" else { return }
            switch url.host {
            case "nowplaying":
                if player.currentTrack != nil {
                    player.showNowPlaying = true
                }
            case "shuffle":
                if !library.tracks.isEmpty {
                    player.playShuffled(list: library.tracks)
                    player.showNowPlaying = true
                }
            case "favorites":
                selectedTab = 2
            case "library":
                selectedTab = 1
            default:
                selectedTab = 0
            }
        }
        .preferredColorScheme(settings.appearance.colorScheme)
        .fullScreenCover(isPresented: $player.showNowPlaying) {
            NowPlayingSheet(player: player, library: library, settings: settings)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(settings: settings, library: library, player: player)
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                Task { await library.importFiles(from: urls) }
            case .failure:
                library.statusMessage = "Could not open selected audio files."
            }
        }
    }
}
