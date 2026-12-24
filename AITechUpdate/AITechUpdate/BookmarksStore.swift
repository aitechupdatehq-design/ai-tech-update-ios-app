import Foundation
import Combine
import SwiftUI

// MARK: - Bookmarks

/// Saved videos and articles. Follows the same shape as
/// MembershipStore: an ObservableObject injected at the app root, with
/// its state persisted to UserDefaults so saves survive relaunches.
/// Local-first by design — bookmarks are a reading-list feature, not
/// an account feature. 3.3 adds one opt-in-by-entitlement exception:
/// Plus members' lists also sync through their own iCloud key-value
/// store (see the iCloud sync section below).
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
        pushToCloudIfEnabled()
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
        pushToCloudIfEnabled()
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
        // A merge from any sync source makes the local sets the most
        // complete copy this device has seen — share it onward.
        pushToCloudIfEnabled()
    }

    // MARK: iCloud sync (3.3, Plus — scope item 10)

    /// Saved-list sync for Plus members, through the user's iCloud
    /// key-value store. It deliberately does NOT ride the app's
    /// Supabase identity: the support-chat sign-in is anonymous and
    /// per-install, so it cannot follow a user across devices, and no
    /// sign-in screen is added for this. iCloud KV needs no account
    /// UI at all — it is the user's own iCloud, keyed to the App ID
    /// (the ubiquity-kvstore entitlement in AITechUpdate.entitlements).
    ///
    /// Free saves stay on this device, exactly as before: ContentView
    /// enables this only while MembershipStore says the user is a
    /// supporter. Merging follows the same rule as the account sync
    /// above — union only, tombstones respected — so a sync can never
    /// delete a save or resurrect an un-save.
    private static let cloudVideoKey = "icloud.savedVideoIDs"
    private static let cloudArticleKey = "icloud.savedArticleIDs"

    private var cloudSyncEnabled = false
    private var cloudObserver: NSObjectProtocol?

    /// Turns Plus saved-list sync on or off. Turning it on pushes this
    /// device's list up and merges whatever the other devices left
    /// there; turning it off just stops — the cloud copy is left as it
    /// stands for the next time the entitlement is active.
    func setCloudSyncEnabled(_ enabled: Bool) {
        guard enabled != cloudSyncEnabled else { return }
        cloudSyncEnabled = enabled
        if enabled {
            cloudObserver = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: NSUbiquitousKeyValueStore.default,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.pullFromCloud()
                }
            }
            pushToCloud()
            pullFromCloud()
        } else {
            if let cloudObserver {
                NotificationCenter.default.removeObserver(cloudObserver)
            }
            cloudObserver = nil
        }
    }

    private func pushToCloudIfEnabled() {
        guard cloudSyncEnabled else { return }
        pushToCloud()
    }

    private func pushToCloud() {
        let cloud = NSUbiquitousKeyValueStore.default
        cloud.set(Array(savedVideoIDs), forKey: Self.cloudVideoKey)
        cloud.set(Array(savedArticleIDs), forKey: Self.cloudArticleKey)
        cloud.synchronize()
    }

    private func pullFromCloud() {
        let cloud = NSUbiquitousKeyValueStore.default
        let videos = Set(cloud.array(forKey: Self.cloudVideoKey) as? [String] ?? [])
        let articles = Set(cloud.array(forKey: Self.cloudArticleKey) as? [String] ?? [])
        guard !videos.isEmpty || !articles.isEmpty else { return }
        applyRemoteSaved(videoIDs: videos, articleIDs: articles)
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
            // 3.3 (offline saves): saving pins the story's body and
            // audio on device; un-saving releases them.
            if bookmarks.isArticleSaved(article.id) {
                OfflineStoryStore.pin(article: article)
            } else {
                OfflineStoryStore.unpin(articleID: article.id)
            }
        } label: {
            Label(L(saved ? "Saved" : "Save"),
                  systemImage: saved ? "bookmark.fill" : "bookmark")
                .font(.headline)
                .foregroundColor(Color.accentText)
        }
        .accessibilityLabel(saved ? "Remove bookmark" : "Bookmark this story")
    }
}
