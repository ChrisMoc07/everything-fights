import SwiftUI
import EverythingFightsKit

/// A number that pops up over a fighter and floats away.
struct FloatingText: View {
    let item: BattlePlayback.FloatItem
    @State private var up = false

    var body: some View {
        Text(item.text)
            .font(Theme.display(item.big ? 34 : 24))
            .foregroundStyle(item.color)
            .shadow(color: .black.opacity(0.6), radius: 3, y: 2)
            .shadow(color: item.color.opacity(0.7), radius: 10)
            .scaleEffect(up ? 1 : (item.big ? 1.8 : 1.3))
            .offset(x: item.dx, y: up ? -70 : -20)
            .opacity(up ? 0 : 1)
            .onAppear {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { up = false }
                withAnimation(.easeOut(duration: 1.05)) { up = true }
            }
            .allowsHitTesting(false)
    }
}
