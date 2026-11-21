import SwiftUI

/// App shell: four tabs — Home, Watch, Read, About — over one shared
/// ContentStore (bundled data, upgraded to the shared feed when available).
struct ContentView: View {
    @StateObject private var store = ContentStore()

    var body: some View {
        TabView {
            HomeView()
                .tabItem {
                    Label("Home", systemImage: "house.fill")
                }
            WatchView()
                .tabItem {
                    Label("Watch", systemImage: "play.rectangle")
                }
            ReadView()
                .tabItem {
                    Label("Read", systemImage: "book")
                }
            ChannelView()
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
        }
        .tint(Color.brandLime)
        .environmentObject(store)
    }
}
