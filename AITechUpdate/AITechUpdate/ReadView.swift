import SwiftUI

// MARK: - Read tab

/// Every written story, searchable and filterable by category. Each card
/// shows the channel's honesty label up front — Confirmed, Reported or
/// Rumour — before you ever open the story.
struct ReadView: View {
    @EnvironmentObject private var store: ContentStore
    @EnvironmentObject private var bookmarks: BookmarksStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("appLanguage") private var appLanguage = "system"
    @State private var query = ""
    @State private var selected: Category?
    @State private var savedOnly = false

    private var filtered: [Article] {
        store.articles.filter { article in
            let matchesQuery = query.isEmpty
                || article.title.localizedCaseInsensitiveContains(query)
                || article.paragraphs.joined(separator: " ").localizedCaseInsensitiveContains(query)
            let matchesCategory = selected.map { article.categories.contains($0) } ?? true
            let matchesSaved = !savedOnly || bookmarks.isArticleSaved(article.id)
            return matchesQuery && matchesCategory && matchesSaved
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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
                    if filtered.isEmpty {
                        ContentUnavailableView(
                            "No Articles Found",
                            systemImage: "doc.text.magnifyingglass",
                            description: Text("Try a different search or category.")
                        )
                        .foregroundColor(.secondaryText)
                    } else {
                        LazyVGrid(columns: cardColumns(for: sizeClass), spacing: 12) {
                            ForEach(filtered) { article in
                                NavigationLink(value: article) {
                                    ArticleCardView(article: article)
                                }
                                .buttonStyle(PressableCardButtonStyle())
                            }
                        }
                    }
                }
                .padding()
                .animation(.easeInOut(duration: 0.25), value: selected)
                .animation(.easeInOut(duration: 0.25), value: savedOnly)
            }
            .background(BrandBackground())
            .refreshable { await store.refresh() }
            .navigationTitle(L("Read"))
            .navigationDestination(for: Article.self) { article in
                ArticleReaderView(article: article)
            }
            .navigationDestination(for: Video.self) { video in
                VideoDetailView(video: video)
            }
            .searchable(text: $query, prompt: "Search articles")
        }
    }
}

// MARK: - Article card (shared with Home)

struct ArticleCardView: View {
    let article: Article

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LabelBadgeView(label: article.label)
                if !article.byline.isEmpty {
                    Text(article.byline)
                        .font(.caption)
                        .foregroundColor(.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            Text(article.title)
                .font(.headline)
                .foregroundColor(.primaryText)
                .lineLimit(3)
            Text(article.excerpt)
                .font(.subheadline)
                .foregroundColor(.secondaryText)
                .lineLimit(2)
            Text(article.categories.map { L($0.rawValue) }.joined(separator: " · "))
                .font(.caption)
                .foregroundColor(Color.accentText)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(article.title). Label: \(article.label). \(article.byline)")
        .contextMenu {
            ShareLink(item: article.videoURL ?? Channel.websiteURL, subject: Text(article.title),
                      message: Text("\(article.title) — via AI Tech Update")) {
                Label(L("Share"), systemImage: "square.and.arrow.up")
            }
        }
    }
}

// MARK: - Article reader

struct ArticleReaderView: View {
    @AppStorage("appLanguage") private var appLanguage = "system"
    let article: Article

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(article.title)
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(.primaryText)
                HStack(spacing: 8) {
                    LabelBadgeView(label: article.label)
                    if !article.byline.isEmpty {
                        Text(article.byline)
                            .font(.caption)
                            .foregroundColor(.secondaryText)
                    }
                }
                FestiveLightsView()
                ForEach(Array(article.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph)
                        .font(.body)
                        .foregroundColor(.primaryText)
                        .lineSpacing(4)
                }
                Divider()
                    .background(Color.separatorLine)
                if let videoURL = article.videoURL {
                    Link(destination: videoURL) {
                        Label(L("Watch the video on YouTube"), systemImage: "play.rectangle.fill")
                            .font(.headline)
                            .foregroundColor(Color.accentText)
                    }
                    .accessibilityLabel("Watch the video on YouTube")
                }
                Link(destination: Channel.websiteURL) {
                    Label(L("Read on the AI Tech Update website"), systemImage: "globe")
                        .font(.headline)
                        .foregroundColor(Color.accentText)
                }
                .accessibilityLabel("Read on the AI Tech Update website")
                ShareLink(item: article.videoURL ?? Channel.websiteURL, subject: Text(article.title),
                          message: Text("\(article.title) — via AI Tech Update")) {
                    Label(L("Share this story"), systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .foregroundColor(Color.accentText)
                }
                .accessibilityLabel("Share this story")
                ArticleBookmarkButton(article: article)
            }
            .padding()
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(BrandBackground())
        .navigationTitle(L("Article"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: article.videoURL ?? Channel.websiteURL, subject: Text(article.title),
                          message: Text("\(article.title) — via AI Tech Update")) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share this story")
            }
        }
    }
}
