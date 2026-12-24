import SwiftUI

// MARK: - Search tab

/// One search box over everything in the app — videos and articles
/// together, matched on title — with results split into the two groups
/// the rest of the app uses. Tapping a result goes to the same player /
/// reader pages as everywhere else.
struct SearchView: View {
    @EnvironmentObject private var store: ContentStore
    // 3.3: search runs over the archive as this viewer may see it —
    // free installs search the recent stories; Plus searches all of
    // it (scope item 9). Early-access and mute/order rules apply too.
    @EnvironmentObject private var membership: MembershipStore
    @EnvironmentObject private var remoteConfig: RemoteConfig
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("appLanguage") private var appLanguage = "system"
    @AppStorage(PlusFeed.mutedTopicsKey) private var mutedTopicsCSV = ""
    @AppStorage(PlusFeed.orderKey) private var feedOrder = "newest"
    /// Seeded by ContentView when a Siri search intent lands; applied to
    /// the local query once, then cleared.
    @AppStorage("siriSearchQuery") private var siriSearchQuery = ""
    @State private var query = ""
    @FocusState private var isSearchFieldFocused: Bool

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var presentedVideos: [Video] {
        PlusFeed.videos(store.videos,
                        isSupporter: membership.isSupporter,
                        earlyAccessEnabled: remoteConfig.plusEarlyAccessEnabled,
                        archiveLimit: remoteConfig.plusFreeArchiveLimit,
                        mutedTopicsCSV: mutedTopicsCSV,
                        order: feedOrder)
    }

    private var presentedArticles: [Article] {
        PlusFeed.articles(store.articles,
                          isSupporter: membership.isSupporter,
                          earlyAccessEnabled: remoteConfig.plusEarlyAccessEnabled,
                          archiveLimit: remoteConfig.plusFreeArchiveLimit,
                          mutedTopicsCSV: mutedTopicsCSV,
                          order: feedOrder)
    }

    private var videoResults: [Video] {
        guard !trimmedQuery.isEmpty else { return [] }
        return presentedVideos.filter {
            $0.title.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private var articleResults: [Article] {
        guard !trimmedQuery.isEmpty else { return [] }
        return presentedArticles.filter {
            $0.title.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 10) {
                        searchField
                        if isSearchFieldFocused || !query.isEmpty {
                            Button(L("Cancel")) {
                                query = ""
                                isSearchFieldFocused = false
                            }
                            .foregroundColor(Color.accentText)
                        }
                    }
                    if trimmedQuery.isEmpty {
                        hintView
                            .transition(.opacity)
                    } else if videoResults.isEmpty && articleResults.isEmpty {
                        emptyView
                            .transition(.opacity)
                    } else {
                        if !videoResults.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeaderView(title: L("Videos"))
                                LazyVGrid(columns: cardColumns(for: sizeClass), spacing: 12) {
                                    ForEach(videoResults) { video in
                                        NavigationLink(value: video) {
                                            VideoCardView(video: video)
                                        }
                                        .buttonStyle(PressableCardButtonStyle())
                                        .simultaneousGesture(TapGesture().onEnded { isSearchFieldFocused = false })
                                    }
                                }
                            }
                            .transition(.opacity)
                        }
                        if !articleResults.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeaderView(title: L("Latest Articles"))
                                LazyVGrid(columns: cardColumns(for: sizeClass), spacing: 12) {
                                    ForEach(articleResults) { article in
                                        NavigationLink(value: article) {
                                            ArticleCardView(article: article)
                                        }
                                        .buttonStyle(PressableCardButtonStyle())
                                        .simultaneousGesture(TapGesture().onEnded { isSearchFieldFocused = false })
                                    }
                                }
                            }
                            .transition(.opacity)
                        }
                    }
                }
                .padding()
                .animation(.easeInOut(duration: 0.25), value: contentKey)
            }
            .background(BrandBackground())
            .navigationTitle(L("Search"))
            .onAppear { applySiriQuery() }
            .onChange(of: siriSearchQuery) { _, _ in applySiriQuery() }
            .navigationDestination(for: Video.self) { video in
                VideoDetailView(video: video)
            }
            .navigationDestination(for: Article.self) { article in
                ArticleReaderView(article: article)
            }
        }
    }

    /// Identifies what the results area is showing — the hint, the
    /// no-results message, or the current result set (by result IDs) —
    /// so the content cross-fades smoothly as the user types, instead of
    /// snapping between states on every keystroke.
    private var contentKey: String {
        if trimmedQuery.isEmpty { return "hint" }
        if videoResults.isEmpty && articleResults.isEmpty { return "empty" }
        let videos = videoResults.map(\.id).joined(separator: ",")
        let articles = articleResults.map(\.id).joined(separator: ",")
        return "results:\(videos)|\(articles)"
    }

    /// The search box: a permanent, high-visibility field pinned at the
    /// top of the tab — the old .searchable field hid in the navigation
    /// bar and was easy to miss. It is bound to the same `query` the
    /// results are computed from, so results update live on every
    /// keystroke: no return key to press, no debounce, no submit step.
    /// Styling follows the app's card language: card-surface fill,
    /// rounded corners, generous padding — with the lime accent (the
    /// adaptive `accentText`, so it stays readable in light mode too)
    /// on the icon and the border.
    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.body)
                .fontWeight(.semibold)
                .foregroundColor(Color.accentText)
            TextField(L("Search videos and articles"), text: $query)
                .font(.body)
                .foregroundColor(.primaryText)
                .focused($isSearchFieldFocused)
                .onSubmit { isSearchFieldFocused = false }
            if !query.isEmpty {
                Button {
                    query = ""
                    isSearchFieldFocused = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundColor(.secondaryText)
                }
                .accessibilityLabel(L("Clear search"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(Color.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.accentText, lineWidth: 1.5)
        )
    }

    /// Moves a Siri-seeded query into the search field. Runs on appear
    /// (tab created after the seed was set) and on change (tab already
    /// alive when the seed lands); the seed is cleared either way so it
    /// is applied exactly once.
    private func applySiriQuery() {
        let seeded = siriSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !seeded.isEmpty else { return }
        query = seeded
        siriSearchQuery = ""
    }

    private var hintView: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.largeTitle)
                .foregroundColor(Color.accentText)
            Text(L("Type to search every video and article on the channel."))
                .font(.subheadline)
                .foregroundColor(.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 32)
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.largeTitle)
                .foregroundColor(.secondaryText)
            Text(L("No results"))
                .font(.headline)
                .foregroundColor(.primaryText)
            Text(L("Try a different search or category."))
                .font(.subheadline)
                .foregroundColor(.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 32)
    }
}
