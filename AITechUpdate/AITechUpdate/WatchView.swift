import SwiftUI

// MARK: - Watch tab

/// Browse every video on the channel. Unfiltered, Shorts get their own
/// vertical rail up top and long-form videos list below; searching or
/// picking a category switches to a single results list.
struct WatchView: View {
    @EnvironmentObject private var store: ContentStore
    @EnvironmentObject private var bookmarks: BookmarksStore
    // 3.3: the Plus feed rules (early access, archive cap, mute/order)
    // — Watch browses the whole video library, so the archive cap
    // applies here like it does in Read and Search.
    @EnvironmentObject private var membership: MembershipStore
    @EnvironmentObject private var remoteConfig: RemoteConfig
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("appLanguage") private var appLanguage = "system"
    // Observed so a change in Settings re-shapes the list on return.
    @AppStorage(PlusFeed.mutedTopicsKey) private var mutedTopicsCSV = ""
    @AppStorage(PlusFeed.orderKey) private var feedOrder = "newest"
    /// Set by ContentView when a Siri "play latest video" intent lands;
    /// consumed once here to push that video's detail page.
    @AppStorage("siriPlayVideoID") private var siriPlayVideoID = ""
    @State private var query = ""
    @State private var selected: Category?
    @State private var savedOnly = false
    @State private var path = NavigationPath()

    private var isFiltering: Bool {
        !query.isEmpty || selected != nil || savedOnly
    }

    private var presentedVideos: [Video] {
        PlusFeed.videos(store.videos,
                        isSupporter: membership.isSupporter,
                        earlyAccessEnabled: remoteConfig.plusEarlyAccessEnabled,
                        archiveLimit: remoteConfig.plusFreeArchiveLimit,
                        mutedTopicsCSV: mutedTopicsCSV,
                        order: feedOrder)
    }

    private var filtered: [Video] {
        presentedVideos.filter { video in
            let matchesQuery = query.isEmpty
                || video.title.localizedCaseInsensitiveContains(query)
            let matchesCategory = selected.map { video.categories.contains($0) } ?? true
            let matchesSaved = !savedOnly || bookmarks.isVideoSaved(video.id)
            return matchesQuery && matchesCategory && matchesSaved
        }
    }

    private var shorts: [Video] { presentedVideos.filter(\.isShort) }
    private var longForm: [Video] { presentedVideos.filter { !$0.isShort } }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    categoryChips
                    if isFiltering {
                        resultsSection(filtered)
                    } else {
                        if !shorts.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeaderView(title: L("Shorts"), subtitle: L("Quick vertical videos, under a minute"))
                                ShortsRailView(videos: shorts)
                            }
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeaderView(title: L("Videos"), subtitle: L("Full-length videos from the channel"))
                            resultsSection(longForm)
                        }
                    }
                }
                .padding()
                .animation(.easeInOut(duration: 0.25), value: selected)
                .animation(.easeInOut(duration: 0.25), value: savedOnly)
            }
            .background(BrandBackground())
            .refreshable { await store.refresh() }
            .navigationTitle(L("Watch"))
            .onAppear { consumeSiriVideo() }
            .onChange(of: siriPlayVideoID) { _, _ in consumeSiriVideo() }
            .navigationDestination(for: Video.self) { video in
                VideoDetailView(video: video)
            }
            .navigationDestination(for: Article.self) { article in
                ArticleReaderView(article: article)
            }
            .searchable(text: $query, prompt: "Search videos")
        }
    }

    /// Pushes the Siri-requested video's detail page. The seed is
    /// cleared first so it fires once; if the video isn't in the store
    /// yet (bundled data showing, feed still loading), one refresh is
    /// awaited and the lookup retried — after that the tab simply stays
    /// on the video list, newest first.
    private func consumeSiriVideo() {
        let id = siriPlayVideoID
        guard !id.isEmpty else { return }
        siriPlayVideoID = ""
        if showVideo(id: id) { return }
        Task {
            await store.refresh()
            _ = showVideo(id: id)
        }
    }

    @discardableResult
    private func showVideo(id: String) -> Bool {
        guard let video = store.videos.first(where: { $0.id == id }) else { return false }
        var newPath = NavigationPath()
        newPath.append(video)
        path = newPath
        return true
    }

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                CategoryChip(title: L("All"), isSelected: selected == nil) {
                    selected = nil
                }
                CategoryChip(title: L("Saved"), isSelected: savedOnly) {
                    savedOnly.toggle()
                }
                ForEach(Category.allCases) { category in
                    CategoryChip(title: L(category.rawValue), isSelected: selected == category) {
                        selected = (selected == category) ? nil : category
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private func resultsSection(_ videos: [Video]) -> some View {
        if videos.isEmpty {
            // 3.1 tweak 6: the branded empty state.
            BrandEmptyStateView(
                title: L("No Videos Found"),
                message: L("Try a different search or category."))
        } else {
            LazyVGrid(columns: cardColumns(for: sizeClass), spacing: 12) {
                ForEach(videos) { video in
                    NavigationLink(value: video) {
                        VideoCardView(video: video)
                    }
                    .buttonStyle(PressableCardButtonStyle())
                }
            }
        }
    }
}

// MARK: - Category chip (shared with Read and Home)

struct CategoryChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .fontWeight(isSelected ? .bold : .regular)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundColor(isSelected ? Color.brandNavy : Color.primaryText)
                .modifier(ChipStyle(isSelected: isSelected))
        }
        .animation(.easeInOut(duration: 0.2), value: isSelected)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Video cards (shared with Home)

/// Horizontal card used in video lists: thumbnail, title, date, duration,
/// and category labels, on the shared card surface.
struct VideoCardView: View {
    @EnvironmentObject private var store: ContentStore
    @EnvironmentObject private var bookmarks: BookmarksStore
    let video: Video

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // 3.1: thumbnails come through the offline image cache —
            // a saved story keeps its picture with no connection, and
            // a failed load shows the navy brand placeholder (tweaks
            // 7 + 9). The "New" dot rides on the thumbnail (tweak 3).
            ZStack(alignment: .topTrailing) {
                CachedThumbnailView(url: video.thumbnailImageURL)
                    .frame(width: 128, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                if store.isNewStory(video.id) {
                    NewStoryDot()
                        .padding(6)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.primaryText)
                    .lineLimit(3)
                HStack(spacing: 6) {
                    Text(video.publishedAt)
                    if video.durationSeconds > 0 {
                        Text("·")
                        Text(video.durationText)
                    }
                    if video.isShort {
                        Text("·")
                        Text(L("Short"))
                            .foregroundColor(Color.reportedText)
                    }
                }
                .font(.caption)
                .foregroundColor(.secondaryText)
                Text(video.categories.map { L($0.rawValue) }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundColor(Color.accentText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .cardStyle()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(video.accessibilitySummary + (store.isNewStory(video.id) ? ". New story" : ""))
        // 3.1 tweak 4: bookmark joins Share in the long-press menu.
        .contextMenu {
            Button {
                bookmarks.toggleVideo(video.id)
            } label: {
                Label(L(bookmarks.isVideoSaved(video.id) ? "Remove Bookmark" : "Bookmark"),
                      systemImage: bookmarks.isVideoSaved(video.id) ? "bookmark.fill" : "bookmark")
            }
            ShareLink(item: video.watchURL, subject: Text(video.title),
                      message: Text("\(video.title) — via AI Tech Update")) {
                Label(L("Share"), systemImage: "square.and.arrow.up")
            }
        }
    }
}

/// Vertical card for Shorts: a tall 9:16 thumbnail with the title
/// underneath, sized for a horizontal rail.
struct ShortCardView: View {
    @EnvironmentObject private var store: ContentStore
    @EnvironmentObject private var bookmarks: BookmarksStore
    let video: Video

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                CachedThumbnailView(url: video.thumbnailImageURL)
                    .frame(width: 104, height: 185)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                if store.isNewStory(video.id) {
                    NewStoryDot()
                        .padding(6)
                }
            }
            .accessibilityHidden(true)
            Text(video.title)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(.primaryText)
                .lineLimit(3)
                .frame(width: 104, alignment: .leading)
            if video.durationSeconds > 0 {
                Text(video.durationText)
                    .font(.caption2)
                    .foregroundColor(.secondaryText)
            }
        }
        .padding(8)
        .cardStyle()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(video.accessibilitySummary + (store.isNewStory(video.id) ? ". New story" : ""))
        .contextMenu {
            Button {
                bookmarks.toggleVideo(video.id)
            } label: {
                Label(L(bookmarks.isVideoSaved(video.id) ? "Remove Bookmark" : "Bookmark"),
                      systemImage: bookmarks.isVideoSaved(video.id) ? "bookmark.fill" : "bookmark")
            }
            ShareLink(item: video.watchURL, subject: Text(video.title),
                      message: Text("\(video.title) — via AI Tech Update")) {
                Label(L("Share"), systemImage: "square.and.arrow.up")
            }
        }
    }
}

/// Horizontal rail of Short cards, used on Home and Watch.
struct ShortsRailView: View {
    let videos: [Video]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(videos) { video in
                    NavigationLink(value: video) {
                        ShortCardView(video: video)
                    }
                    .buttonStyle(PressableCardButtonStyle())
                }
            }
            .padding(.vertical, 4)
        }
    }
}
