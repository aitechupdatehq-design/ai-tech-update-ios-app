# AI Tech Update — iOS App

A native SwiftUI app for the AI Tech Update YouTube channel (@AITechUpdateHQ):
watch the channel's videos in-app, read its written articles, and reach the
channel, website, and support links. AI Tech Update content only — no other
channels' videos anywhere in the app.

## What is inside

- **Home tab** — the brand header, a **Recent** section with filter chips
  (All / Apple / AI / Rumours / Shorts) that filter in place, a Shorts rail,
  and the latest articles.
- **Watch tab** — the channel's videos, newest first. Unfiltered, Shorts get
  their own vertical rail and full-length videos list below; search and the
  category chips (News, Launches, Rumours, iPhone, Mac, Apple Home, AI,
  Software) switch to a single results list. Tap a video to play it in-app
  (YouTube embed), read its matching article, and browse "More Like This".
- **Read tab** — the channel's written articles in a reader view, each with
  its confirmed / reported / rumour label shown on the card before you open
  it. Search and filter by category.
- **About tab** — Subscribe and channel links, the website, the PayPal
  support link, and a plain-language explainer of how stories are labelled.
- **Branding** — dark navy `#08142A`, lime-green accents, festive holiday
  touches (deep red / warm green / gold, a string-lights strip in the
  header), the chip logo drawn in code, and the tagline "no hype, no fluff".
  Polished cards throughout, Dynamic Type text, VoiceOver labels on cards,
  images and controls, and empty states for fruitless searches.

## Updated Nov 21, 2026 — content refresh + full overhaul

**Content brought current (52 videos, 22 articles):**

- Added the Nov 13, 2026 launch video "HomeView + Apple TV 4K On Sale
  Today — Both $429 CAD" and its companion Short (HomeView security-camera
  code story).
- Added both Nov 18, 2026 Shorts: the Las Vegas Grand Prix Apple TV Short
  and the iPhone Duo Self Service Repair Short.
- Added everything else published Nov 4–8, 2026 that was missing: the
  iOS 27.3 beta video, the three iPhone Duo Shorts, and the Ternus returns,
  StandBy, Duo owner survey, HomeView chatbot code, and Duo 100k apps
  Shorts. (The iPad mini OLED Short was already in.) Videos whose exact
  YouTube titles weren't on record carry short descriptive titles.
- Added the six website-only stories published since Nov 4 as articles:
  F1 ACADEMY on Apple TV (Nov 19), the 2026 App Store Award finalists
  (Nov 18), the Las Vegas Grand Prix streaming story (Nov 17), Keke
  Palmer's Podcasts Show of the Year (Nov 17), the Apple Health AI Usage
  Study (Nov 15), and Apple TV's Sign Language feature (Nov 10). They have
  no matching video, so they stand alone in the Read tab.
- Durations for the Nov 21 video additions are approximate where no YouTube
  API figure was recorded; everything else is as published.

**Code overhaul (same project, bundle ID and icon — no structural breakage):**

- New **Home tab** (above) and a four-tab bar: Home / Watch / Read / About.
- New shared design system in `Theme.swift`: card style with rounded
  corners and soft shadows, section headers, colour-coded label badges,
  festive palette colours and the lights strip.
- Watch and Read rebuilt from plain lists to card layouts with search,
  filters, Shorts rail, and empty states; the video page gained a 16:9
  player, its article excerpt with a link into the reader, and a
  "More Like This" rail; the reader gained the label badge and cleaner
  typography.
- Data safety: video and article URLs are built without force-unwraps on
  the data, and every list degrades to a friendly empty state instead of
  a blank screen.
- New **shared content feed** wiring (`FeedService.swift`) — see below.

## Content feed — website and app in sync

The app and the website are being moved onto one shared feed,
`content.json`, so a story published once appears in both:

- The app fetches the feed from a single constant, `FeedConfig.contentFeedURL`
  in `FeedService.swift`. **That URL is a placeholder until feed hosting is
  switched on** — today it returns nothing usable, by design.
- Order of trust on launch: bundled data → last cached feed on the device
  (Application Support) → fresh fetch. When a fetch succeeds, the feed
  drives the lists; when it fails, times out, or is empty, the app keeps
  whatever it already has. The app always works offline and pre-hosting.
- The bundled `VideoData.swift` / `ArticleData.swift` remain the permanent
  fallback and are not removed. To refresh them by hand, replace the arrays
  with a fresh channel listing and fresh article exports.

## Data — read this before judging freshness

Videos and articles are **bundled snapshots, refreshed by the feed when it
is live**:

- Videos: 52 videos — the channel listing fetched via the channel's YouTube
  connector on Nov 4, 2026 (39 videos, durations from the YouTube Data API),
  plus the 13 uploads of Nov 4–18, 2026 added on Nov 21, 2026.
- Articles: 22 full article texts from the channel website (16 from
  Nov 4, 2026, plus the six website stories of Nov 10–19, 2026).

## Open it in Xcode (on a Mac)

1. Copy this folder to a Mac with Xcode installed (Xcode 15 or later,
   iOS 17 SDK or later).
2. Open `AITechUpdate/AITechUpdate.xcodeproj` in Xcode.
3. Select the `AITechUpdate` scheme and an iPhone simulator (or your iPhone).
4. Press Run. No API key, account, or extra setup is needed — video playback
   uses standard YouTube embeds and article text is bundled.

## Signing and running on your own iPhone

1. In Xcode, select the `AITechUpdate` target, then **Signing & Capabilities**.
2. Tick **Automatically manage signing** and choose your development team
   (your personal Apple ID works for running on your own devices; no paid
   membership is needed for that).
3. The bundle identifier is `com.aitechupdate.app` — change it in the target
   settings if that identifier is already taken or you prefer your own.
4. Connect your iPhone, select it as the run destination, and press Run.
   Xcode may ask you to trust the developer certificate on the phone under
   Settings → General → VPN & Device Management.

## Submitting to the App Store (optional, needs a paid membership)

1. Enrol in the Apple Developer Program (paid membership).
2. In Xcode, set the development team to your organisation team and create
   an App Store Connect record for the app (same bundle identifier).
3. Product → Archive, then Distribute App → App Store Connect.
4. Complete the App Store Connect listing (screenshots, description,
   privacy policy URL, age rating) and submit for review.

## Honest App Store review caveat

An app that only wraps web content can be rejected for minimum
functionality. This app is built as native SwiftUI — native lists, search,
filters, a native reader, and an embedded player — not a bare web view
around the channel website. That is a stronger position than a web wrapper,
but **review is Apple's decision and approval is not guaranteed**. If a
reviewer asks for more native functionality, the natural additions are
favourites, watch history, or notifications for new uploads.

## Limitations of this build

- Built and checked on a Linux machine, not a Mac: the project structure,
  file references, bundled data, and icon assets were verified here, and
  every Swift file passed a syntax-structure pass (balanced braces,
  parentheses and brackets, unique content IDs, all cross-references
  resolving), but **the project has not been compiled for iOS or run** —
  the first Xcode build on a Mac is the real compile test.
- Video playback inside the app needs a network connection and YouTube's
  embed player; playback was not tested on a device here.
- The content feed URL is a placeholder (see above); until hosting is live
  the app runs on its bundled/cached data.
- No push notifications, no favourites, no watch history in this version.
