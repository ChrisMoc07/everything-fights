import SwiftUI
import EverythingFightsKit

/// League crest: a shield in the league's color with a soft glow.
struct LeagueBadge: View {
    let league: League
    var size: CGFloat = 54

    var body: some View {
        let c = Color(hex: league.color)
        ZStack {
            Image(systemName: "shield.fill")
                .font(.system(size: size, weight: .black))
                .foregroundStyle(LinearGradient(colors: [c, c.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                .shadow(color: c.opacity(0.7), radius: size * 0.3)
            Text(String(league.name.prefix(1)))
                .font(Theme.display(size * 0.42))
                .foregroundStyle(.white)
                .offset(y: -size * 0.04)
        }
        .accessibilityLabel("\(league.name) league")
    }
}
