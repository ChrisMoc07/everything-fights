import SwiftUI
import EverythingFightsKit

extension AppModel {
    /// Blocks someone: no offers either way. Also clears their open offers from view.
    func block(_ player: String) async {
        if !isDemo {
            guard let api else { return }
            do { try await api.block(player) } catch { offerError = describe(error); return }
        }
        offers = OfferInbox(incoming: offers.incoming.filter { $0.from != player || $0.status != .open },
                            outgoing: offers.outgoing)
        toast("Blocked \(player)", "They can't send you offers", symbol: "hand.raised.fill", color: Theme.negative)
    }

    func report(_ player: String, reason: ReportReason, offerId: Int? = nil) async {
        if !isDemo {
            guard let api else { return }
            do { try await api.report(player, reason: reason, offerId: offerId) } catch { offerError = describe(error); return }
        }
        toast("Report sent", "Thanks. A person will look at it.", symbol: "flag.fill", color: Color(hex: "#7AA2FF"))
    }
}
