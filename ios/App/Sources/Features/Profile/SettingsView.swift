import SwiftUI
import EverythingFightsKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var playerID = ""
    @State private var confirmReset = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Account") {
                if model.isSignedIn {
                    LabeledContent("Player", value: model.state.playerID ?? "?")
                    Button("Sync now") { Task { await model.sync() } }.disabled(model.isSyncing)
                    Button("Sign out", role: .destructive) { model.signOut() }
                } else {
                    TextField("Player name (3-64 letters, numbers, _ or -)", text: $playerID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Sign in to test server") { Task { await model.signIn(playerID: playerID) } }
                        .disabled(playerID.count < 3)
                }
                if let msg = model.lastSyncMessage { Text(msg).font(.caption).foregroundStyle(.secondary) }
            }
            Section {
                TextField("http://192.168.1.20:3000", text: $model.serverURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { model.saveServerURL() }
            } header: {
                Text("Server")
            } footer: {
                Text("Run the server on your computer with HOST=0.0.0.0 and use its Wi-Fi address here.")
            }
            Section("Feel") {
                Toggle("Haptics", isOn: Binding(get: { model.hapticsOn }, set: { model.setHaptics($0) }))
                Toggle("Sound effects", isOn: Binding(get: { model.soundOn }, set: { model.setSound($0) }))
                Picker("Battle speed", selection: Binding(get: { model.battleSpeed }, set: { model.setBattleSpeed($0) })) {
                    Text("1×").tag(1.0)
                    Text("2×").tag(2.0)
                }
            }
            Section("Waiting to send") {
                if model.state.queued.isEmpty && model.state.drafts.isEmpty {
                    Text("Nothing. Everything is synced.").foregroundStyle(.secondary)
                }
                ForEach(model.state.actions.filter(\.isOpen)) { a in
                    VStack(alignment: .leading) {
                        Text(describe(a.kind)).font(.subheadline)
                        Text(a.status == .draft ? "Draft: confirm on the Market tab" : "Queued, \(a.attempts) attempts")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("This phone") {
                LabeledContent("Cards", value: "\(model.state.cards.count)")
                LabeledContent("Scans left today", value: "\(model.scansLeftToday)")
                LabeledContent("Card writer", value: model.flavorUsesModel ? "On-device AI" : "Templates")
                Button("Erase local data", role: .destructive) { confirmReset = true }
            }
            Section("How it works") {
                Text("Photos never leave your phone. Fighters are recognized on-device, and names are written on-device.")
                Text("Trading uses standard units: buying a cactus gives you the cactus fighter, never someone else's photo.")
                Text("Every fighter type has the same stat budget. Rarity is for collecting, not power.")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Erase all cards and photos on this phone?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Erase", role: .destructive) { model.resetLocalData() }
        }
    }

    private func describe(_ k: PendingAction.Kind) -> String {
        switch k {
        case let .claimScan(_, typeID): return "Claim \(model.catalog.type(typeID)?.name ?? typeID)"
        case let .placeOrder(market, side, price, quantity): return "\(side.rawValue.capitalized) \(quantity) \(market) at \(price)"
        case let .cancelOrder(id): return "Cancel order \(id)"
        }
    }
}
