import SwiftUI
import EverythingFightsKit

/// One offer, from your side: who, what you give, what you get, and what you can do about it.
struct OfferCard: View {
    @Environment(AppModel.self) private var model
    let offer: TradeOffer
    @State private var busy = false

    var body: some View {
        let me = model.state.playerID ?? DemoData.playerID
        let v = offer.view(for: me)
        let tint = statusColor
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: v.incoming ? "tray.and.arrow.down.fill" : "paperplane.fill")
                    .foregroundStyle(tint)
                Text(v.incoming ? "From \(v.other)" : "To \(v.other)")
                    .font(.system(.subheadline, design: .rounded).weight(.heavy))
                    .lineLimit(1)
                Spacer()
                Pill(text: statusText, color: tint)
                if v.incoming { SafetyMenu(player: v.other, offerId: offer.id) }
            }
            HStack(alignment: .top, spacing: 12) {
                side("You give", v.youGive)
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 14, weight: .black))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.top, 22)
                side("You get", v.youGet)
            }
            if !offer.note.isEmpty {
                Text("“\(offer.note)”").font(.footnote.italic()).foregroundStyle(Theme.textSecondary)
            }
            if offer.status == .open {
                FairnessMeter(fairness: model.fairness(give: v.youGive, get: v.youGet))
                HStack(spacing: 10) {
                    if v.incoming {
                        Button { act { await model.close(offer) } } label: { Text("Decline") }
                            .buttonStyle(GlassCapsuleStyle())
                        Button { act { await model.accept(offer) } } label: {
                            if busy { ProgressView().tint(.white) } else { Label("Accept", systemImage: "checkmark") }
                        }
                        .buttonStyle(GlowButtonStyle(colors: [Theme.positive, Color(hex: "#22D3EE")]))
                        .payoutOrigin("offer-\(offer.id)")
                    } else {
                        if let exp = offer.expiresDate {
                            Text("Expires in \(countdown(from: Date(), to: exp))").font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Button { act { await model.close(offer) } } label: { Text("Take back") }
                            .buttonStyle(GlassCapsuleStyle())
                            .frame(width: 130)
                    }
                }
                .disabled(busy)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22, tint: tint)
        .underglow(tint, radius: offer.status == .open && v.incoming ? 14 : 0, opacity: 0.3, period: 2.2)
        .opacity(offer.status == .open || offer.status == .accepted ? 1 : 0.6)
    }

    private func side(_ title: String, _ stake: Stake) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.system(size: 10, weight: .heavy, design: .rounded)).tracking(1.2).foregroundStyle(Theme.textSecondary)
            StakeView(stake: stake)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusText: String {
        switch offer.status {
        case .open: return "Open"
        case .accepted: return "Done"
        case .declined: return "Declined"
        case .canceled: return "Taken back"
        case .expired: return "Expired"
        }
    }

    private var statusColor: Color {
        switch offer.status {
        case .open: return Color(hex: "#7AA2FF")
        case .accepted: return Theme.positive
        case .declined, .canceled, .expired: return Theme.textSecondary
        }
    }

    private func act(_ work: @escaping () async -> Void) {
        Task {
            busy = true
            await work()
            busy = false
        }
    }
}
