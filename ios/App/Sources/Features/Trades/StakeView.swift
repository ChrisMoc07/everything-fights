import SwiftUI
import EverythingFightsKit

/// One side of a deal: fighter tokens with counts, plus coins.
struct StakeView: View {
    @Environment(AppModel.self) private var model
    let stake: Stake
    var size: CGFloat = 34

    var body: some View {
        let fighters = stake.fighters.sorted { $0.key < $1.key }.filter { $0.value > 0 }
        HStack(spacing: 6) {
            ForEach(fighters, id: \.key) { id, n in
                if let t = model.catalog.type(id) {
                    FighterToken(type: t, catalog: model.catalog, size: size)
                        .overlay(alignment: .bottomTrailing) {
                            if n > 1 {
                                Text("×\(n)")
                                    .font(.system(size: 10, weight: .black, design: .rounded))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(.black.opacity(0.7), in: Capsule())
                                    .offset(x: 4, y: 4)
                            }
                        }
                }
            }
            if stake.coins > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "circle.hexagongrid.fill").foregroundStyle(Color(hex: "#E8A400"))
                    Text("\(stake.coins)").font(.system(.subheadline, design: .rounded).weight(.heavy).monospacedDigit())
                }
            }
            if stake.isEmpty {
                Text("Nothing").font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stake.describe(model.catalog))
    }
}
