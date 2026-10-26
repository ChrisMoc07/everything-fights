import SwiftUI
import EverythingFightsKit

/// The one place game state lives. Views read it, every change goes through it, gets saved
/// right away, and syncs with the server when you're signed in.
///
/// Split across files by area (AppModel+Market, +Arena...). Properties are only written from
/// those files, never from views.
@MainActor
@Observable
final class AppModel {
    let catalog: Catalog
    let photos: PhotoStore
    let store: FileStore
    let scanner = VisionScanner()
    let pipeline: ScanPipeline
    /// `-demo YES` at launch: a full offline game for screenshots.
    let isDemo: Bool
    let route: DemoRoute

    var state: GameState
    var token: String?
    var serverURL: String
    var flavorUsesModel: Bool

    // from the server
    var me: Me?
    var isSyncing = false
    var lastSyncMessage: String?
    var claimsLeftToday: Int?
    var marketList: [MarketSummary] = []
    var leaderboard: Leaderboard?
    var daily: DailyStatus?
    var activity: [ActivityItem] = []
    var arena: ArenaProfile?
    var arenaOpponents: [ArenaOpponent] = []
    var arenaBoard: ArenaLeaderboard?
    var arenaError: String?
    var season: SeasonStatus?
    var offers = OfferInbox()
    var offerError: String?
    var setBonuses: [SetBonus] = []
    /// Apple said yes but this is a new account: waiting for the player to pick a name.
    var pendingApple: PendingAppleSignIn?
    /// Set when a notification is tapped; RootView takes you there and clears it.
    var deepLink: DeepLink?
    var notificationsAllowed = false

    // celebrations waiting to show
    var toasts: [Toast] = []
    var payouts: [Payout] = []
    /// Where coin-earning buttons are on screen. Not observed: it changes as views scroll.
    @ObservationIgnored var payoutOrigins: [String: CGRect] = [:]
    var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
    var lastScanRewards: [Reward] = []

    // settings
    var hapticsOn: Bool
    var soundOn: Bool
    var battleSpeed: Double

    init(directory: URL? = nil, demo: Bool = UserDefaults.standard.bool(forKey: "demo")) {
        let catalog: Catalog
        do { catalog = try Catalog.bundled() } catch { fatalError("bundled catalog missing: \(error)") }
        self.catalog = catalog
        isDemo = demo
        route = demo ? .fromLaunchArguments() : DemoRoute()

        // demo mode gets a throwaway folder so it never touches the real save
        let base = demo
            ? FileManager.default.temporaryDirectory.appendingPathComponent("demo-\(UUID().uuidString)")
            : directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        if demo { try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true) }
        store = FileStore(directory: base)
        photos = PhotoStore(directory: base)
        state = demo ? DemoData.state(catalog: catalog) : ((try? store.load()) ?? GameState())

        let defaults = UserDefaults.standard
        serverURL = defaults.string(forKey: "serverURL") ?? "http://localhost:3000"
        token = Keychain.get("token")
        let primary = FlavorFactory.primary()
        flavorUsesModel = primary != nil
        pipeline = ScanPipeline(catalog: catalog, flavor: ResilientFlavorSource(primary: primary))
        hapticsOn = defaults.object(forKey: "haptics") as? Bool ?? true
        soundOn = defaults.object(forKey: "sound") as? Bool ?? true
        battleSpeed = defaults.object(forKey: "battleSpeed") as? Double ?? 1
        state.progress.refreshQuests(on: Date(), catalog: catalog)
        if demo { loadDemo() }
    }

    private func loadDemo() {
        me = DemoData.me(catalog: catalog, state: state)
        marketList = DemoData.overview(catalog: catalog).markets
        leaderboard = DemoData.leaderboard()
        daily = DemoData.dailyStatus(catalog: catalog)
        activity = DemoData.activity(catalog: catalog)
        arena = DemoData.arenaProfile(catalog: catalog)
        arenaOpponents = DemoData.opponents(catalog: catalog)
        arenaBoard = DemoData.arenaLeaderboard(catalog: catalog)
        season = DemoData.season(catalog: catalog)
        offers = DemoData.offers()
        setBonuses = DemoData.setBonuses(catalog: catalog, state: state)
        lastSyncMessage = "Demo mode: nothing is sent anywhere."
    }

    // MARK: plumbing

    var isSignedIn: Bool { token != nil || isDemo }

    /// nil in demo mode or with a bad server address, so nothing can hit the network by accident.
    var api: APIClient? {
        guard !isDemo, let url = URL(string: serverURL) else { return nil }
        return APIClient(transport: URLSessionTransport(baseURL: url), token: token)
    }

    func save() {
        do { try store.save(state) } catch { lastSyncMessage = "Couldn't save: \(error.localizedDescription)" }
    }

    func describe(_ error: Error) -> String {
        switch error as? APIError {
        case .rejected(_, let code)?:
            return friendlyError(code) ?? "Refused: \(code.replacingOccurrences(of: "_", with: " ").lowercased())."
        case .unreachable?: return "Can't reach the server at \(serverURL)."
        case .unauthorized?: return "Signed out. Sign in again."
        case .decoding?: return "Unexpected answer from the server."
        case nil: return error.localizedDescription
        }
    }

    // MARK: settings

    func setSound(_ on: Bool) {
        soundOn = on
        SoundPlayer.shared.enabled = on
        if on { SoundPlayer.shared.play(.toggle) }
    }

    func setHaptics(_ on: Bool) {
        hapticsOn = on
        Haptics.shared.enabled = on
    }

    func setBattleSpeed(_ speed: Double) {
        battleSpeed = speed
        UserDefaults.standard.set(speed, forKey: "battleSpeed")
    }

    func saveServerURL() {
        serverURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(serverURL, forKey: "serverURL")
    }

    func resetLocalData() {
        guard !isDemo else { return }
        for c in state.cards { photos.delete(c.photoFilename) }
        state = GameState()
        state.onboarded = true
        state.progress.refreshQuests(on: Date(), catalog: catalog)
        save()
    }
}
