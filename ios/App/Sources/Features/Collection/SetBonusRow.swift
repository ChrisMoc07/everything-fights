import SwiftUI
import EverythingFightsKit

/// Under each set: the bonus for owning one of everything, and the button once it's yours.
struct SetBonusRow: View {
    @Environment(AppModel.self) private var model
    let bonus: SetBonus
    @State private var burst = 0

    private let gold = Color(hex: "#E8A400")

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: bonus.claimed ? "checkmark.seal.fill" : "gift.fill")
                .foregroundStyle(bonus.claimed ? Theme.positive : gold)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(.subheadline, design: .rounded).weight(.bold))
                Text(detail).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
            Spacer()
            if bonus.claimable {
                Button {
                    Task { if await model.claim(bonus) != nil { burst += 1 } }
                } label: {
                    Text("Claim").font(.footnote.weight(.heavy))
                }
                .buttonStyle(GlowButtonStyle(colors: [gold, Color(hex: "#FF8A3D")]))
                .frame(width: 96)
                .payoutOrigin("set-\(bonus.id)")
            }
        }
        .padding(12)
        .background(gold.opacity(bonus.claimable ? 0.14 : 0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            ParticleBurst(color: gold, count: 30, seed: "set-\(bonus.id)-\(burst)", duration: 0.9)
                .id(burst)
                .opacity(burst > 0 ? 1 : 0)
                .allowsHitTesting(false)
        }
    }

    private var title: String {
        if bonus.claimed { return "Set bonus collected" }
        if bonus.claimable { return "Set complete: \(bonus.reward) coins" }
        return "Own all \(bonus.total) for \(bonus.reward) coins"
    }

    private var detail: String {
        if bonus.claimed || bonus.claimable { return "You own one of every fighter here." }
        let names = bonus.missing.compactMap { model.catalog.type($0)?.name }
        return "Need: " + names.joined(separator: ", ")
    }
}
