import SwiftUI
import EverythingFightsKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            ScanView()
                .tabItem { Label("Scan", systemImage: "camera.viewfinder") }
                .tag(0)
            CollectionView()
                .tabItem { Label("Collection", systemImage: "square.grid.3x3.fill") }
                .badge(model.state.newTypeCount)
                .tag(1)
            BattleView()
                .tabItem { Label("Battle", systemImage: "bolt.fill") }
                .tag(2)
            MarketView()
                .tabItem { Label("Market", systemImage: "chart.line.uptrend.xyaxis") }
                .badge(model.offers.waiting.count)
                .tag(3)
            ProfileView()
                .tabItem { Label("You", systemImage: "person.crop.circle.fill") }
                .badge(model.quests.filter { !$0.done }.count)
                .tag(4)
        }
        .tint(Theme.accent)
        .onChange(of: tab) { _, _ in
            Haptics.shared.selection()
            SoundPlayer.shared.play(.tap, volume: 0.35)
        }
        .onAppear { if model.isDemo { tab = model.route.tab } }
        .onChange(of: model.deepLink) { _, link in
            guard let link else { return }
            // the Market tab opens Trades, the Scan tab opens the inbox
            tab = link == .offers ? 3 : 0
        }
        .overlay(alignment: .top) { ToastOverlay() }
        .overlay { CoinFlightOverlay() }
        .fullScreenCover(isPresented: Binding(get: { !model.state.onboarded }, set: { _ in })) {
            OnboardingView()
        }
    }
}
