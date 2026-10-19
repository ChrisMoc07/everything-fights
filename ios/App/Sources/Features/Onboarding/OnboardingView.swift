import SwiftUI
import EverythingFightsKit

/// Three pages you swipe through on first launch.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var page = 0

    private struct Page {
        let symbol: String
        let title: String
        let body: String
        let colors: [Color]
    }

    private let pages = [
        Page(symbol: "camera.viewfinder", title: "Everything\nfights.",
             body: "Point your camera at a mug, a plant, a pigeon. It becomes a fighter with its own name and moves.",
             colors: [Color(hex: "#FF5A36"), Color(hex: "#FF2D87")]),
        Page(symbol: "sparkles", title: "Find the\nrare ones.",
             body: "30 fighters in 5 sets. Empty slots glow in their rarity color, so you always know what's still out there.",
             colors: [Color(hex: "#8A5CF6"), Color(hex: "#22D3EE")]),
        Page(symbol: "chart.line.uptrend.xyaxis", title: "Battle.\nTrade.",
             body: "Fights are fair: rarity never adds power. Trade fighters with other players on a real order-book market.",
             colors: [Color(hex: "#3DDC84"), Color(hex: "#E8A400")]),
    ]

    var body: some View {
        ZStack {
            AuroraBackground(colors: pages[page].colors + [Color(hex: "#7C5CFF")], intensity: 0.4)
                .animation(.easeInOut(duration: 0.8), value: page)
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { i in
                        let p = pages[i]
                        VStack(alignment: .leading, spacing: 22) {
                            Spacer()
                            Image(systemName: p.symbol)
                                .font(.system(size: 64, weight: .bold))
                                .foregroundStyle(LinearGradient(colors: p.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                .shadow(color: p.colors[0].opacity(0.7), radius: 24)
                                .symbolEffect(.bounce, value: page == i)
                            Text(p.title)
                                .font(Theme.display(52))
                                .lineSpacing(-6)
                                .foregroundStyle(Theme.text)
                            Text(p.body)
                                .font(.system(.title3, design: .rounded))
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Spacer()
                        }
                        .padding(.horizontal, 28)
                        .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                HStack(spacing: 8) {
                    ForEach(pages.indices, id: \.self) { i in
                        Capsule()
                            .fill(i == page ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.2)))
                            .frame(width: i == page ? 26 : 8, height: 8)
                    }
                }
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: page)
                .padding(.bottom, 22)

                Button {
                    Haptics.shared.tap(0.5)
                    if page < pages.count - 1 {
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { page += 1 }
                    } else {
                        model.finishOnboarding()
                    }
                } label: {
                    Text(page < pages.count - 1 ? "Next" : "Start scanning")
                }
                .buttonStyle(GlowButtonStyle(colors: pages[page].colors))
                .padding(.horizontal, 24)
                .padding(.bottom, 12)

                Button("Skip") { model.finishOnboarding() }
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .opacity(page < pages.count - 1 ? 1 : 0)
                    .padding(.bottom, 20)
            }
        }
        .preferredColorScheme(.dark)
    }
}
