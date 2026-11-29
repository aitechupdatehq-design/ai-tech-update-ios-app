import SwiftUI

// MARK: - Search tab

/// One search box over everything in the app — videos and articles
/// together, matched on title — with results split into the two groups
/// the rest of the app uses. Tapping a result goes to the same player /
/// reader pages as everywhere else.
struct SearchView: View {
    @EnvironmentObject private var store: ContentStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("appLanguage") private var appLanguage = "system"
    /// Seeded by ContentView when a Siri search intent lands; applied to
    /// the local query once, then cleared.
    @AppStorage("siriSearchQuery") private var siriSearchQuery = ""
    @State private var query = ""

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var videoResults: [Video] {
        guard !trimmedQuery.isEmpty else { return [] }
        return store.videos.filter {
            $0.title.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private var articleResults: [Article] {
        guard !trimmedQuery.isEmpty else { return [] }
        return store.articles.filter {
            $0.title.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if trimmedQuery.isEmpty {
                        hintView
                    } else if videoResults.isEmpty && articleResults.isEmpty {
                        emptyView
                    } else {
                        if !videoResults.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeaderView(title: L("Videos"))
                                LazyVGrid(columns: cardColumns(for: sizeClass), spacing: 12) {
                                    ForEach(videoResults) { video in
                                        NavigationLink(value: video) {
                                            VideoCardView(video: video)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        if !articleResults.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeaderView(title: L("Latest Articles"))
                                LazyVGrid(columns: cardColumns(for: sizeClass), spacing: 12) {
                                    ForEach(articleResults) { article in
                                        NavigationLink(value: article) {
                                            ArticleCardView(article: article)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .background(BrandBackground())
            .navigationTitle(L("Search"))
            .searchable(text: $query, prompt: Text(L("Search videos and articles")))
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
        .padding(.top, 60)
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
        .padding(.top, 60)
    }
}
