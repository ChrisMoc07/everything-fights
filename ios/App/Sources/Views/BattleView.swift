import SwiftUI
import EverythingFightsKit

struct BattleView: View {
    @Environment(AppModel.self) private var model
    @State private var team: [FighterType] = []
    @State private var match: Match?
    @State private var round = 1

    struct Match: Identifiable {
        let id = UUID()
        let seed: String
        let mine: [FighterTemplate]
        let foes: [FighterTemplate]
        let result: BattleEngine.Result
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.ownedTypes.isEmpty {
                        ContentUnavailableView("No fighters yet", systemImage: "camera.viewfinder",
                                               description: Text("Scan an object to get your first fighter."))
                    } else {
                        Text("Pick up to 3 fighters").font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                            ForEach(model.ownedTypes) { t in
                                let picked = team.contains(t)
                                Button {
                                    if picked { team.removeAll { $0 == t } } else if team.count < 3 { team.append(t) }
                                } label: {
                                    HStack {
                                        Image(systemName: Theme.elementSymbol(t.element)).foregroundStyle(Theme.elementColor(t.element))
                                        Text(t.name).lineLimit(1)
                                        Spacer()
                                        if let i = team.firstIndex(of: t) { Text("\(i + 1)").font(.caption.weight(.bold)) }
                                    }
                                    .padding(12)
                                    .background(picked ? Theme.accent.opacity(0.25) : Theme.card, in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(picked ? Theme.accent : .clear, lineWidth: 1.5))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Button {
                            let seed = "\(Date().timeIntervalSince1970)-\(round)"
                            round += 1
                            let (foes, result) = model.battle(team: team, opponentSeed: seed)
                            match = Match(seed: seed, mine: team.map { FighterTemplate(type: $0, catalog: model.catalog) }, foes: foes, result: result)
                        } label: {
                            Label("Fight a random team", systemImage: "bolt.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(team.isEmpty)
                        Text("Battles are automatic and fair: rarity never adds power. Same teams and seed always replay the same fight.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Battle")
            .fullScreenCover(item: $match) { m in BattlePlayback(match: m) }
        }
    }
}

/// Plays a finished battle back event by event.
struct BattlePlayback: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let match: BattleView.Match
    @State private var shown = 0
    @State private var hp: [BattleEngine.Side: (id: String, hp: Int, max: Int)] = [:]
    @State private var lines: [String] = []

    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                side(.left, title: "You")
                Text("VS").font(.headline.weight(.heavy)).foregroundStyle(.secondary).padding(.top, 24)
                side(.right, title: "Rival")
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                            Text(line).font(.callout).id(i)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: lines.count) { _, n in withAnimation { proxy.scrollTo(n - 1, anchor: .bottom) } }
            }
            .padding()
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
            if shown >= match.result.events.count {
                Text(outcome).font(.title.weight(.heavy)).foregroundStyle(match.result.winner == .left ? .green : .orange)
                Button("Done") { dismiss() }.buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                Button("Skip") { while shown < match.result.events.count { step() } }.buttonStyle(.bordered)
            }
        }
        .padding()
        .background(Theme.background.ignoresSafeArea())
        .task {
            while shown < match.result.events.count {
                try? await Task.sleep(nanoseconds: 450_000_000)
                withAnimation(.easeOut(duration: 0.25)) { step() }
            }
        }
    }

    private var outcome: String {
        switch match.result.winner {
        case .left?: return "Victory"
        case .right?: return "Defeat"
        case nil: return "Draw"
        }
    }

    private func name(_ id: String) -> String { model.catalog.type(id)?.name ?? id }

    @ViewBuilder private func side(_ s: BattleEngine.Side, title: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            if let cur = hp[s] {
                Text(name(cur.id)).font(.headline).lineLimit(1)
                ProgressView(value: Double(cur.hp), total: Double(cur.max))
                    .tint(Double(cur.hp) / Double(cur.max) > 0.3 ? .green : .red)
                Text("\(cur.hp) / \(cur.max)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            } else {
                Text("…").font(.headline)
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private func other(_ s: BattleEngine.Side) -> BattleEngine.Side { s == .left ? .right : .left }

    private func step() {
        let e = match.result.events[shown]
        shown += 1
        let who = name(e.fighter)
        let move = e.ability.map { $0.rawValue.replacingOccurrences(of: "_", with: " ") } ?? ""
        switch e.kind {
        case .enter:
            let t = model.catalog.type(e.fighter)!
            let mx = model.catalog.stats(for: t.archetype).hp
            hp[e.side] = (e.fighter, mx, mx)
            lines.append("\(who) enters the fight.")
        case .move:
            lines.append("\(who) uses \(move).")
        case .damage:
            if let t = e.targetHP, let cur = hp[other(e.side)] { hp[other(e.side)] = (cur.id, t, cur.max) }
            lines.append("  \(e.crit ? "Critical! " : "")\(e.amount) damage.")
        case .dodge:
            lines.append("  \(who) dodges!")
        case .heal:
            if let t = e.targetHP, let cur = hp[e.side] { hp[e.side] = (cur.id, t, cur.max) }
            lines.append("  \(who) recovers \(e.amount).")
        case .shield:
            lines.append("  \(who) raises a shield.")
        case .stunned:
            lines.append("  \(who) is stunned!")
        case .missedStun:
            lines.append("  \(who) shrugs it off.")
        case .skipped:
            lines.append("\(who) is stunned and can't move.")
        case .burnTick:
            if let t = e.targetHP, let cur = hp[e.side] { hp[e.side] = (cur.id, t, cur.max) }
            lines.append("  \(who) burns for \(e.amount).")
        case .faint:
            if let cur = hp[e.side] { hp[e.side] = (cur.id, 0, cur.max) }
            lines.append("\(who) is out!")
        case .focus:
            lines.append("  \(who) is focused.")
        case .weaken:
            lines.append("  \(who) is weakened.")
        }
    }
}
