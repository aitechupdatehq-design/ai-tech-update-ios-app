import Foundation

// MARK: - Categories

/// Topic categories used across the app. The raw values are the plain-language
/// labels shown in the UI, so keep them short and obvious for first-time users.
enum Category: String, CaseIterable, Identifiable {
    case news = "News"
    case launches = "Launches"
    case rumours = "Rumours"
    case iphone = "iPhone"
    case mac = "Mac"
    case appleHome = "Apple Home"
    case ai = "AI"
    case software = "Software"

    var id: String { rawValue }
}

// MARK: - Home "Recent" filter

/// The filter chips at the top of the Home tab's Recent section.
/// These are the simple buckets a visitor thinks in — Apple, AI, Rumours,
/// Shorts — mapped onto the finer-grained `Category` values used by the data.
enum RecentFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case apple = "Apple"
    case ai = "AI"
    case rumours = "Rumours"
    case shorts = "Shorts"

    var id: String { rawValue }

    /// Categories that count as "Apple" stories for the filter.
    private static let appleCategories: [Category] = [.iphone, .mac, .appleHome, .software, .launches]
    func matches(_ video: Video) -> Bool {

        // Feed-driven content carries its own bucket; use it directly.
        if let bucket = video.feedBucket {
            return self == .all || self == bucket
        }
        switch self {
        case .all:
            return true
        case .apple:
            return video.categories.contains(where: { Self.appleCategories.contains($0) })
        case .ai:
            return video.categories.contains(.ai)
        case .rumours:
            return video.categories.contains(.rumours)
        case .shorts:
            return video.isShort
        }
    }

    func matches(_ article: Article) -> Bool {
        if let bucket = article.feedBucket {
            return self == .all || self == bucket
        }
        switch self {
        case .all:
            return true
        case .apple:
            return article.categories.contains(where: { Self.appleCategories.contains($0) })
        case .ai:
            return article.categories.contains(.ai)
        case .rumours:
            return article.categories.contains(.rumours)
        case .shorts:
            return false // Articles are never Shorts.
        }
    }
}

// MARK: - Video

struct Video: Identifiable, Hashable {
    let id: String
    let title: String
    let publishedAt: String
    let thumbnailURL: String
    let durationSeconds: Int
    let categories: [Category]
    /// True for YouTube Shorts (vertical, under a minute). Declared last with a
    /// default so older data entries keep compiling without listing it.
    /// (Must be a `var`: a `let` with a default is excluded from the memberwise
    /// initializer, so call sites passing it would fail to compile.)
    var isShort: Bool = false
    /// Set only on content decoded from the shared content feed, whose
    /// category vocabulary (apple / ai / rumours / shorts) is coarser than
    /// the app's `Category` list. Nil for bundled data.
    var feedBucket: RecentFilter? = nil
    /// 3.3 (Plus early access): while this date is in the future, the
    /// story is visible to Plus members only; everyone else sees it
    /// once the date passes. From the feed's "plusEarlyUntil". Nil for
    /// bundled data and stories with no early-access window.
    var plusEarlyUntil: Date? = nil
    /// 3.3 (Plus): the video's transcript — inline text from the feed's
    /// "transcript", or a plain-text file at `transcriptURL` from the
    /// feed's "transcriptUrl". Either, both, or neither may be set.
    var transcript: String? = nil
    var transcriptURL: URL? = nil

    /// Watch page on YouTube. Falls back to the channel page rather than
    /// force-unwrapping, so a malformed ID can never crash the app.
    var watchURL: URL {
        URL(string: "https://www.youtube.com/watch?v=\(id)") ?? Channel.channelURL
    }

    /// Privacy-enhanced embed used by the in-app player.
    var embedURL: URL {
        URL(string: "https://www.youtube-nocookie.com/embed/\(id)?playsinline=1") ?? Channel.channelURL
    }

    /// The thumbnail as a URL, if the stored string is valid.
    var thumbnailImageURL: URL? {
        URL(string: thumbnailURL)
    }

    var durationText: String {
        let m = durationSeconds / 60
        let s = durationSeconds % 60
        return String(format: "%d:%02d", m, s)
    }

    /// Spoken date + duration, for VoiceOver on video cards.
    var accessibilitySummary: String {
        "\(title). Published \(publishedAt). Duration \(durationText)\(isShort ? ". Short" : "")"
    }
}

// MARK: - Article

struct Article: Identifiable, Hashable {
    let id: String
    let title: String
    let byline: String
    /// The channel's honesty label: "Confirmed", "Reported", "Rumour",
    /// or "Confirmed & Reported".
    let label: String
    let categories: [Category]
    /// The matching YouTube video, when the story has one. Website-only
    /// stories have no video and store nil here.
    let videoID: String?
    let paragraphs: [String]
    /// Set only on content decoded from the shared content feed (see Video).
    var feedBucket: RecentFilter? = nil
    /// The story's own page on the website, from the feed's "websiteUrl"
    /// (feed v3). Nil for bundled data and older feeds — the reader then
    /// falls back to the homepage, as before.
    var websiteURL: URL? = nil

    /// The story's narrated audio, from the feed's "audioUrl" (feed v4):
    /// an MP3 of the article read in the channel's Chip voice, generated
    /// once when the story is published. Nil for bundled data, older
    /// feeds and stories with no narration yet — the reader then simply
    /// doesn't offer Read Aloud.
    var audioURL: URL? = nil
    /// 3.3 (Plus early access): while this date is in the future, the
    /// story is visible to Plus members only. From the feed's
    /// "plusEarlyUntil". Nil when the story has no early-access window.
    var plusEarlyUntil: Date? = nil
    /// 3.3 (Plus): the story's transcript — inline text from the feed's
    /// "transcript", or a plain-text file at `transcriptURL` from the
    /// feed's "transcriptUrl". For an article whose story is a video,
    /// the transcript usually rides the video's feed entry instead;
    /// the reader looks there too (see ArticleReaderView).
    var transcript: String? = nil
    var transcriptURL: URL? = nil

    var videoURL: URL? {
        guard let videoID else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(videoID)")
    }

    /// First body paragraph (skipping the repeated byline line some articles
    /// carry as paragraph one), used as the excerpt on article cards.
    var excerpt: String {
        if paragraphs.count > 1, paragraphs[0].hasPrefix("AI Tech Update —") {
            return paragraphs[1]
        }
        return paragraphs.first ?? ""
    }
}

// MARK: - Channel constants

enum Channel {
    static let name = "AI Tech Update"
    static let handle = "@AITechUpdateHQ"
    static let channelID = "UCB4weQZ8aSbdLg4b2MUA0Wg"
    static let channelURL = URL(string: "https://www.youtube.com/@AITechUpdateHQ")!
    static let subscribeURL = URL(string: "https://www.youtube.com/@AITechUpdateHQ?sub_confirmation=1")!
    static let websiteURL = URL(string: "https://aitechupdate.ca")!
    static let donateURL = URL(string: "https://www.paypal.com/paypalme/AITechUpdateHQ")!
    /// Card / Apple Pay donation page (Stripe payment link). Nil until the
    /// page exists — the Support screen only shows that button when this
    /// is set, so the app never offers a donation route that goes nowhere.
    static let donateCardURL: URL? = URL(string: "https://donate.stripe.com/4gMbJ28AGb6e3Y8996dMI06")
}
