import SwiftUI
import EverythingFightsKit

struct BattleView: View {
    @Environment(AppModel.self) private var model
    @State private var team: [FighterType] = []
    @State private var match: Match?
    @State private var round = 1
    @State private var mode: Mode = .quick

    enum Mode: String, CaseIterable { case quick = "Quick", gauntlet = "Gauntlet", arena = "Arena" }

    struct Match: Identifiable {
        enum Kind {
            case quick
            case gauntlet(floor: Int)
            /// A fresh Arena fight the server just ran.
            case arena(ArenaFight, verified: Bool)
            /// Watching an earlier Arena fight again (nothing is recorded).
            case arenaReplay(ArenaFight, verified: Bool)

            var arenaFight: ArenaFight? {
                switch self {
                case let .arena(f, _), let .arenaReplay(f, _): return f
                default: return nil
                }
            }

            var verified: Bool {
                switch self {
                case let .arena(_, v), let .arenaReplay(_, v): return v
                default: return true
                }
            }
        }
        let id = UUID()
        let kind: Kind
        let team: [FighterType]
        let foes: [FighterTemplate]
        let result: BattleEngine.Result
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if model.ownedTypes.isEmpty {
                        ContentUnavailableView("No fighters yet", systemImage: "camera.viewfinder",
                                               description: Text("Scan an object to get your first fighter."))
                            .padding(.top, 60)
                    } else {
                        Picker("Mode", selection: $mode) {
                            ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: mode) { _, _ in Haptics.shared.selection() }

                        switch mode {
                        case .quick: quickPanel
                        case .gauntlet: gauntletPanel
                        case .arena: ArenaPanel(team: team) { m in match = m }
                        }

                        teamPicker
                        typeChart
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground(colors: [Theme.accent, Color(hex: "#FF2D87"), Color(hex: "#7C5CFF")], intensity: 0.22))
            .navigationTitle("Battle")
            .fullScreenCover(item: $match) { m in BattlePlayback(match: m) }
            .onAppear {
                if let m = model.route.battleMode.flatMap({ raw in Mode.allCases.first { $0.rawValue.lowercased() == raw.lowercased() } }) {
                    mode = m
                }
                if model.isDemo && team.isEmpty { team = Array(model.ownedTypes.prefix(3)) }
                if model.route.autoFight && match == nil && round == 1 {
                    round += 1
                    let (foes, result) = model.battle(team: team, opponentSeed: "demo-fight")
                    match = Match(kind: .quick, team: team, foes: foes, result: result)
                }
            }
        }
    }

    // MARK: panels

    private var quickPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pick up to 3 and fight a random team of the same size.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
            Button {
                let seed = "\(Date().timeIntervalSince1970)-\(round)"
                round += 1
                let (foes, result) = model.battle(team: team, opponentSeed: seed)
                Haptics.shared.tap(0.7)
                match = Match(kind: .quick, team: team, foes: foes, result: result)
            } label: {
                Label(team.isEmpty ? "Pick your team" : "Fight", systemImage: "bolt.fill")
            }
            .buttonStyle(GlowButtonStyle())
            .disabled(team.isEmpty)
            HStack(spacing: 14) {
                stat("Wins", model.progress.stats.battlesWon)
                stat("Streak", model.progress.stats.currentWinStreak)
                stat("Best", model.progress.stats.bestWinStreak)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }

    @ViewBuilder private var gauntletPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let run = model.gauntlet, !run.over {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("FLOOR").font(.system(size: 11, weight: .heavy, design: .rounded)).tracking(2).foregroundStyle(Theme.textSecondary)
                        RollingNumber(value: run.floor, font: Theme.display(44))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        Text("Next rivals").font(.caption.weight(.bold)).foregroundStyle(Theme.textSecondary)
                        HStack(spacing: -10) {
                            ForEach(run.opponents(against: team, catalog: model.catalog)) { f in
                                FighterToken(type: f.type, catalog: model.catalog, size: 40)
                            }
                        }
                    }
                }
                Text(run.floor >= 5 ? "From here on, the lead rival counters your lead fighter's element." :
                        "Rivals grow from 1 to 3 fighters as you climb. One loss ends the run.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 12) {
                    Button {
                        guard let fight = model.gauntletFight(team: team) else { return }
                        Haptics.shared.tap(0.8)
                        match = Match(kind: .gauntlet(floor: run.floor), team: team, foes: fight.opponents, result: fight.result)
                    } label: {
                        Label("Fight floor \(run.floor)", systemImage: "flag.checkered")
                    }
                    .buttonStyle(GlowButtonStyle(colors: [Color(hex: "#7C5CFF"), Theme.accentAlt]))
                    .disabled(team.isEmpty)
                    Button("Quit") { model.endGauntlet() }
                        .buttonStyle(GlassCapsuleStyle())
                        .frame(maxWidth: 90)
                }
            } else {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("The Gauntlet").font(Theme.display(26))
                        Text("Climb floor by floor. Rivals get bigger and smarter. Lose once and it's over.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "mountain.2.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(LinearGradient(colors: [Color(hex: "#7C5CFF"), Theme.accentAlt], startPoint: .top, endPoint: .bottom))
                }
                if let run = model.gauntlet, run.over {
                    Pill(text: "Last run: floor \(run.floor)", symbol: "flag.fill", color: Theme.textSecondary)
                }
                HStack(spacing: 14) { stat("Best floor", model.progress.stats.gauntletBest) }
                Button {
                    model.startGauntlet()
                    Haptics.shared.tap(0.6)
                } label: {
                    Label("Start a run", systemImage: "play.fill")
                }
                .buttonStyle(GlowButtonStyle(colors: [Color(hex: "#7C5CFF"), Theme.accentAlt]))
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24, tint: Color(hex: "#7C5CFF"))
    }

    private func stat(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RollingNumber(value: value, font: Theme.display(22))
            Text(label.uppercased()).font(.system(size: 10, weight: .heavy, design: .rounded)).tracking(1).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var teamPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Your team", trailing: "\(team.count)/3")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                ForEach(model.ownedTypes) { t in
                    let picked = team.contains(t)
                    Button {
                        Haptics.shared.selection()
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                            if picked { team.removeAll { $0 == t } } else if team.count < 3 { team.append(t) }
                        }
                    } label: {
                        VStack(spacing: 8) {
                            FighterToken(type: t, catalog: model.catalog, size: 58,
                                         photo: model.photos.load(model.book.cards(of: t.id).last?.photoFilename))
                                .overlay(alignment: .topTrailing) {
                                    if let i = team.firstIndex(of: t) {
                                        Text("\(i + 1)")
                                            .font(.system(size: 12, weight: .black, design: .rounded))
                                            .foregroundStyle(.white)
                                            .frame(width: 22, height: 22)
                                            .background(Theme.accentGradient, in: Circle())
                                            .offset(x: 4, y: -4)
                                            .transition(.scale)
                                    }
                                }
                            Text(t.name).font(.system(.caption, design: .rounded).weight(.bold)).lineLimit(1)
                        }
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .background(picked ? Theme.accent.opacity(0.16) : Color.white.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(picked ? Theme.accent : Color.white.opacity(0.08), lineWidth: picked ? 1.5 : 1))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
    }

    private var typeChart: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Element wheel")
            HStack(spacing: 0) {
                ForEach(Array(model.catalog.elements.order.enumerated()), id: \.offset) { i, e in
                    VStack(spacing: 4) {
                        Image(systemName: Theme.elementSymbol(e))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Theme.elementGradient(e), in: Circle())
                        Text(e.rawValue.capitalized).font(.system(size: 10, weight: .bold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity)
                    if i < model.catalog.elements.order.count - 1 {
                        Image(systemName: "chevron.right").font(.caption.weight(.black)).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            Text("Each element hits the next one 25% harder. \(model.catalog.elements.order.last?.rawValue.capitalized ?? "") beats \(model.catalog.elements.order.first?.rawValue.capitalized ?? "").")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }
}
