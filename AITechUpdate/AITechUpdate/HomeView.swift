import SwiftUI

// MARK: - Home tab

/// The app's front page: brand header, a Recent section with filter chips
/// (All / Apple / AI / Rumours / Shorts) that filter in place — mirroring
/// the website — then the Shorts rail and the latest articles.
struct HomeView: View {
    @EnvironmentObject private var store: ContentStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("appLanguage") private var appLanguage = "system"
    @State private var recentFilter: RecentFilter = .all

    private var recentVideos: [Video] {
        Array(store.videos.filter { recentFilter.matches($0) }.prefix(8))
    }

    private var shorts: [Video] {
        store.videos.filter(\.isShort)
    }

    private var latestArticles: [Article] {
        Array(store.articles.prefix(4))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    BrandHeaderView()

                    // Recent, with in-place category filtering.
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderView(title: L("Recent"), subtitle: L("The latest from the channel — tap a filter to narrow it down"))
                        filterChips
                        if recentVideos.isEmpty {
                            ContentUnavailableView(
                                "Nothing Here Yet",
                                systemImage: "tray",
                                description: Text("No recent stories in this category.")
                            )
                            .foregroundColor(.secondaryText)
                        } else {
                            LazyVGrid(columns: cardColumns(for: sizeClass), spacing: 12) {
                                ForEach(recentVideos) { video in
                                    NavigationLink(value: video) {
                                        VideoCardView(video: video)
                                    }
                                    .buttonStyle(PressableCardButtonStyle())
                                }
                            }
                        }
                    }
                    .animation(.easeInOut(duration: 0.25), value: recentFilter)

                    if !shorts.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeaderView(title: L("Shorts"), subtitle: L("Quick vertical videos, under a minute"))
                            ShortsRailView(videos: shorts)
                        }
                    }

                    if !latestArticles.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeaderView(title: L("Latest Articles"), subtitle: L("Written stories from the website"))
                            LazyVGrid(columns: cardColumns(for: sizeClass), spacing: 12) {
                                ForEach(latestArticles) { article in
                                    NavigationLink(value: article) {
                                        ArticleCardView(article: article)
                                    }
                                    .buttonStyle(PressableCardButtonStyle())
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .background(BrandBackground())
            .refreshable { await store.refresh() }
            .navigationTitle(L("Home"))
            .navigationDestination(for: Video.self) { video in
                VideoDetailView(video: video)
            }
            .navigationDestination(for: Article.self) { article in
                ArticleReaderView(article: article)
            }
        }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RecentFilter.allCases) { filter in
                    CategoryChip(title: L(filter.rawValue), isSelected: recentFilter == filter) {
                        recentFilter = filter
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }
}
