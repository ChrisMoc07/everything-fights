import SwiftUI
import EverythingFightsKit

/// The app's single source of state. Views read it; everything that changes the game goes
/// through here, gets saved to disk right away, and is synced with the server when signed in.
@MainActor
@Observable
final class AppModel {
    let catalog: Catalog
    private(set) var state: GameState
    private(set) var me: Me?
    private(set) var isSyncing = false
    private(set) var lastSyncMessage: String?
    private(set) var claimsLeftToday: Int?

    var serverURL: String

    func saveServerURL() {
        serverURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(serverURL, forKey: "serverURL")
    }

    private(set) var token: String?
    let photos: PhotoStore
    private let store: FileStore
    private let scanner = VisionScanner()
    private let pipeline: ScanPipeline
    var flavorUsesModel: Bool

    init(directory: URL? = nil) {
        let catalog: Catalog
        do { catalog = try Catalog.bundled() } catch { fatalError("bundled catalog missing: \(error)") }
        self.catalog = catalog
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        store = FileStore(directory: base)
        photos = PhotoStore(directory: base)
        state = (try? store.load()) ?? GameState()
        serverURL = UserDefaults.standard.string(forKey: "serverURL") ?? "http://localhost:3000"
        token = Keychain.get("token")
        let primary = FlavorFactory.primary()
        flavorUsesModel = primary != nil
        pipeline = ScanPipeline(catalog: catalog, flavor: ResilientFlavorSource(primary: primary))
    }

    var isSignedIn: Bool { token != nil }
    var book: CollectionBook { CollectionBook(catalog: catalog, cards: state.cards, ownedUnits: state.ownedUnits) }
    var scansLeftToday: Int { state.allowance.remaining(on: Date()) }
    var todaysTheme: FighterSet { DailyTheme.set(on: Date(), catalog: catalog) }

    private var api: APIClient? {
        guard let url = URL(string: serverURL) else { return nil }
        return APIClient(transport: URLSessionTransport(baseURL: url), token: token)
    }

    private func save() {
        do { try store.save(state) } catch { lastSyncMessage = "Couldn't save: \(error.localizedDescription)" }
    }

    // MARK: - Scanning

    /// Photo in, result out. Failed scans keep nothing and don't use a scan.
    func scan(_ image: UIImage) async -> ScanResult {
        let photoName = try? photos.save(image)
        let analysis: VisionScanner.Analysis
        do {
            analysis = try await scanner.analyze(image)
        } catch {
            photos.delete(photoName)
            return .unknown(topLabels: [])
        }
        let (result, newState) = await pipeline.process(labels: analysis.labels, containsPeopleOrText: analysis.peopleOrText,
                                                        photoFilename: photoName, state: state)
        state = newState
        save()
        if case .card = result {
            if isSignedIn { Task { await sync() } }
        } else {
            photos.delete(photoName)
        }
        return result
    }

    /// For tests and the simulator: run the pipeline on labels directly.
    func scan(labels: [ClassifierLabel], peopleOrText: Bool = false) async -> ScanResult {
        let (result, newState) = await pipeline.process(labels: labels, containsPeopleOrText: peopleOrText, photoFilename: nil, state: state)
        state = newState
        save()
        return result
    }

    // MARK: - Account and sync

    func signIn(playerID: String) async {
        guard let url = URL(string: serverURL) else { lastSyncMessage = "That server address isn't valid."; return }
        do {
            let login = try await APIClient(transport: URLSessionTransport(baseURL: url)).devLogin(playerId: playerID)
            token = login.token
            Keychain.set(login.token, for: "token")
            state.playerID = login.playerId
            save()
            await sync()
        } catch {
            lastSyncMessage = describe(error)
        }
    }

    func signOut() {
        token = nil
        Keychain.set(nil, for: "token")
        me = nil
        claimsLeftToday = nil
    }

    func sync() async {
        guard let api, isSignedIn, !isSyncing else { return }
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

    func describe(_ error: Error) -> String {
        switch error as? APIError {
        case .rejected(_, let code)?: return "Refused: \(code.replacingOccurrences(of: "_", with: " ").lowercased())."
        case .unreachable?: return "Can't reach the server at \(serverURL)."
        case .unauthorized?: return "Signed out. Sign in again."
        case .decoding?: return "Unexpected answer from the server."
        case nil: return error.localizedDescription
        }
    }

    // MARK: - Market

    func market(_ market: String) async -> MarketSnapshot? {
        try? await api?.market(market)
    }

    /// Online orders go out right away. Offline ones become drafts the player confirms later.
    func placeOrder(market: String, side: Side, price: Int, quantity: Int) async {
        _ = state.placeOrder(market: market, side: side, price: price, quantity: quantity, online: isSignedIn)
        save()
        await sync()
    }

    func cancelOrder(_ id: String) async {
        state.cancelOrder(id)
        save()
        await sync()
    }

    func confirmDraft(_ id: UUID) async {
        state.confirmDraft(id)
        save()
        await sync()
    }

    func discardDraft(_ id: UUID) {
        state.discardDraft(id)
        save()
    }

    // MARK: - Battles

    /// Owned fighter types, rarest first.
    var ownedTypes: [FighterType] {
        catalog.types.filter { (state.ownedUnits[$0.id] ?? 0) > 0 }.sorted { $0.tier > $1.tier }
    }

    func battle(team: [FighterType], opponentSeed: String) -> (opponents: [FighterTemplate], result: BattleEngine.Result) {
        let mine = team.map { FighterTemplate(type: $0, catalog: catalog) }
        let foes = Opponents.team(seed: opponentSeed, size: mine.count, catalog: catalog)
        let result = BattleEngine(catalog: catalog).fight(left: mine, right: foes, seed: SeededRandom.fnv1a(opponentSeed))
        return (foes, result)
    }

    func resetLocalData() {
        for c in state.cards { photos.delete(c.photoFilename) }
        state = GameState()
        save()
    }
}
