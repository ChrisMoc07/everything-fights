import SwiftUI
import EverythingFightsKit

/// A verified Apple sign-in that still needs a player name.
struct PendingAppleSignIn: Identifiable, Equatable {
    let identityToken: String
    let nonce: String
    let suggestion: String
    var id: String { nonce }
}

extension AppModel {
    private var anonymousAPI: APIClient? {
        URL(string: serverURL).map { APIClient(transport: URLSessionTransport(baseURL: $0)) }
    }

    /// Test servers only (DEV_LOGIN=1).
    func signIn(playerID: String) async {
        guard let api = anonymousAPI else { lastSyncMessage = "That server address isn't valid."; return }
        do {
            let login = try await api.devLogin(playerId: playerID)
            await finishLogin(token: login.token, playerID: login.playerId)
        } catch {
            lastSyncMessage = describe(error)
        }
    }

    /// Apple said yes. Existing players are signed straight in; new ones get the name picker.
    func signInWithApple(_ c: AppleCredential, nonce: String) async {
        guard let api = anonymousAPI else { lastSyncMessage = "That server address isn't valid."; return }
        do {
            let login = try await api.signInWithApple(identityToken: c.identityToken, nonce: nonce, playerId: nil)
            await finishLogin(token: login.token, playerID: login.playerId)
        } catch APIError.rejected(_, "NEEDS_PLAYER_ID") {
            pendingApple = PendingAppleSignIn(identityToken: c.identityToken, nonce: nonce,
                                              suggestion: PlayerName.suggest(from: c.givenName))
        } catch {
            lastSyncMessage = describe(error)
        }
    }

    /// Claims the name for a new Apple account. Returns an error to show, or nil when it worked.
    func finishAppleSignIn(name: String) async -> String? {
        guard let p = pendingApple, let api = anonymousAPI else { return "Start again." }
        guard PlayerName.isValid(name) else { return "3-64 letters, numbers, _ or -." }
        do {
            let login = try await api.signInWithApple(identityToken: p.identityToken, nonce: p.nonce, playerId: name)
            pendingApple = nil
            await finishLogin(token: login.token, playerID: login.playerId)
            return nil
        } catch APIError.rejected(_, "NAME_TAKEN") {
            return "That name's taken."
        } catch APIError.rejected(_, "EXPIRED") {
            pendingApple = nil
            return "That took too long. Sign in again."
        } catch {
            return describe(error)
        }
    }

    /// Is a name free? Nil when we can't tell (offline).
    func nameAvailable(_ name: String) async -> Bool? {
        guard PlayerName.isValid(name) else { return false }
        return try? await anonymousAPI?.checkName(name).available
    }

    private func finishLogin(token newToken: String, playerID: String) async {
        token = newToken
        Keychain.set(newToken, for: "token")
        state.playerID = playerID
        save()
        await sync()
        await refreshDaily()
    }

    func signOut() {
        token = nil
        Keychain.set(nil, for: "token")
        me = nil
        claimsLeftToday = nil
        daily = nil
        activity = []
        arena = nil
        season = nil
        offers = OfferInbox()
        setBonuses = []
    }

    /// Sends whatever's queued, then pulls fresh balances.
    func sync() async {
        guard let api, token != nil, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        let store = self.store
        do {
            let (newState, report) = try await Syncer(api: api, catalog: catalog).run(state) { s in try store.save(s) }
            state = newState
            me = try? await api.me()
            lastSyncMessage = report.stoppedOffline
                ? "Offline. \(state.queued.count) waiting to send."
                : "Synced\(report.accepted > 0 ? ": \(report.accepted) sent" : "")."
        } catch {
            if (error as? APIError) == .unauthorized { signOut() }
            lastSyncMessage = describe(error)
        }
    }

    /// Everything a fresh launch (or pull-to-refresh) needs.
    func refreshAll() async {
        guard !isDemo else { return }
        await sync()
        await refreshMarketList()
        await refreshDaily()
        await refreshActivity()
        await refreshOffers()
        await refreshSetBonuses()
    }
}
