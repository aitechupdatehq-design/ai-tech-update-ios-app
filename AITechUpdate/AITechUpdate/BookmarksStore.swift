import Foundation
import Combine
import SwiftUI

// MARK: - Bookmarks

/// Saved videos and articles, kept on this device only. Follows the same
/// shape as MembershipStore: an ObservableObject injected at the app root,
/// with its state persisted to UserDefaults so saves survive relaunches.
/// Nothing here leaves the device — bookmarks are a reading-list feature,
/// not an account feature.
@MainActor
final class BookmarksStore: ObservableObject {
    @Published private(set) var savedVideoIDs: Set<String>
    @Published private(set) var savedArticleIDs: Set<String>

    private static let videoKey = "bookmarkedVideoIDs"
    private static let articleKey = "bookmarkedArticleIDs"

    init() {
        savedVideoIDs = Set(UserDefaults.standard.stringArray(forKey: Self.videoKey) ?? [])
        savedArticleIDs = Set(UserDefaults.standard.stringArray(forKey: Self.articleKey) ?? [])
    }

    func isVideoSaved(_ id: String) -> Bool {
        savedVideoIDs.contains(id)
    }

    func isArticleSaved(_ id: String) -> Bool {
        savedArticleIDs.contains(id)
    }

    func toggleVideo(_ id: String) {
        if savedVideoIDs.contains(id) {
            savedVideoIDs.remove(id)
        } else {
            savedVideoIDs.insert(id)
        }
        UserDefaults.standard.set(Array(savedVideoIDs), forKey: Self.videoKey)
    }

    func toggleArticle(_ id: String) {
        if savedArticleIDs.contains(id) {
            savedArticleIDs.remove(id)
        } else {
            savedArticleIDs.insert(id)
        }
        UserDefaults.standard.set(Array(savedArticleIDs), forKey: Self.articleKey)
    }
}

// MARK: - Bookmark buttons

/// Save/unsave button for a video's detail page, styled to sit alongside
/// the Share link: bookmark outline when unsaved, filled when saved.
struct VideoBookmarkButton: View {
    @EnvironmentObject private var bookmarks: BookmarksStore
    let video: Video

    var body: some View {
        let saved = bookmarks.isVideoSaved(video.id)
        Button {
            bookmarks.toggleVideo(video.id)
        } label: {
            Label(L(saved ? "Saved" : "Save"),
                  systemImage: saved ? "bookmark.fill" : "bookmark")
                .font(.headline)
                .foregroundColor(Color.accentText)
        }
        .accessibilityLabel(saved ? "Remove bookmark" : "Bookmark this video")
    }
}

/// Save/unsave button for the article reader, styled like its Share link.
struct ArticleBookmarkButton: View {
    @EnvironmentObject private var bookmarks: BookmarksStore
    let article: Article

    var body: some View {
        let saved = bookmarks.isArticleSaved(article.id)
        Button {
            bookmarks.toggleArticle(article.id)
        } label: {
            Label(L(saved ? "Saved" : "Save"),
                  systemImage: saved ? "bookmark.fill" : "bookmark")
                .font(.headline)
                .foregroundColor(Color.accentText)
        }
        .accessibilityLabel(saved ? "Remove bookmark" : "Bookmark this story")
    }
}
