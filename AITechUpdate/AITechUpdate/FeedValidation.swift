import Foundation

// MARK: - Feed link validation (3.1 security hardening, item 1)
//
// content.json is remote input. Before the app opens or embeds any
// feed-supplied link, the value passes through here:
//
//   - A YouTube ID must match [A-Za-z0-9_-]{6,20} — the shape of every
//     real YouTube video ID. Anything else is dropped, so a poisoned or
//     malformed feed entry can never smuggle an arbitrary string into
//     a watch/embed URL.
//   - A story or image URL must be an absolute https URL with a host.
//     Anything else degrades to "no link" / the derived YouTube
//     thumbnail, never to an arbitrary URL opening somewhere.
//
// Validation happens once, at feed-mapping time (FeedService), so every
// downstream consumer — cards, the player, ShareLink, Link — only ever
// sees values that already passed.
enum FeedLinkValidator {
    /// The YouTube ID shape: 6–20 characters of [A-Za-z0-9_-].
    static func isValidYouTubeID(_ id: String) -> Bool {
        guard id.count >= 6, id.count <= 20 else { return false }
        return id.allSatisfy { ch in
            // isASCII first: isLetter/isNumber alone would also accept
            // non-ASCII letters and digits, which the pattern excludes.
            ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-" || ch == "_")
        }
    }

    /// Returns the ID when it is well-formed, nil otherwise.
    static func sanitizedYouTubeID(_ raw: String?) -> String? {
        guard let raw, isValidYouTubeID(raw) else { return nil }
        return raw
    }

    /// Returns the string when it parses as an absolute https URL with
    /// a host, nil otherwise. Used for feed-supplied image URLs (story
    /// thumbnails) and any future feed-supplied page link.
    static func sanitizedHTTPSURLString(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty,
              let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty
        else { return nil }
        return raw
    }
}
