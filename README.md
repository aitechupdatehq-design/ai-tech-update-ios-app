# AI Tech Update — iOS App

A native SwiftUI app for the AI Tech Update YouTube channel (@AITechUpdateHQ):
watch the channel's videos in-app, read its written articles, and reach the
channel, website, and support links. AI Tech Update content only — no other
channels' videos anywhere in the app.

**Build 8** — the Liquid Glass update (November 28, 2026).

## What is inside

- **Splash + setup walkthrough** — a branded launch splash, then a short
  four-step walkthrough on first run (replayable any time from the About tab
  or Settings).
- **Home tab** — the brand header, a **Recent** section with filter chips
  (All / Apple / AI / Rumours / Shorts), a Shorts rail, and the latest
  articles. Pull to refresh.
- **Watch tab** — the channel's videos, newest first, with search and
  category chips. Tap a video to **play it in-app** (YouTube embed) and
  **send it to an Apple TV with AirPlay**, read its matching article, share
  it, and browse "More Like This".
- **Read tab** — the channel's written articles in a reader view, each with
  its confirmed / reported / rumour label shown on the card before you open
  it. Search and filter by category.
- **About tab** — Subscribe and channel links, the website, support, and a
  plain-language explainer of how stories are labelled.
- **Settings tab** — autoplay on/off, festive lights on/off, text size,
  refresh-on-launch, a manual "refresh stories now", story count and feed
  status, membership status, and app/channel info. Every control works.
- **Support the channel** — the Support screen offers **AI Tech Update
  Plus** (auto-renewable subscription, StoreKit 2) and one-time donations
  via PayPal or card / Apple Pay.
- **Design** — Apple's Liquid Glass design language on iOS 26+ (glass cards,
  badges, chips and buttons, a tab bar that minimizes on scroll), with the
  previous polished navy look as the fallback on earlier systems. Brand:
  dark navy `#08142A`, lime-green accents, festive holiday touches, the chip
  logo, and the tagline "no hype, no fluff".
- **iPad** — two-column card grids and a centred, readable text column.
- **Mac** — the same app builds for Mac via Mac Catalyst and uploads to the
  same App Store Connect record.

## Content

Stories come from the channel's single content feed — the app fetches the
live feed from the public `ai-tech-update-content` repo
(`content.json`) and falls back to its bundled stories when offline, so the
app and the website never drift apart.

## Project facts

- Bundle ID `com.aitechupdate.app`, minimum iOS 17.0, iPhone + iPad + Mac
  (Catalyst).
- Xcode project: `AITechUpdate/AITechUpdate.xcodeproj`.
- Signing is automatic via an App Store Connect API key held in GitHub
  secrets — no certificates or profiles are stored in this repo.

## Workflows (GitHub Actions)

- **Build iOS App** (`build.yml`) — unsigned compile check (iOS + Mac
  Catalyst) on every push.
- **Release to TestFlight** (`release.yml`) — manual dispatch; archives,
  signs, and uploads the iOS build (and the Mac build) to App Store
  Connect. The build number is the workflow run number.
- **Direct Install (Ad Hoc)** (`adhoc.yml`) — manual dispatch; builds an
  ad-hoc-signed `.ipa` for the team's registered devices, for direct
  install outside TestFlight.
- **Screenshots** (`screenshots.yml`) — manual dispatch; captures the App
  Store screenshot set on a simulator.

## Labelling

Stories are labelled **Confirmed** (announced by the company), **Reported**
(credible reporting, not announced), or **Rumour** — the channel's
"no hype, no fluff" promise, applied in the app exactly as on the channel.
