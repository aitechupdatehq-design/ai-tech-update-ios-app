import Foundation
import SwiftUI
import Network
import CryptoKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Offline support (3.1, pulled forward from the 3.3 slate)
//
// The feed JSON itself has been cached on device since 2.0 (see
// ContentStore in FeedService.swift). 3.1 completes the picture:
//
//   - Connectivity is observed (NWPathMonitor) and surfaced by
//     ContentStore as `isOffline`, which drives the "Offline — showing
//     saved stories" banner in ContentView.
//   - Story images (the video thumbnails every card shows) are written
//     to a disk cache as the feed is applied, and the cards read them
//     back through CachedThumbnailView — so a saved story still has
//     its picture with no connection.
//   - A thumbnail that can't load at all falls back to the navy brand
//     placeholder (tweak 7) instead of a grey hole.
//
// Video playback still needs a connection (it is YouTube); offline
// covers reading, exactly as specced.

// MARK: Connectivity

/// Thin ObservableObject wrapper over NWPathMonitor. ContentStore owns
/// one and mirrors `isOnline` into its own published state.
@MainActor
final class ConnectivityMonitor: ObservableObject {
    @Published private(set) var isOnline = true

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.aitechupdate.app.connectivity")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                self?.isOnline = online
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}

// MARK: Image cache

/// Disk cache for story thumbnails, in the Caches directory (so the
/// existing Settings "Clear Cache" — which empties Caches wholesale —
/// clears it too, and iOS can purge it under storage pressure; the feed
/// simply re-downloads on the next refresh).
enum FeedImageCache {
    private static var cacheDirectory: URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        return caches.appendingPathComponent("feed-images", isDirectory: true)
    }

    /// Deterministic per-URL file: SHA-256 of the URL string, keeping
    /// the original extension when there is a sane one.
    private static func fileURL(for url: URL) -> URL? {
        guard let dir = cacheDirectory else { return nil }
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        let ext = url.pathExtension.lowercased()
        let name = ["jpg", "jpeg", "png", "webp"].contains(ext) ? "\(hex).\(ext)" : "\(hex).img"
        return dir.appendingPathComponent(name)
    }

    /// The cached file for a URL, when one is on disk.
    static func cachedFileURL(for url: URL) -> URL? {
        guard let file = fileURL(for: url),
              FileManager.default.fileExists(atPath: file.path) else { return nil }
        return file
    }

    /// Downloads any of the given URLs that aren't already cached.
    /// Fire-and-forget by design; failures just mean the card falls
    /// back to a live load (online) or the placeholder (offline).
    static func prefetch(urls: [URL]) {
        let missing = urls.filter { cachedFileURL(for: $0) == nil }
        guard !missing.isEmpty else { return }
        Task.detached(priority: .utility) {
            for url in missing {
                guard let (data, response) = try? await URLSession.shared.data(from: url),
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      !data.isEmpty,
                      let file = fileURL(for: url) else { continue }
                try? FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
        }
    }

    /// Loads one image's data: cache first, network second (writing
    /// through to the cache on success).
    static func loadData(for url: URL) async -> Data? {
        if let file = cachedFileURL(for: url),
           let data = try? Data(contentsOf: file) {
            return data
        }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              !data.isEmpty else { return nil }
        if let file = fileURL(for: url) {
            Task.detached(priority: .utility) {
                try? FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
        }
        return data
    }
}

// MARK: Cached thumbnail view

#if canImport(UIKit)
private typealias PlatformImage = UIImage
#elseif canImport(AppKit)
private typealias PlatformImage = NSImage
#endif

/// Drop-in replacement for the cards' AsyncImage thumbnails: reads the
/// disk cache first, downloads (and caches) on a miss, and shows the
/// navy brand placeholder while loading or whenever the image can't be
/// had — offline included (tweak 7). Sized and clipped by the caller,
/// exactly like the AsyncImage it replaces.
struct CachedThumbnailView: View {
    let url: URL?

    @State private var image: PlatformImage?

    var body: some View {
        Group {
            if let image {
                #if canImport(UIKit)
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                #elseif canImport(AppKit)
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                #endif
            } else {
                ZStack {
                    Color.brandNavy
                    ChipLogoView(size: 30)
                }
            }
        }
        .task(id: url?.absoluteString) {
            image = nil
            guard let url else { return }
            if let data = await FeedImageCache.loadData(for: url) {
                image = PlatformImage(data: data)
            }
        }
    }
}

// MARK: Offline banner

/// The small note ContentView pins above the tabs whenever the device
/// has no connection (tweak 9): the stories on screen are the saved
/// ones, and the app says so instead of silently going stale.
struct OfflineBannerView: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "wifi.slash")
                .font(.caption)
                .fontWeight(.semibold)
            Text(L("Offline — showing saved stories"))
                .font(.caption)
                .fontWeight(.semibold)
        }
        .foregroundColor(Color.brandNavy)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.brandLime, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
