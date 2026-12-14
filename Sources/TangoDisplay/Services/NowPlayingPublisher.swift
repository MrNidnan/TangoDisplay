import AppKit
import MediaPlayer
import os
import TangoDisplayCore

/// Publishes the built-in player's current track to the system Now Playing session
/// (MPNowPlayingInfoCenter / MediaRemote), so Control Center, media keys and external
/// readers can see it. Only the built-in player plays audio itself;
/// external players (Music, Swinsian, Embrace, …) publish their own sessions.
///
/// macOS only lists an app as the Now Playing app while it handles remote commands,
/// so the publisher always registers play / pause / next / previous / seek handlers.
/// When `allowsControl` is false they stay registered (keeping the session visible)
/// but refuse every command, so media keys and Control Center can't touch playback.
@MainActor
final class NowPlayingPublisher {
    struct Commands {
        var play: @MainActor () -> Void
        var pause: @MainActor () -> Void
        var togglePlayPause: @MainActor () -> Void
        var next: @MainActor () -> Void
        var previous: @MainActor () -> Void
        var seek: @MainActor (Double) -> Void
    }

    private let center = MPNowPlayingInfoCenter.default()
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    private var publishedTrackID: String?
    private var artworkTask: Task<Void, Never>?
    // Read from remote-command handlers, which may run off the main thread.
    private let controlAllowed = OSAllocatedUnfairLock(initialState: false)

    var allowsControl: Bool {
        get { controlAllowed.withLock { $0 } }
        set { controlAllowed.withLock { $0 = newValue } }
    }

    var isActive: Bool { !commandTargets.isEmpty }

    func activate(_ commands: Commands) {
        guard !isActive else { return }
        let remote = MPRemoteCommandCenter.shared()
        let allowed = controlAllowed
        func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor () -> Void) {
            command.isEnabled = true
            // Handlers may arrive off the main thread; hop to it before touching the player.
            let target = command.addTarget { _ in
                guard allowed.withLock({ $0 }) else { return .commandFailed }
                Task { @MainActor in action() }
                return .success
            }
            commandTargets.append((command, target))
        }
        add(remote.playCommand, commands.play)
        add(remote.pauseCommand, commands.pause)
        add(remote.togglePlayPauseCommand, commands.togglePlayPause)
        add(remote.nextTrackCommand, commands.next)
        add(remote.previousTrackCommand, commands.previous)

        let seek = remote.changePlaybackPositionCommand
        seek.isEnabled = true
        let seekTarget = seek.addTarget { event in
            guard allowed.withLock({ $0 }),
                  let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in commands.seek(position) }
            return .success
        }
        commandTargets.append((seek, seekTarget))
    }

    func deactivate() {
        for (command, target) in commandTargets {
            command.removeTarget(target)
            command.isEnabled = false
        }
        commandTargets.removeAll()
        clear()
    }

    /// Publishes the track and playback position. `nil` clears the session.
    /// The system extrapolates elapsed time from the rate, so call this on state
    /// changes and seeks, not on every progress tick.
    func update(track: Track?, isPlaying: Bool, elapsed: Double, duration: Double,
                artwork: @escaping (Track) async -> NSImage?) {
        guard isActive else { return }
        guard let track, !track.title.isEmpty else {
            clear()
            return
        }

        var info = center.nowPlayingInfo ?? [:]
        if track.persistentID != publishedTrackID {
            artworkTask?.cancel()
            info = [:]
            publishedTrackID = track.persistentID
            artworkTask = Task { [weak self] in
                guard let image = await artwork(track), !Task.isCancelled,
                      let self, self.publishedTrackID == track.persistentID else { return }
                var current = self.center.nowPlayingInfo ?? [:]
                current[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                self.center.nowPlayingInfo = current
            }
        }
        info[MPMediaItemPropertyTitle] = track.title
        info[MPMediaItemPropertyArtist] = track.artist
        info[MPMediaItemPropertyGenre] = track.genre.isEmpty ? nil : track.genre
        info[MPMediaItemPropertyAlbumArtist] = track.albumArtist
        info[MPMediaItemPropertyComments] = track.comment
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        info[MPMediaItemPropertyPlaybackDuration] = duration.isFinite && duration > 0 ? duration : nil
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed.isFinite ? max(0, elapsed) : 0
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
    }

    private func clear() {
        artworkTask?.cancel()
        artworkTask = nil
        publishedTrackID = nil
        center.nowPlayingInfo = nil
        center.playbackState = .stopped
    }
}
