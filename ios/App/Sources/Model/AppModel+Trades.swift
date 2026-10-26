import SwiftUI
import EverythingFightsKit

extension AppModel {
    func refreshOffers() async {
        guard let api, token != nil else { return }
        do {
            offers = try await api.offers()
            offerError = nil
        } catch {
            offerError = describe(error)
        }
    }

    /// Fighters you can put in an offer right now: owned and not locked in a sell order.
    var tradableFighters: [String: Int] {
        var out: [String: Int] = [:]
        for h in me?.holdings ?? [] where h.available > 0 {
            if let id = h.market.components(separatedBy: "_v").first { out[id] = h.available }
        }
        return out
    }

    var coinsAvailable: Int { me?.coins.available ?? 0 }

    /// Last traded price per fighter id, for judging a deal.
    var lastPrices: [String: Int] {
        var out: [String: Int] = [:]
        for m in marketList {
            if let p = m.last, let id = m.market.components(separatedBy: "_v").first { out[id] = p }
        }
        return out
    }

    func fairness(give: Stake, get: Stake) -> Fairness {
        Fairness(youGive: give.value(catalog, prices: lastPrices), youGet: get.value(catalog, prices: lastPrices))
    }

    /// Sends it. Returns true when it went through.
    @discardableResult
    func send(_ draft: OfferDraft) async -> Bool {
        let me = state.playerID ?? DemoData.playerID
        let problems = draft.problems(me: me, coinsAvailable: coinsAvailable, fightersAvailable: tradableFighters)
        guard problems.isEmpty else {
            offerError = Self.words(problems.first!)
            return false
        }
        let to = draft.to.trimmingCharacters(in: .whitespaces)
        if isDemo {
            offers = offers.adding(outgoing: draft.asOffer(id: (offers.outgoing.map(\.id).max() ?? 100) + 1, from: me))
        } else {
            guard let api else { return false }
            do {
                let sent = try await api.sendOffer(to: to, give: draft.give, want: draft.want, note: draft.note, key: UUID().uuidString)
                offers = offers.adding(outgoing: sent.value)
            } catch {
                offerError = describe(error)
                SoundPlayer.shared.play(.error)
                return false
            }
        }
        offerError = nil
        Haptics.shared.success()
        SoundPlayer.shared.play(.coin)
        // the first offer is the moment a "they answered" ping makes sense
        if !hasAskedForNotifications { Task { await askForNotifications() } }
        return true
    }

    func accept(_ offer: TradeOffer) async {
        if isDemo {
            offers = offers.replacing(offer.with(status: .accepted))
        } else {
            guard let api else { return }
            do {
                offers = offers.replacing(try await api.acceptOffer(offer.id).value)
                me = try? await api.me()
                await refreshActivity()
            } catch {
                offerError = describe(error)
                SoundPlayer.shared.play(.error)
                return
            }
        }
        offerError = nil
        Haptics.shared.success()
        SoundPlayer.shared.play(.coin)
        celebrate(state.record(.swapped, catalog: catalog))
        save()
        let gained = offer.view(for: offer.to).youGet.coins
        if gained > 0 {
            demoCredit(gained)
            payout(gained, from: "offer-\(offer.id)")
        }
        toast("Trade done", offer.view(for: offer.to).youGet.describe(catalog), symbol: "arrow.left.arrow.right.circle.fill", color: Theme.positive)
    }

    /// Decline one sent to you, or cancel one you sent.
    func close(_ offer: TradeOffer) async {
        let mine = offer.from == (state.playerID ?? DemoData.playerID)
        if isDemo {
            offers = offers.replacing(offer.with(status: mine ? .canceled : .declined))
            return
        }
        guard let api else { return }
        do {
            offers = offers.replacing(mine ? try await api.cancelOffer(offer.id) : try await api.declineOffer(offer.id))
            offerError = nil
            Haptics.shared.tap(0.4)
        } catch {
            offerError = describe(error)
        }
    }

    static func words(_ p: OfferDraft.Problem) -> String {
        switch p {
        case .noRecipient: return "Who's it for?"
        case .toYourself: return "You can't trade with yourself."
        case .empty: return "Add something to one side."
        case .tooManyFighters: return "Up to \(OfferDraft.maxFightersPerSide) different fighters a side."
        case .noteTooLong: return "Keep the note under \(OfferDraft.maxNote) characters."
        case .cantAffordCoins: return "You don't have that many coins free."
        case .dontOwnFighters: return "You don't have enough of those fighters free."
        }
    }
}

extension AppModel {
    /// Another player's binder. Nil if they don't exist or we're offline.
    func profile(of player: String) async -> PlayerProfile? {
        let id = player.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty else { return nil }
        if isDemo { return DemoData.profile(id, catalog: catalog) }
        guard let api, token != nil else { return nil }
        return try? await api.player(id)
    }
}
