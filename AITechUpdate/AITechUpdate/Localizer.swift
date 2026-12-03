import Foundation

// MARK: - Interface localisation (English / Canadian French)

/// A deliberately lightweight localiser for the app's interface chrome —
/// tab titles, section headers, Settings rows and common buttons. Content
/// itself (video titles, article text) always comes from the feed and
/// stays in English; only the app's own furniture is translated.
///
/// The lookup key is the English string, so any string not yet in the
/// French table simply shows in English — nothing can ever come up blank.
/// The language choice lives in Settings ("Language": System / English /
/// Français) and is stored in the "appLanguage" user default; views that
/// render localised strings hold that default in @AppStorage so they
/// redraw the moment it changes.
enum Localizer {
    /// "en" or "fr", resolving the System choice from the device language.
    static var languageCode: String {
        switch UserDefaults.standard.string(forKey: "appLanguage") ?? "system" {
        case "en":
            return "en"
        case "fr":
            return "fr"
        default:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.hasPrefix("fr") ? "fr" : "en"
        }
    }

    static func t(_ key: String) -> String {
        guard languageCode == "fr" else { return key }
        return french[key] ?? key
    }

    /// Canadian French translations, keyed by the English source string.
    private static let french: [String: String] = [
        // Tabs and navigation
        "Home": "Accueil",
        "Watch": "Regarder",
        "Read": "Lire",
        "About": "À propos",
        "Settings": "Réglages",
        "Search": "Recherche",
        "Article": "Article",

        // Section headers and subtitles
        "Recent": "Récents",
        "Videos": "Vidéos",
        "Latest Articles": "Derniers articles",
        "The latest from the channel — tap a filter to narrow it down":
            "Les nouveautés de la chaîne — touchez un filtre pour affiner la liste",
        "Quick vertical videos, under a minute":
            "Vidéos verticales rapides, moins d'une minute",
        "Full-length videos from the channel": "Vidéos complètes de la chaîne",
        "Written stories from the website": "Articles du site Web",
        "More Like This": "Contenu semblable",
        "How Stories Are Labelled": "Comment les articles sont étiquetés",
        "Every story carries one of these": "Chaque article porte l'une de ces étiquettes",

        // Filters and categories
        "All": "Tout",
        "Saved": "Enregistrés",
        "News": "Nouvelles",
        "Launches": "Lancements",
        "Rumours": "Rumeurs",
        "Apple Home": "Maison",
        "Software": "Logiciels",
        "Short": "Court",

        // Search
        "Search videos and articles": "Rechercher parmi les vidéos et les articles",
        "Clear search": "Effacer la recherche",
        "No results": "Aucun résultat",
        "Try a different search or category.": "Essayez une autre recherche ou une autre catégorie.",
        "Type to search every video and article on the channel.":
            "Tapez pour chercher parmi toutes les vidéos et tous les articles de la chaîne.",

        // Common buttons and links
        "Share": "Partager",
        "Save": "Enregistrer",
        "Watch on YouTube": "Regarder sur YouTube",
        "Watch the video on YouTube": "Regarder la vidéo sur YouTube",
        "Read the full article": "Lire l'article au complet",
        "Read on the AI Tech Update website": "Lire sur le site Web d'AI Tech Update",
        "Share this story": "Partager cet article",
        "Subscribe on YouTube": "S'abonner sur YouTube",
        "Open the channel": "Ouvrir la chaîne",
        "Visit the website": "Visiter le site Web",
        "Replay the setup walkthrough": "Revoir la visite de configuration",
        "Support the channel": "Soutenir la chaîne",
        "Watch on Apple TV": "Regarder sur l'Apple TV",
        "Start the video, then tap the AirPlay icon":
            "Démarrez la vidéo, puis touchez l'icône AirPlay",

        // Settings — section headers
        "Playback": "Lecture",
        "Appearance": "Apparence",
        "Content": "Contenu",
        "Setup": "Configuration",
        "Support": "Soutien",
        "Notifications": "Notifications",
        "Language": "Langue",

        // Settings — rows
        "Autoplay videos": "Lecture automatique",
        "On: a video starts playing as soon as its page opens. Off: you tap play yourself.":
            "Activé : la vidéo démarre dès l'ouverture de sa page. Désactivé : vous touchez Lecture vous-même.",
        "Festive lights": "Lumières des Fêtes",
        "Dark Mode": "Mode sombre",
        "Festive app icon": "Icône des Fêtes",
        "App Icon": "Icône de l'app",
        "Default": "Par défaut",
        "Festive": "Fêtes",
        "AI Character 1": "Personnage IA 1",
        "AI Character 2": "Personnage IA 2",
        "AI Character 3": "Personnage IA 3",
        "The icon changes on your Home Screen right away.": "L'icône change tout de suite sur votre écran d'accueil.",
        "Quick Settings": "Réglages rapides",
        "More Settings": "Plus de réglages",
        "More": "Plus",
        "Support & About": "Soutien et à propos",
        "Push topics, content details and setup.": "Sujets de notifications, détails du contenu et configuration.",
        "Text size": "Taille du texte",
        "Small": "Petite",
        "System default": "Valeur par défaut du système",
        "Large": "Grande",
        "Extra large": "Très grande",
        "Refresh stories on launch": "Actualiser les articles au lancement",
        "Auto-refresh stories": "Actualiser automatiquement les articles",
        "Refresh stories now": "Actualiser les articles maintenant",
        "Stories in the app": "Articles dans l'application",
        "Source": "Source",
        "Live feed": "Flux en direct",
        "Saved stories": "Articles enregistrés",
        "Last refreshed": "Dernière actualisation",
        "Show the setup walkthrough again": "Revoir la visite de configuration",
        "Membership": "Abonnement de soutien",
        "Supporter — thank you": "Membre soutien — merci!",
        "Not subscribed": "Aucun abonnement",
        "App": "Application",
        "Version": "Version",
        "Channel": "Chaîne",
        "Ask Siri: try 'What's the latest from AI Tech Update'":
            "Demandez à Siri : « Quelle est la nouveauté sur AI Tech Update »",
        "System": "Système",
        "New story alerts": "Alertes de nouveaux articles",
        "Get a notification on this device when a new story appears in the feed.":
            "Recevez une notification sur cet appareil quand un nouvel article paraît dans le flux."
    ]
}

/// Short-hand the views call: `Text(L("Watch"))`.
func L(_ key: String) -> String {
    Localizer.t(key)
}
