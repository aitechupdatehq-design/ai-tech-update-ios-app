import Foundation
import Combine
import CarPlay

// MARK: - CarPlay read-outs (story narration in the car)
//
// The driving companion to Read Aloud: when the phone connects to
// CarPlay, this scene offers the stories that have a Chip narration
// (the feed's "audioUrl", feed v4) as a simple list. Tapping a story
// plays it through the same StoryAudioPlayer the phone reader uses,
// and the standard CarPlay Now Playing screen — driven by the
// player's MPNowPlayingInfoCenter / MPRemoteCommandCenter support —
// provides play/pause and progress. Nothing here synthesizes audio:
// the MP3s are generated once at publish time, exactly as on the
// phone.
//
// Ships dark with the rest of the feature: the whole interface is
// gated on the same remote `readAloud` feature flag as the reader's
// speaker button. While the flag is off, the list shows a single
// inert row instead of stories.
//
// ENTITLEMENT: CarPlay only delivers this scene once Apple grants
// the app the CarPlay Audio entitlement
// (com.apple.developer.carplay-audio) and the provisioning profile
// includes it. The entitlement key is deliberately NOT in
// AITechUpdate.entitlements yet — adding it before the grant would
// fail signing against every current profile. See CARPLAY.md in
// ~/workspace/3.1-build/ for the request steps and the one-line
// entitlements change that follows approval.

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {

    private var interfaceController: CPInterfaceController?
    private var listTemplate: CPListTemplate?

    /// The CarPlay scene gets its own store/flags/player instances.
    /// ContentStore self-loads the same way it does for the phone UI
    /// (bundled data, then the on-device feed cache, then a live
    /// refresh), so the car list matches what the phone would show.
    private let store = ContentStore()
    private let flags = FeatureFlags()
    private let player = StoryAudioPlayer()

    private var cancellables: Set<AnyCancellable> = []

    // MARK: Scene lifecycle

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController

        let template = CPListTemplate(title: "Listen", sections: [Self.placeholderSection(text: "Loading narrated stories…")])
        listTemplate = template
        interfaceController.setRootTemplate(template, animated: true, completion: nil)

        // Rebuild whenever the inputs change: the feed arriving, the
        // flag flipping, or playback starting/stopping (the playing
        // row carries the system's "now playing" bars).
        store.$articles
            .sink { [weak self] _ in self?.rebuildList() }
            .store(in: &cancellables)
        flags.$current
            .sink { [weak self] _ in self?.rebuildList() }
            .store(in: &cancellables)
        player.$isPlaying
            .sink { [weak self] _ in self?.rebuildList() }
            .store(in: &cancellables)
        player.$loadedStoryID
            .sink { [weak self] _ in self?.rebuildList() }
            .store(in: &cancellables)

        rebuildList()

        // The cached flag value already gated the first list; fetch
        // the live one so a flag flipped since the last phone launch
        // takes effect here too.
        Task { await flags.refresh() }
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        // Unplugged: stop the narration rather than letting it carry
        // on through the phone's speakers.
        player.stop()
        cancellables.removeAll()
        listTemplate = nil
        self.interfaceController = nil
    }

    // MARK: List building

    /// Stories that can be read out: feed stories carrying a
    /// narration URL. Bundled data never has one, so before the feed
    /// or its cache lands this is empty and the list shows its
    /// loading row.
    private var narratedStories: [Article] {
        store.articles.filter { $0.audioURL != nil }
    }

    private func rebuildList() {
        guard let listTemplate else { return }

        guard flags.readAloud else {
            // Feature off: ship dark, exactly like the phone UI.
            listTemplate.updateSections([Self.placeholderSection(text: "Story narration is not available yet")])
            return
        }

        let stories = narratedStories
        guard !stories.isEmpty else {
            let text = store.isUsingFeed ? "No narrated stories yet" : "Loading narrated stories…"
            listTemplate.updateSections([Self.placeholderSection(text: text)])
            return
        }

        let items: [CPListItem] = stories.map { article in
            let item = CPListItem(text: article.title,
                                  detailText: article.byline,
                                  image: nil,
                                  accessoryImage: nil,
                                  accessoryType: .disclosureIndicator)
            item.isPlaying = (player.loadedStoryID == article.id) && player.isPlaying
            item.handler = { [weak self] _, completion in
                self?.play(article)
                completion()
            }
            return item
        }
        listTemplate.updateSections([CPListSection(items: items, header: "Narrated Stories", sectionIndexTitle: nil)])
    }

    private static func placeholderSection(text: String) -> CPListSection {
        let item = CPListItem(text: text, detailText: nil, image: nil, accessoryImage: nil, accessoryType: .none)
        item.isEnabled = false
        return CPListSection(items: [item])
    }

    // MARK: Playback

    private func play(_ article: Article) {
        guard let url = article.audioURL else { return }
        player.play(storyID: article.id, url: url, title: article.title)
        // The standard Now Playing screen: its controls are driven
        // by the player's remote-command handlers, and its title and
        // progress by the now-playing info the player publishes.
        if let interfaceController,
           interfaceController.topTemplate !== CPNowPlayingTemplate.shared {
            interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
        }
    }
}
