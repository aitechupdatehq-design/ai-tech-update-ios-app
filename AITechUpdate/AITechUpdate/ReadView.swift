import SwiftUI
import UIKit
import PencilKit

// MARK: - Read tab

/// Every written story, searchable and filterable by category. Each card
/// shows the channel's honesty label up front — Confirmed, Reported or
/// Rumour — before you ever open the story.
struct ReadView: View {
    @EnvironmentObject private var store: ContentStore
    @EnvironmentObject private var bookmarks: BookmarksStore
    // 3.3: the Plus feed rules (early access, archive cap, mute/order).
    @EnvironmentObject private var membership: MembershipStore
    @EnvironmentObject private var remoteConfig: RemoteConfig
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("appLanguage") private var appLanguage = "system"
    // Observed so a change in Settings re-shapes the list on return.
    @AppStorage(PlusFeed.mutedTopicsKey) private var mutedTopicsCSV = ""
    @AppStorage(PlusFeed.orderKey) private var feedOrder = "newest"
    @State private var query = ""
    @State private var selected: Category?
    @State private var savedOnly = false
    // 3.1 tweak 2: filter by the honesty label, alongside the category.
    @State private var labelFilter: HonestyFilter = .all

    /// The label chips (tweak 2). Matching is by containment so the
    /// combined "Confirmed & Reported" label appears under both the
    /// Confirmed and the Reported chip — it is genuinely both.
    private enum HonestyFilter: String, CaseIterable {
        case all, confirmed, reported, rumour

        var title: String {
            switch self {
            case .all: return "All"
            case .confirmed: return "Confirmed"
            case .reported: return "Reported"
            case .rumour: return "Rumour"
            }
        }

        func matches(_ article: Article) -> Bool {
            switch self {
            case .all: return true
            case .confirmed: return article.label.contains("Confirmed")
            case .reported: return article.label.contains("Reported")
            case .rumour: return article.label == "Rumour"
            }
        }
    }

    /// The archive as this viewer may see it (3.3): early-access
    /// stories hidden until their window passes (unless Plus), the
    /// free archive cap applied, and a supporter's mute/order
    /// preferences honoured. See PlusFeed in FeedService.swift.
    private var presentedArticles: [Article] {
        PlusFeed.articles(store.articles,
                          isSupporter: membership.isSupporter,
                          earlyAccessEnabled: remoteConfig.plusEarlyAccessEnabled,
                          archiveLimit: remoteConfig.plusFreeArchiveLimit,
                          mutedTopicsCSV: mutedTopicsCSV,
                          order: feedOrder)
    }

    private var filtered: [Article] {
        presentedArticles.filter { article in
            let matchesQuery = query.isEmpty
                || article.title.localizedCaseInsensitiveContains(query)
                || article.paragraphs.contains { $0.localizedCaseInsensitiveContains(query) }
            let matchesCategory = selected.map { article.categories.contains($0) } ?? true
            let matchesSaved = !savedOnly || bookmarks.isArticleSaved(article.id)
            let matchesLabel = labelFilter.matches(article)
            return matchesQuery && matchesCategory && matchesSaved && matchesLabel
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
                    // 3.1 tweak 2: the honesty-label chips.
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(HonestyFilter.allCases, id: \.self) { filter in
                                CategoryChip(title: L(filter.title), isSelected: labelFilter == filter) {
                                    labelFilter = filter
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    if filtered.isEmpty {
                        // 3.1 tweak 6: the branded empty state.
                        BrandEmptyStateView(
                            title: L("No Articles Found"),
                            message: L("Try a different search or category."))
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
                .animation(.easeInOut(duration: 0.25), value: labelFilter)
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
    @EnvironmentObject private var store: ContentStore
    @EnvironmentObject private var bookmarks: BookmarksStore
    let article: Article

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LabelBadgeView(label: article.label)
                // 3.1 tweak 3: the "New" dot for stories that arrived
                // after the app was opened.
                if store.isNewStory(article.id) {
                    NewStoryDot()
                }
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
        .accessibilityLabel("\(article.title). Label: \(article.label). \(article.byline)\(store.isNewStory(article.id) ? ". New story" : "")")
        // 3.1 tweak 4: the long-press menu now covers the whole story
        // — bookmark and (when there is one) the video — not just Share.
        .contextMenu {
            Button {
                bookmarks.toggleArticle(article.id)
                // 3.3 (offline saves): keep the pin in step with the
                // save, same as the reader's bookmark button.
                if bookmarks.isArticleSaved(article.id) {
                    OfflineStoryStore.pin(article: article)
                } else {
                    OfflineStoryStore.unpin(articleID: article.id)
                }
            } label: {
                Label(L(bookmarks.isArticleSaved(article.id) ? "Remove Bookmark" : "Bookmark"),
                      systemImage: bookmarks.isArticleSaved(article.id) ? "bookmark.fill" : "bookmark")
            }
            if let videoURL = article.videoURL {
                Link(destination: videoURL) {
                    Label(L("Watch on YouTube"), systemImage: "play.rectangle.fill")
                }
            }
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
    @EnvironmentObject private var bookmarks: BookmarksStore
    @EnvironmentObject private var flags: FeatureFlags
    // 3.3: Read Aloud and the transcript are Plus features; the store
    // is here so the transcript can also come from the story's video
    // entry (the feed carries it there for video stories).
    @EnvironmentObject private var membership: MembershipStore
    @EnvironmentObject private var store: ContentStore
    let article: Article

    // Read Aloud (feed v4): streams this story's Chip-narrated MP3.
    // Offered only when the readAloud flag is on AND the feed carried
    // an audioUrl for this story — no button for audio that isn't
    // there. Playback stops when the reader goes away (onDisappear).
    // 3.3 (scope item 1): listening is a Plus feature — the button is
    // a supporter's; everyone else gets the Plus row below instead.
    @StateObject private var audioPlayer = StoryAudioPlayer()

    private var canReadAloud: Bool {
        flags.readAloud && article.audioURL != nil && membership.isSupporter
    }
    /// The story has narration and the flag is on, but the reader is
    /// not a supporter: show the Plus row where listening is offered.
    private var showsListenPlusRow: Bool {
        flags.readAloud && article.audioURL != nil && !membership.isSupporter
    }
    /// 3.3 (offline saves): a saved story's downloaded narration plays
    /// from disk; everything else streams the feed's audioUrl.
    private var effectiveAudioURL: URL? {
        OfflineStoryStore.localAudioURL(forArticleID: article.id) ?? article.audioURL
    }
    private var isAudioBarShowing: Bool { audioPlayer.loadedStoryID == article.id }

    /// The story's transcript, wherever the feed put it: this article
    /// entry first, then the matching video entry.
    private var transcriptSource: (text: String?, url: URL?) {
        if article.transcript != nil || article.transcriptURL != nil {
            return (article.transcript, article.transcriptURL)
        }
        if let videoID = article.videoID,
           let video = store.videos.first(where: { $0.id == videoID }) {
            return (video.transcript, video.transcriptURL)
        }
        return (nil, nil)
    }
    private var hasTranscript: Bool {
        transcriptSource.text != nil || transcriptSource.url != nil
    }

    // 3.1: Apple Pencil annotation for this story — the drawing is
    // kept per story (see PencilDrawingStore below).
    @State private var isAnnotating = false
    @State private var drawing = PKDrawing()
    @State private var didLoadDrawing = false
    @State private var hasSavedDrawing = false
    @State private var showClearDrawingConfirm = false
    @StateObject private var canvasHandle = PencilCanvasHandle()

    private var drawingKey: String { PencilDrawingStore.key(forStoryID: article.id) }

    var body: some View {
        ZStack {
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
                if hasTranscript {
                    TranscriptSectionView(inlineText: transcriptSource.text,
                                          remoteURL: transcriptSource.url)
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
                // 3.3: where a non-supporter learns listening exists —
                // the story HAS narration, it is a Plus extra.
                if showsListenPlusRow {
                    NavigationLink {
                        SupportView()
                    } label: {
                        Label(L("Listen to this story — with AI Tech Update Plus"), systemImage: "speaker.wave.2.fill")
                            .font(.headline)
                            .foregroundColor(Color.accentText)
                    }
                    .accessibilityLabel("Listen to this story with AI Tech Update Plus")
                }
                // 3.1: report an issue with this story — the report
                // carries the story's id, and opens on the "content"
                // category.
                NavigationLink {
                    ReportIssueView(storyID: article.id, initialCategory: "content")
                } label: {
                    Label(L("Report an issue with this story"), systemImage: "exclamationmark.bubble")
                        .font(.headline)
                        .foregroundColor(Color.accentText)
                }
                .accessibilityLabel("Report an issue with this story")
            }
            .padding()
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            }
            .scrollDisabled(isAnnotating)
            if isAnnotating {
                PencilCanvasView(drawing: $drawing, handle: canvasHandle)
            }
        }
        .background(BrandBackground())
        // Apple Pencil double-tap / squeeze toggles this story's
        // bookmark (iPad only; the attacher is inert elsewhere).
        .background(PencilInteractionAttacher(onGesture: { bookmarks.toggleArticle(article.id) }, onSqueeze: { toggleAnnotating() }))
        .navigationTitle(L("Article"))
        .navigationBarTitleDisplayMode(.inline)
        // While annotating, the tab bar gives way to the drawing
        // tools (see annotateBar below). The visibility is a pure
        // function of isAnnotating, so every exit path restores the
        // tab bar: toggling Annotate off, Done in the bar, the
        // Pencil squeeze — and navigating away removes the modifier
        // with the view. In the notification sheet there is no tab
        // bar, so this is a no-op there.
        .toolbar(isAnnotating ? .hidden : .visible, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: article.videoURL ?? Channel.websiteURL, subject: Text(article.title),
                    message: Text("\(article.title) — via AI Tech Update")) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share this story")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    toggleAnnotating()
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "pencil.tip")
                        if hasSavedDrawing {
                            Circle()
                                .fill(Color.brandLime)
                                .frame(width: 7, height: 7)
                                .offset(x: 3, y: -3)
                        }
                    }
                }
                .accessibilityLabel(L(isAnnotating ? "Done annotating" : "Annotate"))
            }
            if canReadAloud {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if let url = effectiveAudioURL {
                            audioPlayer.toggle(storyID: article.id, url: url, title: article.title)
                        }
                    } label: {
                        Image(systemName: audioPlayer.isPlaying && isAudioBarShowing
                              ? "pause.fill" : "speaker.wave.2.fill")
                    }
                    .accessibilityLabel(L(audioPlayer.isPlaying && isAudioBarShowing
                                          ? "Pause reading" : "Read aloud"))
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if isAnnotating {
                annotateBar
            } else if isAudioBarShowing {
                ReadAloudBar(player: audioPlayer) {
                    audioPlayer.stop()
                }
            }
        }
        .confirmationDialog(L("Clear this drawing?"), isPresented: $showClearDrawingConfirm, titleVisibility: .visible) {
            Button(L("Clear Drawing"), role: .destructive) {
                drawing = PKDrawing()
                PencilDrawingStore.save(drawing, key: drawingKey)
                hasSavedDrawing = false
            }
            Button(L("Cancel"), role: .cancel) {}
        }
        .onAppear {
            hasSavedDrawing = PencilDrawingStore.hasDrawing(drawingKey)
        }
        .onDisappear {
            saveDrawing()
            // Read Aloud never follows the user out of the story.
            audioPlayer.stop()
        }
    }

    /// Entering annotation loads this story's saved drawing; leaving
    /// it (Done, the Annotate button again, or navigating away) saves.
    private func toggleAnnotating() {
        if isAnnotating {
            saveDrawing()
            isAnnotating = false
        } else {
            drawing = PencilDrawingStore.load(drawingKey)
            didLoadDrawing = true
            isAnnotating = true
        }
    }

    private func saveDrawing() {
        guard didLoadDrawing else { return }
        PencilDrawingStore.save(drawing, key: drawingKey)
        hasSavedDrawing = PencilDrawingStore.hasDrawing(drawingKey)
    }

    /// The bar shown while annotating: the on-screen-markup caption,
    /// Undo and Clear for the canvas, and Done to save and scroll on.
    /// While annotating the tab bar is hidden (see the body), so this
    /// bar owns the bottom of the screen: the three actions spread
    /// evenly across the full width with roomier padding instead of
    /// the strip that used to share the bottom with the tab bar.
    private var annotateBar: some View {
        VStack(spacing: 10) {
            Text(L("Drawings mark up what's on screen — scrolling is paused while you annotate."))
                .font(.caption)
                .foregroundColor(.secondaryText)
                .multilineTextAlignment(.center)
            HStack(spacing: 0) {
                Button {
                    canvasHandle.undo()
                } label: {
                    Label(L("Undo"), systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity)
                }
                Button(role: .destructive) {
                    showClearDrawingConfirm = true
                } label: {
                    Label(L("Clear"), systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                Button {
                    toggleAnnotating()
                } label: {
                    Text(L("Done"))
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
            }
            .foregroundColor(.accentText)
        }
        .padding(.horizontal)
        .padding(.top, 12)
        .padding(.bottom, 18)
        .background(Color.cardBackground)
    }
}

// MARK: - Apple Pencil canvas & storage

/// One PencilKit canvas used by both story annotation (above) and the
/// Pencil Notes pad (ContentView.swift): the system tool picker, and
/// input from Pencil and finger alike.
struct PencilCanvasView: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    var handle: PencilCanvasHandle
    var onDrawingChange: (() -> Void)? = nil

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawing = drawing
        canvas.delegate = context.coordinator
        handle.canvasView = canvas
        let picker = PKToolPicker()
        picker.addObserver(canvas)
        context.coordinator.toolPicker = picker
        DispatchQueue.main.async {
            picker.setVisible(true, forFirstResponder: canvas)
            canvas.becomeFirstResponder()
        }
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        context.coordinator.parent = self
        if canvas.drawing.dataRepresentation() != drawing.dataRepresentation() {
            context.coordinator.isApplyingDrawing = true
            canvas.drawing = drawing
            context.coordinator.isApplyingDrawing = false
        }
    }

    static func dismantleUIView(_ canvas: PKCanvasView, coordinator: Coordinator) {
        coordinator.toolPicker?.setVisible(false, forFirstResponder: canvas)
        coordinator.toolPicker?.removeObserver(canvas)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var parent: PencilCanvasView
        var toolPicker: PKToolPicker?
        var isApplyingDrawing = false

        init(_ parent: PencilCanvasView) { self.parent = parent }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isApplyingDrawing else { return }
            parent.drawing = canvasView.drawing
            parent.onDrawingChange?()
        }
    }
}

/// Lets the SwiftUI toolbars reach the canvas's undo manager.
final class PencilCanvasHandle: ObservableObject {
    weak var canvasView: PKCanvasView?
    func undo() { canvasView?.undoManager?.undo() }
}

/// Drawings kept as PencilKit data in UserDefaults — one per story,
/// plus the single notes-pad drawing. An empty drawing removes its
/// key, so "has a drawing" is simply "the key exists".
enum PencilDrawingStore {
    static let notesKey = "pencil.notesPad"

    static func key(forStoryID id: String) -> String { "pencil.drawing." + id }

    static func load(_ key: String) -> PKDrawing {
        guard let data = UserDefaults.standard.data(forKey: key),
              let drawing = try? PKDrawing(data: data) else { return PKDrawing() }
        return drawing
    }

    static func hasDrawing(_ key: String) -> Bool {
        UserDefaults.standard.data(forKey: key) != nil
    }

    static func save(_ drawing: PKDrawing, key: String) {
        if drawing.strokes.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(drawing.dataRepresentation(), forKey: key)
        }
    }
}

// MARK: - Apple Pencil gestures

/// Attaches a UIPencilInteraction to a background view: on iPad, an
/// Apple Pencil double-tap fires onGesture (bookmark toggle) and a
/// Pencil Pro squeeze fires onSqueeze (annotation toggle). Built only
/// on iPad; silently absent everywhere else.
struct PencilInteractionAttacher: UIViewRepresentable {
    var onGesture: () -> Void
    var onSqueeze: () -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { return view }
        // UIPencilInteraction(delegate:) is iOS 17.5+ in the current
        // SDK, so the interaction is only attached there — the squeeze
        // gesture needs 17.5 anyway. Older systems simply get no
        // pencil gestures; everything else in the reader is unchanged.
        if #available(iOS 17.5, *) {
            let interaction = UIPencilInteraction(delegate: context.coordinator)
            view.addInteraction(interaction)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onGesture = onGesture
        context.coordinator.onSqueeze = onSqueeze
    }

    func makeCoordinator() -> Coordinator { Coordinator(onGesture: onGesture, onSqueeze: onSqueeze) }

    final class Coordinator: NSObject, UIPencilInteractionDelegate {
        var onGesture: () -> Void
        var onSqueeze: () -> Void

        init(onGesture: @escaping () -> Void, onSqueeze: @escaping () -> Void) {
            self.onGesture = onGesture
            self.onSqueeze = onSqueeze
        }

        /// Double-tap on iOS 17.0–17.4 (superseded by didReceiveTap
        /// below on 17.5+, where only the newer call is delivered).
        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
            onGesture()
        }

        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction,
                               didReceiveTap tap: UIPencilInteraction.Tap) {
            onGesture()
        }

        /// Pencil Pro squeeze — fire once, as the squeeze ends.
        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction,
                               didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            if squeeze.phase == .ended {
                onSqueeze()
            }
        }
    }
}

// MARK: - Transcript (3.3, Plus — scope item 8)

/// A story's transcript, shown in the article reader and on the video
/// page. The text comes from the feed: inline in the story's
/// `transcript` field, or as a plain-text file at its `transcriptUrl`
/// (fetched on first expansion). Transcripts are a Plus feature: a
/// supporter taps to expand and read; everyone else gets one honest
/// row saying so, linking to the Plus screen. Callers only place this
/// view when the story actually carries a transcript — no section for
/// a transcript that isn't there.
struct TranscriptSectionView: View {
    @EnvironmentObject private var membership: MembershipStore
    let inlineText: String?
    let remoteURL: URL?

    @State private var isExpanded = false
    @State private var fetchedText: String?
    @State private var fetchFailed = false

    private var text: String? { inlineText ?? fetchedText }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if membership.isSupporter {
                Button {
                    isExpanded.toggle()
                    if isExpanded { Task { await fetchIfNeeded() } }
                } label: {
                    HStack(spacing: 8) {
                        Label(L("Transcript"), systemImage: "doc.text")
                            .font(.headline)
                            .foregroundColor(Color.accentText)
                        Spacer()
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption)
                            .foregroundColor(.secondaryText)
                    }
                }
                .accessibilityLabel(L(isExpanded ? "Hide transcript" : "Show transcript"))
                if isExpanded {
                    if let text {
                        Text(text)
                            .font(.body)
                            .foregroundColor(.primaryText)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                    } else if fetchFailed {
                        Text(L("The transcript couldn't be loaded. Check your connection and try again."))
                            .font(.subheadline)
                            .foregroundColor(.secondaryText)
                    } else {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(L("Loading transcript…"))
                                .font(.subheadline)
                                .foregroundColor(.secondaryText)
                        }
                    }
                }
            } else {
                NavigationLink {
                    SupportView()
                } label: {
                    Label(L("Read the transcript — with AI Tech Update Plus"), systemImage: "doc.text")
                        .font(.headline)
                        .foregroundColor(Color.accentText)
                }
                .accessibilityLabel("Read the transcript with AI Tech Update Plus")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Fetches the transcript file once, when the section is first
    /// expanded. Inline text needs no fetch. Only https URLs are
    /// followed (the feed mapping already validates them; this is the
    /// belt to that suspender, for pinned offline copies).
    private func fetchIfNeeded() async {
        guard inlineText == nil, fetchedText == nil, !fetchFailed,
              let remoteURL, remoteURL.scheme == "https" else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: remoteURL)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  !data.isEmpty else {
                fetchFailed = true
                return
            }
            fetchedText = String(decoding: data, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if fetchedText?.isEmpty == true { fetchFailed = true }
        } catch {
            fetchFailed = true
        }
    }
}
