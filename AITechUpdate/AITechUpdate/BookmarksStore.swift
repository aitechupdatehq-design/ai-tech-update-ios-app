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

    /// Saved-items sync hook (2.0): AuthStore sets this so every toggle
    /// reconciles the account's saved_items while signed in. Nil when
    /// the account layer is not attached — local behaviour is unchanged.
    var onToggle: (() -> Void)?

    /// Tombstones: IDs the user has deliberately un-saved on this
    /// device. A sync must never resurrect them from the server copy
    /// (the delete may not have been pushed yet when the next fetch
    /// snapshot was taken), so the remote union skips them; once the
    /// server no longer holds the row, AuthStore clears the tombstone.
    @Published private(set) var removedVideoIDs: Set<String>
    @Published private(set) var removedArticleIDs: Set<String>

    private static let videoKey = "bookmarkedVideoIDs"
    private static let articleKey = "bookmarkedArticleIDs"
    private static let removedVideoKey = "unbookmarkedVideoIDs"
    private static let removedArticleKey = "unbookmarkedArticleIDs"

    init() {

        savedVideoIDs = Set(UserDefaults.standard.stringArray(forKey: Self.videoKey) ?? [])
        savedArticleIDs = Set(UserDefaults.standard.stringArray(forKey: Self.articleKey) ?? [])
        removedVideoIDs = Set(UserDefaults.standard.stringArray(forKey: Self.removedVideoKey) ?? [])
        removedArticleIDs = Set(UserDefaults.standard.stringArray(forKey: Self.removedArticleKey) ?? [])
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
            removedVideoIDs.insert(id)
            UserDefaults.standard.set(Array(removedVideoIDs), forKey: Self.removedVideoKey)
        } else {
            savedVideoIDs.insert(id)
            removedVideoIDs.remove(id)
            UserDefaults.standard.set(Array(removedVideoIDs), forKey: Self.removedVideoKey)
        }
        UserDefaults.standard.set(Array(savedVideoIDs), forKey: Self.videoKey)
        onToggle?()
        // 3.1 tweak 5: a light tap confirms the save.
        Haptics.lightTap()
    }

    func toggleArticle(_ id: String) {
        if savedArticleIDs.contains(id) {
            savedArticleIDs.remove(id)
            removedArticleIDs.insert(id)
            UserDefaults.standard.set(Array(removedArticleIDs), forKey: Self.removedArticleKey)
        } else {
            savedArticleIDs.insert(id)
            removedArticleIDs.remove(id)
            UserDefaults.standard.set(Array(removedArticleIDs), forKey: Self.removedArticleKey)
        }
        UserDefaults.standard.set(Array(savedArticleIDs), forKey: Self.articleKey)
        onToggle?()
        // 3.1 tweak 5: a light tap confirms the save.
        Haptics.lightTap()
    }

    /// Unions remotely-saved items into the local sets (2.0 account
    /// sync). Merging only ever adds — a local save is never removed
    /// by a sync — and tombstoned IDs are skipped: the user un-saved
    /// them here on purpose, so a stale server snapshot must not
    /// bring them back before the delete lands.
    func applyRemoteSaved(videoIDs: Set<String>, articleIDs: Set<String>) {
        let mergedVideos = savedVideoIDs.union(videoIDs.subtracting(removedVideoIDs))
        if mergedVideos != savedVideoIDs {
            savedVideoIDs = mergedVideos
            UserDefaults.standard.set(Array(mergedVideos), forKey: Self.videoKey)
        }
        let mergedArticles = savedArticleIDs.union(articleIDs.subtracting(removedArticleIDs))
        if mergedArticles != savedArticleIDs {
            savedArticleIDs = mergedArticles
            UserDefaults.standard.set(Array(mergedArticles), forKey: Self.articleKey)
        }
    }

    /// Drops tombstones for IDs the server no longer holds — the
    /// un-save has fully landed, so the marker has done its job.
    func clearTombstones(videoIDs: Set<String>, articleIDs: Set<String>) {
        let keptVideos = removedVideoIDs.subtracting(videoIDs)
        if keptVideos != removedVideoIDs {
            removedVideoIDs = keptVideos
            UserDefaults.standard.set(Array(keptVideos), forKey: Self.removedVideoKey)
        }
        let keptArticles = removedArticleIDs.subtracting(articleIDs)
        if keptArticles != removedArticleIDs {
            removedArticleIDs = keptArticles
            UserDefaults.standard.set(Array(keptArticles), forKey: Self.removedArticleKey)
        }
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
