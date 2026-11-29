import WidgetKit
import SwiftUI

// MARK: - AI Tech Update widget

/// Home-screen widget (small + medium): the newest story from the shared
/// content feed, under the channel name and tagline. It reads the App
/// Group suite the app writes on every feed refresh (see SharedData,
/// compiled into both targets) — no networking of its own.

struct LatestStoryEntry: TimelineEntry {
    let date: Date
    let title: String
    let storyDate: String
}

struct LatestStoryProvider: TimelineProvider {
    private func currentEntry() -> LatestStoryEntry {
        if let latest = SharedData.latestStory() {
            return LatestStoryEntry(date: Date(), title: latest.title, storyDate: latest.date)
        }
        return LatestStoryEntry(
            date: Date(),
            title: "The latest Apple and AI stories, explained plainly.",
            storyDate: ""
        )
    }

    func placeholder(in context: Context) -> LatestStoryEntry {
        LatestStoryEntry(date: Date(), title: "Apple's next big story, explained", storyDate: "")
    }

    func getSnapshot(in context: Context, completion: @escaping (LatestStoryEntry) -> Void) {
        completion(currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LatestStoryEntry>) -> Void) {
        let entry = currentEntry()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date())
            ?? Date().addingTimeInterval(30 * 60)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

struct AITechUpdateWidgetView: View {
    var entry: LatestStoryEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("AI TECH UPDATE")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(Color(red: 191 / 255, green: 1, blue: 60 / 255))
            Text("no hype, no fluff")
                .font(.caption2)
                .foregroundColor(.gray)
            Spacer(minLength: 2)
            Text(entry.title)
                .font(family == .systemSmall ? .subheadline : .headline)
                .fontWeight(.semibold)
                .foregroundColor(.white)
                .lineLimit(family == .systemSmall ? 4 : 3)
            if !entry.storyDate.isEmpty {
                Text(entry.storyDate)
                    .font(.caption2)
                    .foregroundColor(.gray)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(4)
    }
}

@main
struct AITechUpdateWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AITechUpdateWidget", provider: LatestStoryProvider()) { entry in
            AITechUpdateWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    Color(red: 8 / 255, green: 20 / 255, blue: 42 / 255)
                }
        }
        .configurationDisplayName("AI Tech Update")
        .description("The latest story from AI Tech Update.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
