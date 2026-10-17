import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            ScanView()
                .tabItem { Label("Scan", systemImage: "camera.viewfinder") }
            CollectionView()
                .tabItem { Label("Collection", systemImage: "square.grid.3x3.fill") }
            BattleView()
                .tabItem { Label("Battle", systemImage: "bolt.fill") }
            MarketView()
                .tabItem { Label("Market", systemImage: "chart.line.uptrend.xyaxis") }
            ProfileView()
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }
        }
        .tint(Theme.accent)
    }
}
