import SwiftUI
import AVKit
import Foundation

// AI Tech Update — visionOS theatre mode (3.2)
//
// A full-space immersive theatre for video stories. Design rules from the
// locked scope (~/workspace/ai-tech-update-vision/build-next/SCOPE.md):
//   * Gentle, user-led motion only — the screen never moves; the only
//     animation is slow opacity fades. Nothing flies at the viewer.
//   * No camera-feed access (not available to App Store apps); the space
//     uses a progressive immersion style, so the real room stays visible
//     at the edges and the theatre darkens toward the screen.
//   * The story list (main window) stays open alongside the space, and
//     Previous / Next controls inside the space move through the feed's
//     video stories without leaving it.
//
// Playback reality (see INTEGRATION.md for the full note):
//   * AVPlayer can only play a direct media file (MP4 / HLS). When a feed
//     story carries a `videoUrl`, the theatre screen plays it natively
//     with VideoPlayer.
//   * The feed's videos are YouTube, and AVPlayer cannot play YouTube
//     pages. For those stories the screen in the space shows the story
//     artwork and the video itself plays in the theatre window
//     (VisionTheatreWindow.swift), which hosts the same WKWebView embed
//     the app already uses — WKWebView is not supported inside an
//     ImmersiveSpace, so the window is the in-theatre surface for
//     YouTube. The dark room + big window is the YouTube theatre
//     experience; the in-space player is the direct-media experience.

// MARK: - Scene identifiers

enum VisionTheatreSpace {
    static let id = "VisionTheatre"
}

// MARK: - Session state

@MainActor
final class VisionTheatreStore: ObservableObject {
    /// The story currently on the theatre screen / in the theatre window.
    @Published private(set) var current: VisionFeedItem?
    /// Every theatre-capable story from the feed, in feed order.
    @Published private(set) var playlist: [VisionFeedItem] = []
    /// True while the immersive space is open.
    @Published var isSpaceOpen = false

    /// Where the current story's video actually plays.
    enum Surface {
        case immersivePlayer   // direct media URL — VideoPlayer in the space
        case youtubeWindow     // YouTube — embed in the theatre window
        case none
    }

    var surface: Surface {
        guard let current else { return .none }
        if current.directMediaURL != nil { return .immersivePlayer }
        if current.validYouTubeID != nil { return .youtubeWindow }
        return .none
    }

    var canGoNext: Bool {
        guard let current, let idx = playlist.firstIndex(of: current) else { return false }
        return idx < playlist.count - 1
    }

    var canGoPrevious: Bool {
        guard let current, let idx = playlist.firstIndex(of: current) else { return false }
        return idx > 0
    }

    /// Stage a story (and the playlist around it) before opening the space.
    func stage(story: VisionFeedItem, among stories: [VisionFeedItem]) {
        playlist = stories.filter { $0.hasTheatreContent }
        current = story
    }

    func next() {
        guard let current, let idx = playlist.firstIndex(of: current),
              idx < playlist.count - 1 else { return }
        self.current = playlist[idx + 1]
    }

    func previous() {
        guard let current, let idx = playlist.firstIndex(of: current),
              idx > 0 else { return }
        self.current = playlist[idx - 1]
    }

    func clear() {
        current = nil
        playlist = []
        isSpaceOpen = false
    }
}

// VisionFeedItem is Decodable + Identifiable in VisionApp.swift; the
// theatre playlist lookup needs Equatable-by-id.
extension VisionFeedItem: Equatable {
    static func == (lhs: VisionFeedItem, rhs: VisionFeedItem) -> Bool { lhs.id == rhs.id }
}

// MARK: - Direct-media player

/// Owns the AVPlayer for the in-space screen. Swapping stories fades the
/// screen out, replaces the item, and fades back in — no motion, just a
/// gentle crossfade (handled by the view observing `screenOpacity`).
@MainActor
final class VisionTheatrePlayer: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var screenOpacity: Double = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var hasEnded = false

    private var endObserver: NSObjectProtocol?
    private var currentURL: URL?

    func load(url: URL, autoplay: Bool = true) {
        guard url != currentURL else { return }
        currentURL = url
        hasEnded = false
        screenOpacity = 0
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.hasEnded = true
                self?.isPlaying = false
            }
        }
        // Fade in once the item starts rendering frames; a short delay is
        // the simple, robust approximation and keeps the fade gentle even
        // on a slow first frame.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard self.currentURL == url else { return }
            withAnimation(.easeInOut(duration: 0.6)) { self.screenOpacity = 1 }
            if autoplay { self.play() }
        }
    }

    func play() {
        if hasEnded {
            player.seek(to: .zero)
            hasEnded = false
        }
        player.play()
        isPlaying = true
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentURL = nil
        isPlaying = false
        screenOpacity = 0
    }
}

// MARK: - Immersive theatre space

struct VisionTheatreView: View {
    @EnvironmentObject private var theatre: VisionTheatreStore
    @StateObject private var controller = VisionTheatrePlayer()
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        ZStack {
            // The room: a near-black navy backdrop, larger than the
            // screen, so the space reads as a dark theatre while the
            // progressive immersion style keeps the real room at the
            // edges. Static — it never moves.
            RoundedRectangle(cornerRadius: 48)
                .fill(
                    LinearGradient(
                        colors: [Brand.navy, .black],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .frame(width: 2800, height: 1750)

            VStack(spacing: 44) {
                screen
                    .frame(width: 1920, height: 1080)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24)
                            .stroke(Brand.lime.opacity(0.25), lineWidth: 2)
                    )

                controlBar
            }
        }
        .onAppear {
            theatre.isSpaceOpen = true
            syncPlayer()
        }
        .onDisappear {
            controller.stop()
            theatre.isSpaceOpen = false
        }
        .onChange(of: theatre.current?.id) { _, _ in
            syncPlayer()
        }
        .onChange(of: controller.hasEnded) { _, ended in
            // Auto-advance to the next video story after a short pause,
            // unless the viewer replays or switches first.
            guard ended, theatre.canGoNext else { return }
            Task {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if controller.hasEnded { theatre.next() }
            }
        }
    }

    // The screen itself: a real VideoPlayer for direct media; for
    // YouTube stories, the story artwork + a pointer to the theatre
    // window (the embed cannot live inside an immersive space).
    @ViewBuilder
    private var screen: some View {
        switch theatre.surface {
        case .immersivePlayer:
            VideoPlayer(player: controller.player)
                .opacity(controller.screenOpacity)
        case .youtubeWindow:
            youtubeScreen
        case .none:
            Color.black
        }
    }

    private var youtubeScreen: some View {
        ZStack {
            Color.black
            if let story = theatre.current {
                if let image = story.imageURL {
                    AsyncImage(url: image) { phase in
                        if let img = phase.image {
                            img.resizable().scaledToFill()
                        } else {
                            Color.black
                        }
                    }
                    .opacity(0.55)
                }
                VStack(spacing: 20) {
                    VisionLabelChip(text: story.honestyLabel)
                    Text(story.title)
                        .font(.system(size: 64, weight: .bold))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.horizontal, 120)
                    Text("Playing in the theatre window")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Button("Show Video Window") {
                        openWindow(id: VisionTheatreWindowScene.id)
                    }
                    .font(.system(size: 30, weight: .semibold))
                }
            }
        }
    }

    private var controlBar: some View {
        HStack(spacing: 28) {
            Button {
                theatre.previous()
            } label: {
                Label("Previous", systemImage: "backward.fill")
            }
            .disabled(!theatre.canGoPrevious)

            if theatre.surface == .immersivePlayer {
                Button {
                    controller.togglePlayPause()
                } label: {
                    Label(
                        controller.hasEnded ? "Replay" : (controller.isPlaying ? "Pause" : "Play"),
                        systemImage: controller.hasEnded ? "arrow.counterclockwise" : (controller.isPlaying ? "pause.fill" : "play.fill")
                    )
                }
            }

            Button {
                theatre.next()
            } label: {
                Label("Next", systemImage: "forward.fill")
            }
            .disabled(!theatre.canGoNext)

            Divider().frame(height: 36)

            Button(role: .destructive) {
                Task {
                    if theatre.surface == .youtubeWindow {
                        dismissWindow(id: VisionTheatreWindowScene.id)
                    }
                    await dismissImmersiveSpace()
                    theatre.clear()
                }
            } label: {
                Label("Leave Theatre", systemImage: "xmark")
            }
        }
        .font(.system(size: 30, weight: .semibold))
        .padding(.horizontal, 36)
        .padding(.vertical, 22)
        .background(.regularMaterial, in: Capsule())
    }

    /// Keep the AVPlayer in step with the staged story: load direct
    /// media, stop for anything else. When a direct story ends, advance
    /// to the next video story after a short pause — the same gentle
    /// hand-off as tapping Next.
    private func syncPlayer() {
        if let url = theatre.current?.directMediaURL {
            controller.load(url: url)
        } else {
            controller.stop()
        }
    }
}
