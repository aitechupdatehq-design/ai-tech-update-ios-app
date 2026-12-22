import SwiftUI

// AI Tech Update — visionOS theatre window (3.2)
//
// The theatre's surface for YouTube stories. AVPlayer cannot play
// YouTube pages, and WKWebView is not supported inside an
// ImmersiveSpace — so while the immersive theatre space provides the
// dark room, the YouTube embed plays here, in a large dedicated window
// the viewer can position in front of the theatre screen. It reuses
// VisionVideoView, the exact embed (and referer arrangement) the story
// reader already uses, so playback behaves identically — just bigger.
//
// The window follows VisionTheatreStore: Previous / Next pressed inside
// the immersive space (or here) swaps the embed to the new story without
// anyone leaving the theatre.

enum VisionTheatreWindowScene {
    static let id = "VisionTheatreWindow"
}

struct VisionTheatreWindowView: View {
    @EnvironmentObject private var theatre: VisionTheatreStore
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Group {
            if let story = theatre.current {
                switch theatre.surface {
                case .youtubeWindow:
                    if let youtubeId = story.validYouTubeID {
                        VStack(spacing: 16) {
                            VisionVideoView(youtubeId: youtubeId)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                            footer(story: story)
                        }
                        .padding(24)
                    } else {
                        messageView(title: story.title,
                                    text: "This story's video can't be played here.")
                    }
                case .immersivePlayer:
                    messageView(title: story.title,
                                text: "Playing on the theatre screen. This window can be closed.")
                case .none:
                    messageView(title: "Theatre",
                                text: "Pick a video story to start the theatre.")
                }
            } else {
                messageView(title: "Theatre",
                            text: "Pick a video story to start the theatre.")
            }
        }
        .frame(minWidth: 960, minHeight: 620)
        .background(Brand.navy)
        .navigationTitle("Theatre")
    }

    private func footer(story: VisionFeedItem) -> some View {
        HStack(spacing: 20) {
            VisionLabelChip(text: story.honestyLabel)
            Text(story.title)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
            Spacer()
            Button {
                theatre.previous()
            } label: {
                Label("Previous", systemImage: "backward.fill")
            }
            .disabled(!theatre.canGoPrevious)
            Button {
                theatre.next()
            } label: {
                Label("Next", systemImage: "forward.fill")
            }
            .disabled(!theatre.canGoNext)
            Button("Close") {
                dismissWindow(id: VisionTheatreWindowScene.id)
            }
        }
    }

    private func messageView(title: String, text: String) -> some View {
        VStack(spacing: 14) {
            Text(title)
                .font(.largeTitle.weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text(text)
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
