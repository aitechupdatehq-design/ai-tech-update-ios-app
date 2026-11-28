import SwiftUI

// MARK: - Read tab

/// Every written story, searchable and filterable by category. Each card
/// shows the channel's honesty label up front — Confirmed, Reported or
/// Rumour — before you ever open the story.
struct ReadView: View {
    @EnvironmentObject private var store: ContentStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var query = ""
    @State private var selected: Category?

    private var filtered: [Article] {
        store.articles.filter { article in
            let matchesQuery = query.isEmpty
                || article.title.localizedCaseInsensitiveContains(query)
                || article.paragraphs.joined(separator: " ").localizedCaseInsensitiveContains(query)
            let matchesCategory = selected.map { article.categories.contains($0) } ?? true
            return matchesQuery && matchesCategory
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            CategoryChip(title: "All", isSelected: selected == nil) {
                                selected = nil
                            }
                            ForEach(Category.allCases) { category in
                                CategoryChip(title: category.rawValue, isSelected: selected == category) {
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
                        .foregroundColor(.gray)
                    } else {
                        LazyVGrid(columns: cardColumns(for: sizeClass), spacing: 12) {
                            ForEach(filtered) { article in
                                NavigationLink(value: article) {
                                    ArticleCardView(article: article)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding()
            }
            .background(BrandBackground())
            .refreshable { await store.refresh() }
            .navigationTitle("Read")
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
                        .foregroundColor(.gray)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            Text(article.title)
                .font(.headline)
                .foregroundColor(.white)
                .lineLimit(3)
            Text(article.excerpt)
                .font(.subheadline)
                .foregroundColor(.gray)
                .lineLimit(2)
            Text(article.categories.map(\.rawValue).joined(separator: " · "))
                .font(.caption)
                .foregroundColor(Color.brandLime)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(article.title). Label: \(article.label). \(article.byline)")
    }
}

// MARK: - Article reader

struct ArticleReaderView: View {
    let article: Article

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(article.title)
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                HStack(spacing: 8) {
                    LabelBadgeView(label: article.label)
                    if !article.byline.isEmpty {
                        Text(article.byline)
                            .font(.caption)
                            .foregroundColor(.gray)
                    }
                }
                FestiveLightsView()
                ForEach(Array(article.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph)
                        .font(.body)
                        .foregroundColor(.white)
                        .lineSpacing(4)
                }
                Divider()
                    .background(Color.white.opacity(0.2))
                if let videoURL = article.videoURL {
                    Link(destination: videoURL) {
                        Label("Watch the video on YouTube", systemImage: "play.rectangle.fill")
                            .font(.headline)
                            .foregroundColor(Color.brandLime)
                    }
                    .accessibilityLabel("Watch the video on YouTube")
                }
                Link(destination: Channel.websiteURL) {
                    Label("Read on the AI Tech Update website", systemImage: "globe")
                        .font(.headline)
                        .foregroundColor(Color.brandLime)
                }
                .accessibilityLabel("Read on the AI Tech Update website")
                ShareLink(item: article.videoURL ?? Channel.websiteURL, subject: Text(article.title),
                          message: Text("\(article.title) — via AI Tech Update")) {
                    Label("Share this story", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .foregroundColor(Color.brandLime)
                }
                .accessibilityLabel("Share this story")
            }
            .padding()
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(BrandBackground())
        .navigationTitle("Article")
        .navigationBarTitleDisplayMode(.inline)
    }
}
