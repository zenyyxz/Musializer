import AVFoundation
import Foundation
import Observation
#if os(iOS)
import MediaPlayer
import UIKit
#endif

@MainActor
@Observable
final class AudioPlayerService {
    var currentTrack: Track?
    var queue: [Track] = []
    var currentIndex: Int = 0
    var isPlaying: Bool = false
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var isShuffleEnabled: Bool = false
    var repeatMode: RepeatMode = .off
    var playbackRate: Float = 1.0
    var showNowPlaying: Bool = false

    // Sleep timer state
    var sleepTimerOption: SleepTimerOption = .off
    var sleepTimerRemaining: TimeInterval?

    // Real-time FFT spectrum analyzer + 5-band EQ
    let spectrum = AudioSpectrumAnalyzer()

    // Crossfade (0 = gapless / off, up to 8s)
    var crossfadeDuration: Double = 0.0

    private var originalQueue: [Track] = []
    private var player: AVPlayer?
    private var fadingOutPlayer: AVPlayer?
    private var crossfadeTask: Task<Void, Never>?
    private var didTriggerCrossfadeForCurrent = false
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var sleepTimerTask: Task<Void, Never>?
    private weak var libraryStore: LibraryStore?
    private var isSeeking = false
    private var lastSavedTimestamp: TimeInterval = 0
    private var lastObservedPlaybackTime: TimeInterval?
    private var pendingListenedSeconds: TimeInterval = 0
    private var currentSessionListenedSeconds: TimeInterval = 0
    private var didRecordPlayForCurrent = false
    private let savedStateKey = "player.lastPlaybackState"

    private struct SavedPlaybackState: Codable {
        let trackID: UUID
        let position: TimeInterval
        let duration: TimeInterval
        let queueTrackIDs: [UUID]
        let currentIndex: Int
        let isShuffleEnabled: Bool
        let repeatMode: RepeatMode
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    init() {
        configureAudioSession()
        configureRemoteCommands()
        observeAudioSessionEvents()
    }

    func attachLibrary(_ store: LibraryStore) {
        self.libraryStore = store
    }

    func savePlaybackState() {
        flushListenedTime()
        guard let currentTrack else { return }
        let state = SavedPlaybackState(
            trackID: currentTrack.id,
            position: max(currentTime, 0),
            duration: max(duration, currentTrack.duration),
            queueTrackIDs: queue.map(\.id),
            currentIndex: currentIndex,
            isShuffleEnabled: isShuffleEnabled,
            repeatMode: repeatMode
        )
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: savedStateKey)
        }
        WidgetBridge.save(
            track: currentTrack,
            isPlaying: isPlaying,
            currentTime: currentTime,
            duration: duration,
            library: libraryStore
        )
    }

    func restoreLastPlaybackState(from store: LibraryStore) {
        guard currentTrack == nil,
              let data = UserDefaults.standard.data(forKey: savedStateKey),
              let state = try? JSONDecoder().decode(SavedPlaybackState.self, from: data) else {
            return
        }

        let lookup = Dictionary(uniqueKeysWithValues: store.tracks.map { ($0.id, $0) })
        guard let restoredTrack = lookup[state.trackID] else { return }

        let restoredQueue = state.queueTrackIDs.compactMap { lookup[$0] }
        self.queue = restoredQueue.isEmpty ? [restoredTrack] : restoredQueue
        self.originalQueue = self.queue
        if let idx = self.queue.firstIndex(where: { $0.id == restoredTrack.id }) {
            self.currentIndex = idx
        } else {
            self.currentIndex = 0
        }

        self.currentTrack = restoredTrack
        self.duration = state.duration > 0 ? state.duration : restoredTrack.duration
        self.currentTime = min(max(state.position, 0), max(self.duration, state.position))
        self.isShuffleEnabled = state.isShuffleEnabled
        self.repeatMode = state.repeatMode
        self.isPlaying = false
        updateNowPlayingInfo()
    }

    func applyEQGains(_ gains: [Float]) {
        spectrum.updateEQGains(gains)
    }

    func syncTrackMetadata(from store: LibraryStore) {
        guard let current = currentTrack,
              let updated = store.track(for: current.id) else { return }
        currentTrack = updated
        if currentIndex < queue.count, queue[currentIndex].id == updated.id {
            queue[currentIndex] = updated
        }
        updateNowPlayingInfo()
    }

    // MARK: - Audio Session & Remote Controls

    private func configureAudioSession() {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            // Audio session activation may fail in simulator/restricted contexts
        }
        #endif
    }

    private func configureRemoteCommands() {
        #if os(iOS)
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let positionTime = positionEvent.positionTime
            Task { @MainActor in
                self?.seek(to: positionTime)
            }
            return .success
        }
        #endif
    }

    private func observeAudioSessionEvents() {
        #if os(iOS)
        let nc = NotificationCenter.default
        interruptionObserver = nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
                return
            }
            let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch type {
                case .began:
                    self.pause()
                case .ended:
                    if let optionsValue,
                       AVAudioSession.InterruptionOptions(rawValue: optionsValue).contains(.shouldResume) {
                        self.resume()
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
                return
            }
            if reason == .oldDeviceUnavailable {
                Task { @MainActor [weak self] in
                    self?.pause()
                }
            }
        }
        #endif
    }

    // MARK: - Playback Controls

    func play(track: Track, in list: [Track]? = nil, shuffle: Bool = false, openPlayer: Bool = true) {
        let baseList = (list?.isEmpty == false) ? list! : [track]
        originalQueue = baseList
        isShuffleEnabled = shuffle

        if shuffle {
            var remaining = baseList.filter { $0.id != track.id }
            remaining.shuffle()
            queue = [track] + remaining
            currentIndex = 0
        } else {
            queue = baseList
            currentIndex = baseList.firstIndex(where: { $0.id == track.id }) ?? 0
        }

        loadAndPlay(track: queue[currentIndex])
        if openPlayer {
            showNowPlaying = true
        }
    }

    func playShuffled(list: [Track]) {
        guard !list.isEmpty else { return }
        originalQueue = list
        isShuffleEnabled = true
        queue = list.shuffled()
        currentIndex = 0
        loadAndPlay(track: queue[0])
    }

    private func flushListenedTime() {
        guard pendingListenedSeconds >= 0.5, let trackID = currentTrack?.id else { return }
        let delta = pendingListenedSeconds
        pendingListenedSeconds = 0
        libraryStore?.addListenedTime(delta, for: trackID)
    }

    private func attachTimeObserver(to targetPlayer: AVPlayer) {
        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserver = targetPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, !self.isSeeking else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 {
                    // Accumulate ONLY actual forward playback time (skips & seeks are excluded)
                    if self.isPlaying, let last = self.lastObservedPlaybackTime {
                        let dt = sec - last
                        if dt > 0 && dt < 1.5 {
                            self.pendingListenedSeconds += dt
                            self.currentSessionListenedSeconds += dt

                            // Count a play only after genuinely listening (30s or 50% of short tracks)
                            let playThreshold = min(30.0, max(self.duration * 0.5, 5.0))
                            if !self.didRecordPlayForCurrent,
                               self.currentSessionListenedSeconds >= playThreshold,
                               let trackID = self.currentTrack?.id {
                                self.didRecordPlayForCurrent = true
                                self.libraryStore?.recordPlay(for: trackID)
                            }
                        }
                    }
                    self.lastObservedPlaybackTime = sec
                    self.currentTime = sec
                }
                if let itemDuration = self.player?.currentItem?.duration.seconds,
                   itemDuration.isFinite && itemDuration > 0 {
                    self.duration = itemDuration
                }

                // Trigger smooth crossfade before track ends when enabled
                if self.crossfadeDuration >= 0.5,
                   self.isPlaying,
                   !self.didTriggerCrossfadeForCurrent,
                   self.repeatMode != .one,
                   self.sleepTimerOption != .endOfTrack,
                   self.duration > self.crossfadeDuration + 2,
                   self.duration - self.currentTime <= self.crossfadeDuration,
                   (self.currentIndex + 1 < self.queue.count || self.repeatMode == .all) {
                    self.didTriggerCrossfadeForCurrent = true
                    self.performCrossfadeToNext()
                }

                // Periodically persist playback position & listened seconds (~every 4s)
                let now = Date().timeIntervalSinceReferenceDate
                if self.isPlaying, now - self.lastSavedTimestamp >= 4.0 {
                    self.lastSavedTimestamp = now
                    self.savePlaybackState()
                }
            }
        }
    }

    private func loadAndPlay(track: Track, startTime: TimeInterval = 0) {
        guard let assetURL = libraryStore?.url(for: track) else {
            return
        }

        cleanupCurrentItem()
        configureAudioSession()

        let asset = AVURLAsset(url: assetURL)
        let item = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: item)
        self.player = newPlayer
        self.currentTrack = track
        self.currentTime = startTime
        self.duration = track.duration
        self.lastObservedPlaybackTime = startTime
        self.pendingListenedSeconds = 0
        self.currentSessionListenedSeconds = 0
        self.didRecordPlayForCurrent = false

        // Observe track end
        didTriggerCrossfadeForCurrent = false
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleTrackEnded()
            }
        }

        attachTimeObserver(to: newPlayer)

        // . . . .
        // Came here from ContentView.swift?
        // Still recording the same recents, just never quite clearing the queue.
        // . . . .

        newPlayer.volume = 1.0
        isPlaying = true
        libraryStore?.recordRecent(for: track.id)
        updateNowPlayingInfo()

        // Attach real-time FFT + EQ tap BEFORE calling play() so iOS always binds it reliably
        if track.source == .localFile {
            let expectedTrackID = track.id
            Task { [weak self] in
                await self?.spectrum.attachTap(to: item, asset: asset)
                guard let self, self.currentTrack?.id == expectedTrackID, self.isPlaying else { return }
                if startTime > 0.5 {
                    let cm = CMTime(seconds: startTime, preferredTimescale: 600)
                    await newPlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
                }
                newPlayer.play()
                newPlayer.rate = self.playbackRate
            }
        } else {
            spectrum.reset()
            if startTime > 0.5 {
                let cm = CMTime(seconds: startTime, preferredTimescale: 600)
                newPlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
            }
            newPlayer.play()
            newPlayer.rate = playbackRate
        }
    }

    private func performCrossfadeToNext() {
        guard !queue.isEmpty else { return }
        let nextIndex: Int
        if currentIndex + 1 < queue.count {
            nextIndex = currentIndex + 1
        } else if repeatMode == .all {
            nextIndex = 0
        } else {
            return
        }

        let nextTrack = queue[nextIndex]
        guard let assetURL = libraryStore?.url(for: nextTrack) else { return }

        // Flush outgoing track's real listened time before switching
        flushListenedTime()

        // Detach old observer & move old player to fadingOutPlayer
        if let observer = timeObserver, let oldPlayer = player {
            oldPlayer.removeTimeObserver(observer)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil

        crossfadeTask?.cancel()
        fadingOutPlayer?.pause()
        let outgoing = player
        fadingOutPlayer = outgoing

        // Start incoming player at volume 0
        currentIndex = nextIndex
        let asset = AVURLAsset(url: assetURL)
        let item = AVPlayerItem(asset: asset)
        let incoming = AVPlayer(playerItem: item)
        incoming.volume = 0.0
        self.player = incoming
        self.currentTrack = nextTrack
        self.currentTime = 0
        self.duration = nextTrack.duration
        self.lastObservedPlaybackTime = 0
        self.pendingListenedSeconds = 0
        self.currentSessionListenedSeconds = 0
        self.didRecordPlayForCurrent = false
        self.didTriggerCrossfadeForCurrent = false

        if nextTrack.source == .localFile {
            Task { [weak self] in
                await self?.spectrum.attachTap(to: item, asset: asset)
            }
        } else {
            spectrum.reset()
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleTrackEnded()
            }
        }

        attachTimeObserver(to: incoming)

        incoming.play()
        incoming.rate = playbackRate
        isPlaying = true
        libraryStore?.recordRecent(for: nextTrack.id)
        updateNowPlayingInfo()

        let fadeDuration = crossfadeDuration
        let steps = 24
        let stepSeconds = fadeDuration / Double(steps)
        crossfadeTask = Task { @MainActor [weak self] in
            for step in 1...steps {
                try? await Task.sleep(for: .seconds(stepSeconds))
                guard !Task.isCancelled else { break }
                let t = Float(step) / Float(steps)
                outgoing?.volume = 1.0 - t
                incoming.volume = t
            }
            outgoing?.pause()
            if self?.fadingOutPlayer === outgoing {
                self?.fadingOutPlayer = nil
            }
            incoming.volume = 1.0
        }
    }

    private func cleanupCurrentItem() {
        flushListenedTime()
        lastObservedPlaybackTime = nil
        if let observer = timeObserver, let player {
            player.removeTimeObserver(observer)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        crossfadeTask?.cancel()
        crossfadeTask = nil
        fadingOutPlayer?.pause()
        fadingOutPlayer = nil
        endObserver = nil
        player?.pause()
        spectrum.reset()
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        savePlaybackState()
        updateNowPlayingInfo()
    }

    func resume() {
        guard let current = currentTrack else {
            if let first = queue.first {
                loadAndPlay(track: first)
            }
            return
        }
        // If restored from saved state on launch (player not created yet), load directly at saved position
        if player == nil {
            loadAndPlay(track: current, startTime: currentTime)
            return
        }
        configureAudioSession()
        player?.play()
        player?.rate = playbackRate
        isPlaying = true
        updateNowPlayingInfo()
    }

    func seek(to time: TimeInterval) {
        flushListenedTime()
        let clamped = min(max(time, 0), max(duration, 0))
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        currentTime = clamped
        lastObservedPlaybackTime = clamped
        isSeeking = true
        savePlaybackState()
        updateNowPlayingInfo()

        guard let player else {
            isSeeking = false
            return
        }
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isSeeking = false
            }
        }
    }

    func next() {
        guard !queue.isEmpty else { return }
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            loadAndPlay(track: queue[currentIndex])
        } else if repeatMode == .all {
            currentIndex = 0
            loadAndPlay(track: queue[0])
        } else {
            seek(to: 0)
            pause()
        }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        if currentIndex > 0 {
            currentIndex -= 1
            loadAndPlay(track: queue[currentIndex])
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
            loadAndPlay(track: queue[currentIndex])
        } else {
            seek(to: 0)
        }
    }

    private func handleTrackEnded() {
        if sleepTimerOption == .endOfTrack {
            setSleepTimer(.off)
            seek(to: 0)
            pause()
            return
        }

        switch repeatMode {
        case .one:
            seek(to: 0)
            resume()
        case .all:
            next()
        case .off:
            if currentIndex + 1 < queue.count {
                currentIndex += 1
                loadAndPlay(track: queue[currentIndex])
            } else {
                seek(to: 0)
                pause()
            }
        }
    }

    func toggleShuffle() {
        isShuffleEnabled.toggle()
        guard let current = currentTrack else { return }

        if isShuffleEnabled {
            var remaining = queue.filter { $0.id != current.id }
            remaining.shuffle()
            queue = [current] + remaining
            currentIndex = 0
        } else {
            let restored = originalQueue.isEmpty ? queue : originalQueue
            queue = restored
            currentIndex = restored.firstIndex(where: { $0.id == current.id }) ?? 0
        }
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying {
            player?.rate = rate
        }
        updateNowPlayingInfo()
    }

    // MARK: - Queue Management

    func playNext(_ track: Track) {
        if queue.isEmpty || currentTrack == nil {
            play(track: track, openPlayer: false)
            return
        }
        let insertIndex = min(currentIndex + 1, queue.count)
        queue.insert(track, at: insertIndex)
        if !originalQueue.contains(where: { $0.id == track.id }) {
            originalQueue.append(track)
        }
    }

    func addToQueue(_ track: Track) {
        if queue.isEmpty || currentTrack == nil {
            play(track: track, openPlayer: false)
            return
        }
        queue.append(track)
        if !originalQueue.contains(where: { $0.id == track.id }) {
            originalQueue.append(track)
        }
    }

    func jumpToQueueIndex(_ index: Int) {
        guard queue.indices.contains(index) else { return }
        currentIndex = index
        loadAndPlay(track: queue[index])
    }

    func removeFromQueue(at offsets: IndexSet) {
        guard let currentID = currentTrack?.id else { return }
        queue.remove(atOffsets: offsets)
        if let newIdx = queue.firstIndex(where: { $0.id == currentID }) {
            currentIndex = newIdx
        } else if queue.isEmpty {
            cleanupCurrentItem()
            currentTrack = nil
            isPlaying = false
            currentTime = 0
            duration = 0
            currentIndex = 0
        } else {
            currentIndex = min(currentIndex, queue.count - 1)
        }
    }

    func moveInQueue(from source: IndexSet, to destination: Int) {
        guard let currentID = currentTrack?.id else { return }
        queue.move(fromOffsets: source, toOffset: destination)
        if let newIdx = queue.firstIndex(where: { $0.id == currentID }) {
            currentIndex = newIdx
        }
    }

    func clearUpNext() {
        guard let current = currentTrack else {
            queue.removeAll()
            return
        }
        queue = [current]
        originalQueue = [current]
        currentIndex = 0
    }

    func pruneDeletedTracks(using store: LibraryStore) {
        let validIDs = Set(store.tracks.map(\.id))
        queue.removeAll { !validIDs.contains($0.id) }
        originalQueue.removeAll { !validIDs.contains($0.id) }

        if let current = currentTrack, !validIDs.contains(current.id) {
            cleanupCurrentItem()
            player = nil
            currentTrack = nil
            isPlaying = false
            currentTime = 0
            duration = 0
            currentIndex = 0
            UserDefaults.standard.removeObject(forKey: savedStateKey)
            updateNowPlayingInfo()
            WidgetBridge.save(
                track: nil,
                isPlaying: false,
                currentTime: 0,
                duration: 0,
                library: store
            )
        } else if let current = currentTrack, let newIdx = queue.firstIndex(where: { $0.id == current.id }) {
            currentIndex = newIdx
            savePlaybackState()
        }
    }

    // MARK: - Sleep Timer

    func setSleepTimer(_ option: SleepTimerOption) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerOption = option

        switch option {
        case .off, .endOfTrack:
            sleepTimerRemaining = nil
        case .minutes(let mins):
            sleepTimerRemaining = TimeInterval(mins * 60)
            sleepTimerTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let self else { break }
                    if let rem = self.sleepTimerRemaining {
                        if rem <= 1 {
                            self.sleepTimerRemaining = nil
                            self.sleepTimerOption = .off
                            self.pause()
                            break
                        } else {
                            self.sleepTimerRemaining = rem - 1
                        }
                    }
                }
            }
        }
    }

    // MARK: - Now Playing Info

    private func updateNowPlayingInfo() {
        #if os(iOS)
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: playbackRate,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: currentIndex,
            MPNowPlayingInfoPropertyPlaybackQueueCount: queue.count,
        ]

        if let image = ArtworkCache.shared.image(forKey: track.artworkCacheKey) {
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            info[MPMediaItemPropertyArtwork] = artwork
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #endif
    }
}
