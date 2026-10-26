import SwiftUI
import EverythingFightsKit

/// Build an offer: who it's for, what you give, what you want.
struct OfferComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var draft: OfferDraft
    @State private var picking: Bool?   // true = giving, false = wanting
    @State private var sending = false
    @State private var theirs: PlayerProfile?

    var body: some View {
        let me = model.state.playerID ?? DemoData.playerID
        let problems = draft.problems(me: me, coinsAvailable: model.coinsAvailable, fightersAvailable: model.tradableFighters)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(text: "To")
                        TextField("Player name", text: $draft.to)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .padding(12)
                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        if !suggestions.isEmpty {
                            ScrollView(.horizontal) {
                                HStack {
                                    ForEach(suggestions, id: \.self) { name in
                                        Button(name) { draft.to = name }
                                            .font(.caption.weight(.bold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(.white.opacity(0.08), in: Capsule())
                                    }
                                }
                            }
                            .scrollIndicators(.hidden)
                        }
                    }

                    stakeEditor(title: "You give", giving: true, available: model.coinsAvailable)
                    stakeEditor(title: "You want", giving: false, available: nil)

                    if !(draft.give.isEmpty && draft.want.isEmpty) {
                        FairnessMeter(fairness: model.fairness(give: draft.give, get: draft.want))
                            .padding(14)
                            .glassCard(cornerRadius: 18)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(text: "Note", trailing: "\(draft.note.count)/\(OfferDraft.maxNote)")
                        TextField("Optional", text: $draft.note, axis: .vertical)
                            .lineLimit(1...3)
                            .padding(12)
                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    if let first = problems.first, first != .noRecipient, first != .empty {
                        Label(AppModel.words(first), systemImage: "exclamationmark.circle.fill").font(.footnote).foregroundStyle(.orange)
                    }

                    Button {
                        Task {
                            sending = true
                            if await model.send(draft) { dismiss() }
                            sending = false
                        }
                    } label: {
                        if sending { ProgressView().tint(.white) } else { Label("Send offer", systemImage: "paperplane.fill") }
                    }
                    .buttonStyle(GlowButtonStyle())
                    .disabled(!problems.isEmpty || sending)
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground(colors: [Theme.accent, Color(hex: "#7AA2FF")], intensity: 0.16))
            .navigationTitle("New offer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } } }
            .sheet(item: Binding(get: { picking.map(PickSide.init) }, set: { picking = $0?.giving })) { side in
                FighterPicker(giving: side.giving, draft: $draft, theirs: theirs)
            }
            .task(id: draft.to) {
                // wait for typing to settle, then look them up
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                theirs = await model.profile(of: draft.to)
            }
        }
    }

    private struct PickSide: Identifiable {
        let giving: Bool
        var id: Bool { giving }
    }

    /// People you've met: arena opponents and leaderboard names.
    private var suggestions: [String] {
        let me = model.state.playerID ?? DemoData.playerID
        let names = model.arenaOpponents.map(\.playerId) + (model.arenaBoard?.players.map(\.playerId) ?? [])
        var seen = Set<String>()
        return names.filter { $0 != me && seen.insert($0).inserted }.prefix(8).map { $0 }
    }

    private func stakeEditor(title: String, giving: Bool, available: Int?) -> some View {
        let stake = giving ? draft.give : draft.want
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: title, trailing: available.map { "\($0) coins free" }
                         ?? theirs.map { "they have \($0.distinct) fighters" })
            if !stake.fighters.isEmpty {
                ForEach(stake.fighters.sorted { $0.key < $1.key }, id: \.key) { id, n in
                    if let t = model.catalog.type(id) {
                        HStack(spacing: 10) {
                            FighterToken(type: t, catalog: model.catalog, size: 32)
                            Text(t.name).font(.system(.subheadline, design: .rounded).weight(.bold))
                            Spacer()
                            Stepper("\(n)", value: Binding(get: { n }, set: { draft.bump(id, by: $0 - n, giving: giving) }), in: 0...99)
                                .fixedSize()
                                .font(.subheadline.monospacedDigit().weight(.heavy))
                        }
                    }
                }
            }
            HStack {
                Button {
                    picking = giving
                } label: {
                    Label("Add fighter", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderless)
                .font(.subheadline.weight(.bold))
                Spacer()
                Image(systemName: "circle.hexagongrid.fill").foregroundStyle(Color(hex: "#E8A400"))
                TextField("0", value: Binding(get: { stake.coins }, set: { v in
                    if giving { draft.give.coins = max(0, v) } else { draft.want.coins = max(0, v) }
                }), format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(.body, design: .rounded).weight(.heavy).monospacedDigit())
                    .frame(width: 80)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22, tint: giving ? Theme.negative : Theme.positive)
    }
}

/// Pick a fighter for one side. Giving shows only what you own.
private struct FighterPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let giving: Bool
    @Binding var draft: OfferDraft
    var theirs: PlayerProfile?
    private let columns = [GridItem(.adaptive(minimum: 84), spacing: 12)]

    private func theyHave(_ t: FighterType) -> Bool { (theirs?.count(of: t.id) ?? 0) > 0 }

    var body: some View {
        let owned = model.tradableFighters
        // giving: only what you own. wanting: what they own first, then everything else
        let types: [FighterType] = giving
            ? model.catalog.types.filter { (owned[$0.id] ?? 0) > 0 }
            : model.catalog.types.filter(theyHave) + model.catalog.types.filter { !theyHave($0) }
        NavigationStack {
            ScrollView {
                if types.isEmpty {
                    ContentUnavailableView("Nothing to give", systemImage: "shippingbox",
                                           description: Text("Claim a scan or buy a fighter first."))
                }
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(types) { t in
                        Button {
                            draft.bump(t.id, by: 1, giving: giving)
                            Haptics.shared.selection()
                            dismiss()
                        } label: {
                            VStack(spacing: 6) {
                                FighterToken(type: t, catalog: model.catalog, size: 56)
                                Text(t.name).font(.system(.caption, design: .rounded).weight(.bold)).lineLimit(1)
                                if giving {
                                    Text("\(owned[t.id] ?? 0) free").font(.caption2).foregroundStyle(Theme.textSecondary)
                                } else if let n = theirs?.count(of: t.id), n > 0 {
                                    Text("they have \(n)").font(.caption2.weight(.bold)).foregroundStyle(Theme.positive)
                                }
                            }
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle(giving ? "Give" : "Ask for")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
