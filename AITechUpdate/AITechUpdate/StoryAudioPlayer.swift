import Foundation
import SwiftUI
import AVFoundation
import Combine
import MediaPlayer

// MARK: - Story audio player (Read Aloud)
//
// Plays a story's narrated MP3: the article read in the channel's own
// Chip voice — the same voice that narrates the videos. The audio is
// NOT synthesized on the device and NOT synthesized per listener: it
// is generated once, when the story is published (the publish pipeline
// runs the same Chip TTS the videos use), hosted in the public
// "audio" storage bucket, and carried in the feed as the story's
// "audioUrl" (feed v4). This player just streams it.
//
// Behaviour rules (matching how the reader treats everything else):
//   - Play/pause from the reader toolbar or the bottom bar.
//   - Playback stops when the reader goes away (onDisappear calls
//     stop()), so audio never follows the user around the app.
//   - A failed or finished stream resets cleanly to the start, so the
//     button always offers a fresh play.
//   - While a story is loaded, the player publishes now-playing info
//     (title, elapsed time, duration) and answers the shared remote
//     commands (play / pause / skip ±15s / scrub). That is what puts
//     the narration on the Lock Screen and Control Centre — and in
//     CarPlay, whose Now Playing screen is driven by the same two
//     MediaPlayer services (see CarPlaySceneDelegate.swift).

@MainActor
final class StoryAudioPlayer: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    /// 0...1 across the story's audio; 0 until the duration is known.
    @Published private(set) var progress: Double = 0
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    /// The story this player is loaded with; nil when stopped. The
    /// reader shows the bottom bar only for its own story.
    @Published private(set) var loadedStoryID: String?

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    /// Title of the loaded story, for the now-playing info. Nil when
    /// the caller didn't supply one (the info falls back to a generic
    /// label, as it did before titles were passed).
    private var loadedStoryTitle: String?

    /// The player instance that most recently started playback. The
    /// remote commands are registered once per process (below) and
    /// routed to this instance: whichever surface — the phone reader
    /// or CarPlay — played last owns the Lock Screen / car controls.
    private static weak var activePlayer: StoryAudioPlayer?
    private static var remoteCommandsConfigured = false

    /// Toolbar entry point: starts this story's audio, or toggles
    /// play/pause if this story is already the loaded one.
    func toggle(storyID: String, url: URL, title: String? = nil) {
        if loadedStoryID == storyID, player != nil {
            togglePlayPause()
        } else {
            play(storyID: storyID, url: url, title: title)
        }
    }

    func play(storyID: String, url: URL, title: String? = nil) {
        teardownPlayer()
        loadedStoryID = storyID
        loadedStoryTitle = title
        Self.activePlayer = self
        Self.configureRemoteCommandsIfNeeded()
        isLoading = true
        isPlaying = false
        progress = 0
        currentTime = 0
        duration = 0

        // Spoken-word playback: audible with the ring/silent switch
        // off, and it pauses other audio rather than mixing.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        self.player = player

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    self.isLoading = false
                    let seconds = item.duration.seconds
                    if seconds.isFinite, seconds > 0 { self.duration = seconds }
                    self.updateNowPlayingInfo()
                case .failed:
                    self.stop()
                default:
                    break
                }
            }
        }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let seconds = time.seconds
                if seconds.isFinite { self.currentTime = seconds }
                if self.duration > 0 {
                    self.progress = min(max(self.currentTime / self.duration, 0), 1)
                }
                self.updateNowPlayingInfo()
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Finished: back to the start, ready to play again.
                self.player?.seek(to: .zero)
                self.isPlaying = false
                self.currentTime = 0
                self.progress = 0
                self.updateNowPlayingInfo()
            }
        }

        player.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    func togglePlayPause() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
        updateNowPlayingInfo()
    }

    /// Seeks within the loaded story (remote-command scrubbing and
    /// the ±15-second skips). Clamped to the story's bounds.
    func seek(to seconds: TimeInterval) {
        guard let player, duration > 0 else { return }
        let clamped = min(max(seconds, 0), duration)
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        currentTime = clamped
        progress = min(max(clamped / duration, 0), 1)
        updateNowPlayingInfo()
    }

    /// Full stop: tears the player down and forgets the story, so the
    /// reader's bottom bar disappears. Called by the bar's close
    /// button and by the reader's onDisappear.
    func stop() {
        teardownPlayer()
        loadedStoryID = nil
        loadedStoryTitle = nil
        isPlaying = false
        isLoading = false
        progress = 0
        currentTime = 0
        duration = 0
        if Self.activePlayer === self { Self.activePlayer = nil }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    // MARK: Now playing + remote commands (Lock Screen, Control Centre, CarPlay)
    //
    // CarPlay's Now Playing screen shows whatever MPNowPlayingInfoCenter
    // holds and sends its button presses to MPRemoteCommandCenter, so
    // supporting those two services here is what makes the narration a
    // first-class car citizen — no CarPlay-specific playback code.

    private func updateNowPlayingInfo() {
        guard loadedStoryID != nil else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [:]
        info[MPMediaItemPropertyTitle] = loadedStoryTitle ?? "AI Tech Update story"
        info[MPMediaItemPropertyArtist] = Channel.name
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Registers the shared remote commands once per process; every
    /// handler routes to `activePlayer` (whichever instance played
    /// most recently) and reports failure when nothing is loaded, so
    /// a stale surface can never start audio on its own.
    private static func configureRemoteCommandsIfNeeded() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { _ in
            guard let active = Self.activePlayer, active.loadedStoryID != nil else { return .commandFailed }
            if !active.isPlaying { active.togglePlayPause() }
            return .success
        }
        center.pauseCommand.addTarget { _ in
            guard let active = Self.activePlayer, active.loadedStoryID != nil else { return .commandFailed }
            if active.isPlaying { active.togglePlayPause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { _ in
            guard let active = Self.activePlayer, active.loadedStoryID != nil else { return .commandFailed }
            active.togglePlayPause()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { event in
            guard let active = Self.activePlayer, active.loadedStoryID != nil,
                  let positionEvent = event as? MPChangePlaybackPositionCommandEvent
            else { return .commandFailed }
            active.seek(to: positionEvent.positionTime)
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { event in
            guard let active = Self.activePlayer, active.loadedStoryID != nil,
                  let skipEvent = event as? MPSkipIntervalCommandEvent
            else { return .commandFailed }
            active.seek(to: active.currentTime + skipEvent.interval)
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { event in
            guard let active = Self.activePlayer, active.loadedStoryID != nil,
                  let skipEvent = event as? MPSkipIntervalCommandEvent
            else { return .commandFailed }
            active.seek(to: active.currentTime - skipEvent.interval)
            return .success
        }
    }

    private func teardownPlayer() {
        if let player, let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        player?.pause()
        player = nil
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
    }
}

// MARK: - Read Aloud bottom bar

/// The slim player bar docked above the tab bar while a story's audio
/// is loaded: play/pause, a progress track with elapsed/total times,
/// and a close button that stops playback. Shown by the article
/// reader in the same bottom safe-area slot the annotate bar uses.
struct ReadAloudBar: View {
    @ObservedObject var player: StoryAudioPlayer
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button {
                player.togglePlayPause()
            } label: {
                if player.isLoading {
                    ProgressView()
                        .frame(width: 28, height: 28)
                } else {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 28))
                }
            }
            .accessibilityLabel(L(player.isPlaying ? "Pause" : "Play"))

            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: player.progress)
                    .progressViewStyle(.linear)
                HStack {
                    Text(timeText(player.currentTime))
                    Spacer()
                    Text(timeText(player.duration))
                }
                .font(.caption2)
                .foregroundColor(.secondaryText)
            }

            Button {
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(.secondaryText)
            }
            .accessibilityLabel(L("Stop"))
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(Color.cardBackground)
    }

    private func timeText(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
