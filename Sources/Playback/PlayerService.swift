// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.
// Playback: AVPlayer with background audio, lock screen / Control Center controls,
// a queue with shuffle and repeat, autoplay radio and a sleep timer.

import AVFoundation
import Foundation
import MediaPlayer
import UIKit

enum RepeatMode: String {
    case off, all, one

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var symbol: String { self == .one ? "repeat.1" : "repeat" }
}

@MainActor
final class PlayerService: ObservableObject {
    static let shared = PlayerService()

    @Published private(set) var queue: [Song] = []
    @Published private(set) var index: Int = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published var repeatMode: RepeatMode = .off
    @Published private(set) var shuffle = false
    @Published var errorMessage: String?
    @Published private(set) var streamDescription: String?
    @Published private(set) var sleepTimerEnd: Date?
    @Published var isPlayerPresented = false
    @Published private(set) var isLoadingRadio = false

    var current: Song? { queue.indices.contains(index) ? queue[index] : nil }
    var hasNext: Bool { index + 1 < queue.count || repeatMode == .all }
    var upNext: [Song] { index + 1 < queue.count ? Array(queue[(index + 1)...]) : [] }

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var bufferObservation: NSKeyValueObservation?
    private var rateObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var loadTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var retriedCurrent = false
    private var currentStream: StreamInfo?
    private var unshuffledQueue: [Song]?
    private var artwork: (id: String, art: MPMediaItemArtwork)?
    private var isScrubbing = false
    private var recordedPlay = false

    private var autoplayEnabled: Bool { UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true }
    private var quality: AudioQuality {
        AudioQuality(rawValue: UserDefaults.standard.string(forKey: "streamQuality") ?? "high") ?? .high
    }

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        configureAudioSession()
        configureRemoteCommands()
        observePlayer()
    }

    // MARK: Public controls

    func play(_ songs: [Song], startAt startIndex: Int = 0, shuffled: Bool = false) {
        guard !songs.isEmpty else { return }
        var list = songs
        var start = min(max(0, startIndex), songs.count - 1)
        unshuffledQueue = nil
        shuffle = false
        if shuffled {
            list.shuffle()
            unshuffledQueue = songs
            shuffle = true
            start = 0
        }
        queue = list
        index = start
        loadCurrent()
    }

    func play(_ song: Song) {
        startRadio(from: song)
    }

    /// Plays the song now and fills the queue with YouTube Music's radio for it.
    func startRadio(from song: Song) {
        queue = [song]
        index = 0
        unshuffledQueue = nil
        shuffle = false
        loadCurrent()
        Task { await extendWithRadio(seed: song, replacing: true) }
    }

    func togglePlayPause() {
        if current == nil { return }
        if isPlaying {
            player.pause()
        } else {
            if player.currentItem == nil {
                loadCurrent()
            } else {
                player.play()
            }
        }
    }

    func pause() { player.pause() }

    func resume() {
        if player.currentItem == nil { loadCurrent() } else { player.play() }
    }

    func next() {
        guard !queue.isEmpty else { return }
        if index + 1 < queue.count {
            index += 1
            loadCurrent()
        } else if repeatMode == .all {
            index = 0
            loadCurrent()
        } else if autoplayEnabled, let seed = current {
            Task {
                await extendWithRadio(seed: seed, replacing: false)
                if index + 1 < queue.count {
                    index += 1
                    loadCurrent()
                }
            }
        } else {
            player.pause()
            seek(to: 0)
        }
    }

    func previous() {
        if currentTime > 4 || index == 0 {
            seek(to: 0)
            return
        }
        index -= 1
        loadCurrent()
    }

    func jump(to position: Int) {
        guard queue.indices.contains(position) else { return }
        index = position
        loadCurrent()
    }

    func seek(to seconds: Double) {
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        currentTime = max(0, seconds)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.updateNowPlaying() }
        }
    }

    func beginScrubbing() { isScrubbing = true }

    func endScrubbing(at seconds: Double) {
        seek(to: seconds)
        isScrubbing = false
    }

    func playNext(_ song: Song) {
        if queue.isEmpty {
            play([song])
            return
        }
        let insertAt = min(index + 1, queue.count)
        queue.insert(song, at: insertAt)
    }

    func addToQueue(_ songs: [Song]) {
        if queue.isEmpty {
            play(songs)
            return
        }
        queue.append(contentsOf: songs)
    }

    func removeFromQueue(at offsets: IndexSet) {
        // Offsets refer to the upNext list.
        let absolute = IndexSet(offsets.map { $0 + index + 1 })
        queue.remove(atOffsets: absolute)
    }

    func moveInQueue(from source: IndexSet, to destination: Int) {
        let base = index + 1
        var upcoming = upNext
        upcoming.move(fromOffsets: source, toOffset: destination)
        queue.replaceSubrange(base..., with: upcoming)
    }

    func clearUpNext() {
        if index + 1 < queue.count { queue.removeSubrange((index + 1)...) }
    }

    func toggleShuffle() {
        guard let current else { return }
        if shuffle {
            if let original = unshuffledQueue {
                queue = original
                index = original.firstIndex(of: current) ?? 0
            }
            unshuffledQueue = nil
            shuffle = false
        } else {
            unshuffledQueue = queue
            var rest = queue
            rest.remove(at: index)
            rest.shuffle()
            queue = [current] + rest
            index = 0
            shuffle = true
        }
    }

    func cycleRepeat() { repeatMode = repeatMode.next }

    func stop() {
        loadTask?.cancel()
        player.replaceCurrentItem(with: nil)
        queue = []
        index = 0
        currentTime = 0
        duration = 0
        isPlayerPresented = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: Sleep timer

    func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        guard let minutes, minutes > 0 else {
            sleepTimerEnd = nil
            return
        }
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepTimerEnd = end
        sleepTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.player.pause()
            self?.sleepTimerEnd = nil
        }
    }

    // MARK: Loading

    private func loadCurrent() {
        guard let song = current else { return }
        loadTask?.cancel()
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentTime = 0
        duration = Double(song.duration ?? 0)
        isBuffering = true
        errorMessage = nil
        streamDescription = nil
        retriedCurrent = false
        recordedPlay = false
        updateNowPlaying()

        loadTask = Task { [weak self] in
            await self?.startPlayback(of: song)
        }
        if autoplayEnabled, index >= queue.count - 2 {
            Task { await extendWithRadio(seed: song, replacing: false) }
        }
    }

    private func startPlayback(of song: Song) async {
        let asset: AVURLAsset
        if let local = LibraryStore.shared.localFile(for: song.id) {
            asset = AVURLAsset(url: local)
            currentStream = nil
            streamDescription = "Descargada • sin conexión"
        } else {
            do {
                let stream = try await StreamResolver.shared.resolve(song.id, quality: quality)
                guard !Task.isCancelled, current?.id == song.id else { return }
                currentStream = stream
                let kbps = stream.bitrate > 0 ? " • \(stream.bitrate / 1000) kbps" : ""
                let codec = stream.isHLS ? "HLS" : (stream.mimeType.contains("audio/mp4") ? "AAC" : "MP4")
                streamDescription = "\(codec)\(kbps) • \(stream.clientName)"
                asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": stream.userAgent]])
            } catch {
                guard !Task.isCancelled, current?.id == song.id else { return }
                fail(error.localizedDescription)
                return
            }
        }
        guard !Task.isCancelled, current?.id == song.id else { return }
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 30
        observe(item)
        player.replaceCurrentItem(with: item)
        player.play()
        prefetchNext()
    }

    private func prefetchNext() {
        guard index + 1 < queue.count else { return }
        let nextSong = queue[index + 1]
        guard LibraryStore.shared.localFile(for: nextSong.id) == nil else { return }
        let quality = self.quality
        Task.detached(priority: .utility) {
            _ = try? await StreamResolver.shared.resolve(nextSong.id, quality: quality)
        }
    }

    private func fail(_ message: String) {
        isBuffering = false
        errorMessage = message
        // Skip broken songs automatically after a moment, like the Android app.
        let failedId = current?.id
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self, self.current?.id == failedId, self.index + 1 < self.queue.count else { return }
            self.next()
        }
    }

    private func observe(_ item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            let errorText = item.error?.localizedDescription
            Task { @MainActor in self?.handleStatus(status, errorText: errorText) }
        }
        bufferObservation = item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] item, _ in
            let likely = item.isPlaybackLikelyToKeepUp
            Task { @MainActor in
                guard let self else { return }
                if likely { self.isBuffering = false }
            }
        }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handleEnded() }
        }
    }

    private func handleStatus(_ status: AVPlayerItem.Status, errorText: String?) {
        switch status {
        case .readyToPlay:
            isBuffering = false
            if let seconds = player.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 {
                duration = seconds
            }
            updateNowPlaying()
        case .failed:
            guard let song = current else { return }
            if !retriedCurrent, let stream = currentStream {
                // The CDN refused this client's URL: try the next client once.
                retriedCurrent = true
                let failedClient = stream.clientName
                loadTask = Task { [weak self] in
                    await StreamResolver.shared.invalidate(song.id, failedClient: failedClient)
                    await self?.startPlayback(of: song)
                }
            } else {
                fail(errorText ?? "No se pudo reproducir esta canción.")
            }
        default:
            break
        }
    }

    private func handleEnded() {
        if repeatMode == .one {
            seek(to: 0)
            player.play()
            return
        }
        next()
    }

    private func observePlayer() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor in
                guard let self, !self.isScrubbing, seconds.isFinite else { return }
                self.currentTime = seconds
                if !self.recordedPlay, seconds > 10, let song = self.current {
                    self.recordedPlay = true
                    LibraryStore.shared.recordPlay(song)
                }
            }
        }
        rateObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = status != .paused
                if status == .waitingToPlayAtSpecifiedRate { self.isBuffering = true }
                if status == .playing { self.isBuffering = false }
                self.updateNowPlaying()
            }
        }
    }

    // MARK: Radio

    private func extendWithRadio(seed: Song, replacing: Bool) async {
        guard !isLoadingRadio else { return }
        isLoadingRadio = true
        defer { isLoadingRadio = false }
        guard let radio = try? await InnerTube.shared.radio(for: seed.id) else { return }
        let existing = Set(queue.map(\.id))
        let fresh = radio.songs.filter { !existing.contains($0.id) }
        guard !fresh.isEmpty else { return }
        if replacing, queue.count == 1, queue.first?.id == seed.id {
            queue.append(contentsOf: fresh)
        } else {
            queue.append(contentsOf: fresh)
        }
        if shuffle { unshuffledQueue?.append(contentsOf: fresh) }
        if index + 1 < queue.count { prefetchNext() }
    }

    // MARK: System integration

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        try? session.setActive(true)
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            let type = (info?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = (info?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init)
            Task { @MainActor in
                guard let self else { return }
                if type == .ended, options?.contains(.shouldResume) == true {
                    self.player.play()
                }
            }
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: session, queue: .main
        ) { [weak self] notification in
            let reason = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap(AVAudioSession.RouteChangeReason.init)
            Task { @MainActor in
                // Pause when headphones are unplugged.
                if reason == .oldDeviceUnavailable { self?.player.pause() }
            }
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }
        center.likeCommand.isEnabled = true
        center.likeCommand.localizedTitle = "Me gusta"
        center.likeCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let song = self?.current else { return }
                LibraryStore.shared.toggleLike(song)
            }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let song = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artistNames,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let album = song.album?.name { info[MPMediaItemPropertyAlbumTitle] = album }
        if let artwork, artwork.id == song.id {
            info[MPMediaItemPropertyArtwork] = artwork.art
        } else {
            loadArtwork(for: song)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Built outside the main actor: MediaPlayer calls the handler on a background queue.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func loadArtwork(for song: Song) {
        guard let url = upscaledThumbnail(song.thumbnail, size: 600) else { return }
        Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { return }
            let art = Self.makeArtwork(image)
            guard let self, self.current?.id == song.id else { return }
            self.artwork = (song.id, art)
            self.updateNowPlaying()
        }
    }
}
