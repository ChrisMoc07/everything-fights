import SwiftUI
import EverythingFightsKit

/// Plays a finished fight back with all the juice. Timing comes from the kit's `Juice`.
struct BattlePlayback: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let match: BattleView.Match

    struct SideState {
        var fighter: String?
        var hp = 0
        var ghost = 0
        var maxHP = 1
        var flash = false
        var remaining = 0
    }

    struct FloatItem: Identifiable {
        let id = UUID()
        let side: BattleEngine.Side
        let text: String
        let color: Color
        let big: Bool
        let dx: CGFloat
    }

    @State private var sides: [BattleEngine.Side: SideState] = [:]
    @State private var floats: [FloatItem] = []
    @State private var shakes: CGFloat = 0
    @State private var shakeAmp: CGFloat = 0
    @State private var log: [String] = []
    @State private var finished = false
    @State private var xpEarned = 0
    @State private var recorded = false
    @State private var player: Task<Void, Never>?
    @State private var roundNo = 0
    @State private var effects: [FXItem] = []
    @State private var shock = 0
    @State private var shockOrigin: UnitPoint = .center

    struct FXItem: Identifiable {
        let id = UUID()
        let side: BattleEngine.Side
        let fx: BattleFX
        let direction: CGFloat
    }

    private var leftLead: Element { match.team.first?.element ?? .fire }
    private var rightLead: Element { match.foes.first?.type.element ?? .water }

    var body: some View {
        let recap = BattleRecap(match.result)
        ZStack {
            arenaBackdrop
            VStack(spacing: 18) {
                topBar
                HStack(alignment: .top, spacing: 0) {
                    sideView(.left, title: "YOU")
                    Text("VS")
                        .font(Theme.display(22))
                        .foregroundStyle(Theme.accentGradient)
                        .padding(.top, 56)
                        .frame(width: 44)
                    sideView(.right, title: match.kind.arenaFight.map { $0.opponent.uppercased() } ?? "RIVAL")
                }
                .modifier(Shake(amplitude: shakeAmp, amount: shakes))
                .shockwave(trigger: shock, origin: shockOrigin, amplitude: 14)
                logPanel
                Spacer(minLength: 0)
            }
            .padding(16)

            if finished { resultCard(recap).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .overlay(alignment: .top) { ToastOverlay() }
        .onAppear(perform: setUp)
        .onDisappear { player?.cancel() }
    }

    // MARK: pieces

    /// Lit by both lead fighters' elements, one from each side.
    private var arenaBackdrop: some View {
        let l = BattleFX.arena(for: leftLead), r = BattleFX.arena(for: rightLead)
        return ZStack {
            AuroraBackground(colors: [Color(l.glow), Color(r.glow)], intensity: 0.14)
            LinearGradient(colors: [Color(l.top).opacity(0.75), .clear], startPoint: .topLeading, endPoint: .center)
            LinearGradient(colors: [Color(r.top).opacity(0.75), .clear], startPoint: .topTrailing, endPoint: .center)
            RadialGradient(colors: [Color(l.glow).opacity(0.25), .clear], center: UnitPoint(x: 0.2, y: 0.3), startRadius: 10, endRadius: 320)
            RadialGradient(colors: [Color(r.glow).opacity(0.25), .clear], center: UnitPoint(x: 0.8, y: 0.3), startRadius: 10, endRadius: 320)
        }
        .modifier(FireHaze(on: leftLead == .fire || rightLead == .fire))
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var topBar: some View {
        HStack {
            Pill(text: kindLabel, symbol: kindSymbol, color: Theme.accent)
            Spacer()
            if !finished {
                Button {
                    model.setBattleSpeed(model.battleSpeed == 1 ? 2 : 1)
                    restartPlayer(from: currentBeat)
                } label: {
                    Text(model.battleSpeed == 1 ? "1×" : "2×").font(.system(.subheadline, design: .rounded).weight(.heavy)).frame(width: 44)
                }
                .buttonStyle(GlassCapsuleStyle())
                .frame(width: 70)
                Button("Skip") { skip() }
                    .buttonStyle(GlassCapsuleStyle())
                    .frame(width: 80)
            }
        }
    }

    private var kindLabel: String {
        switch match.kind {
        case .quick: return "Quick fight"
        case let .gauntlet(floor): return "Gauntlet · Floor \(floor)"
        case let .arena(f, _): return "Arena · vs \(f.opponent)"
        case let .arenaReplay(f, _): return "Replay · \(f.opponent)"
        }
    }

    private var kindSymbol: String {
        switch match.kind {
        case .gauntlet: return "flag.checkered"
        case .arena, .arenaReplay: return "shield.lefthalf.filled"
        case .quick: return "bolt.fill"
        }
    }

    @ViewBuilder private func sideView(_ s: BattleEngine.Side, title: String) -> some View {
        let st = sides[s] ?? SideState()
        let type = st.fighter.flatMap { model.catalog.type($0) }
        let teamSize = s == .left ? match.team.count : match.foes.count
        VStack(spacing: 10) {
            Text(title).font(.system(size: 11, weight: .heavy, design: .rounded)).tracking(2).foregroundStyle(Theme.textSecondary)
            ZStack {
                if let type {
                    FighterToken(type: type, catalog: model.catalog, size: 104,
                                 photo: s == .left ? model.photos.load(model.book.cards(of: type.id).last?.photoFilename) : nil)
                        .overlay(Circle().fill(.white).opacity(st.flash ? 0.85 : 0))
                        .scaleEffect(st.hp == 0 ? 0.8 : 1)
                        .opacity(st.hp == 0 ? 0.35 : 1)
                        .saturation(st.hp == 0 ? 0 : 1)
                        .id(type.id)
                        .transition(.asymmetric(insertion: .scale(scale: 0.4).combined(with: .opacity), removal: .opacity))
                        .underglow(Theme.elementColor(type.element), radius: 18, opacity: 0.45, period: 2.2)
                } else {
                    Circle().fill(.white.opacity(0.05)).frame(width: 104, height: 104)
                }
                ForEach(effects.filter { $0.side == s }) { item in
                    BattleFXView(fx: item.fx, seed: item.id.uuidString, direction: item.direction)
                        .frame(width: 170, height: 170)
                }
                ForEach(floats.filter { $0.side == s }) { f in
                    FloatingText(item: f)
                }
            }
            .frame(height: 120)
            Text(type?.name ?? "…").font(.system(.headline, design: .rounded).weight(.heavy)).lineLimit(1)
            HPBar(hp: st.hp, ghost: st.ghost, maxHP: st.maxHP)
            Text("\(st.hp) / \(st.maxHP)").font(.system(.caption, design: .rounded).monospacedDigit()).foregroundStyle(Theme.textSecondary)
                .contentTransition(.numericText(value: Double(st.hp)))
            HStack(spacing: 5) {
                ForEach(0..<teamSize, id: \.self) { i in
                    Circle()
                        .fill(i < st.remaining ? (s == .left ? Theme.positive : Theme.negative) : Color.white.opacity(0.12))
                        .frame(width: 8, height: 8)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var logPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(log.suffix(5).enumerated()), id: \.offset) { i, line in
                Text(line)
                    .font(.system(.callout, design: .rounded))
                    .foregroundStyle(i == min(log.count, 5) - 1 ? Theme.text : Theme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .padding(14)
        .glassCard(cornerRadius: 20)
        .animation(.easeOut(duration: 0.2), value: log.count)
    }

    private func resultCard(_ recap: BattleRecap) -> some View {
        let won = match.result.winner == .left
        let draw = match.result.winner == nil
        let colors: [Color] = won ? [Color(hex: "#3DDC84"), Color(hex: "#22D3EE")] : (draw ? [Theme.textSecondary, Theme.text] : [Theme.negative, Theme.accent])
        return VStack(spacing: 16) {
            Spacer()
            VStack(spacing: 14) {
                Text(draw ? "DRAW" : (won ? "VICTORY" : "DEFEAT"))
                    .font(Theme.display(46))
                    .foregroundStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .shadow(color: colors[0].opacity(0.6), radius: 16)
                HStack(spacing: 10) {
                    if let mvp = recap.mvp.flatMap({ model.catalog.type($0) }) {
                        recapTile("MVP", mvp.name, "crown.fill")
                    }
                    if let big = recap.biggestHit {
                        recapTile("Biggest hit", "\(big.amount)", "burst.fill")
                    }
                    recapTile("Crits", "\(match.result.events.filter { $0.kind == .damage && $0.crit && $0.side == .left }.count)", "scope")
                }
                if let f = match.kind.arenaFight { arenaResult(f) }
                if xpEarned > 0 { Pill(text: "+\(xpEarned) XP", symbol: "star.fill", color: Color(hex: "#E8A400")) }
                if case let .gauntlet(floor) = match.kind {
                    Text(won ? "Floor \(floor) cleared. Floor \(floor + 1) awaits." : "The run ends on floor \(floor).")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                Button("Done") { dismiss() }
                    .buttonStyle(GlowButtonStyle(colors: colors))
            }
            .padding(20)
            .glassCard(cornerRadius: 28, tint: colors[0])
            .underglow(colors[0], radius: 26, opacity: 0.4, period: 2)
        }
        .padding(16)
    }

    private func arenaResult(_ f: ArenaFight) -> some View {
        let d = f.rating.after - f.rating.before
        let league = model.catalog.arena.league(for: f.rating.after)
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                LeagueBadge(league: league, size: 30)
                RollingNumber(value: f.rating.after, font: Theme.display(30))
                Text(d >= 0 ? "+\(d)" : "\(d)")
                    .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                    .foregroundStyle(d >= 0 ? Theme.positive : Theme.negative)
            }
            Label(match.kind.verified ? "Verified: this replay matches the server's battle" : "Replay differs from the server's battle",
                  systemImage: match.kind.verified ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(match.kind.verified ? Theme.positive : .orange)
        }
    }

    private func recapTile(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(Color(hex: "#E8A400"))
            Text(value).font(.system(.headline, design: .rounded).weight(.heavy)).lineLimit(1).minimumScaleFactor(0.6)
            Text(title.uppercased()).font(.system(size: 9, weight: .heavy, design: .rounded)).tracking(1).foregroundStyle(Theme.textSecondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: playback

    private var settings: JuiceSettings {
        JuiceSettings(speed: model.battleSpeed, reduceMotion: reduceMotion, haptics: model.hapticsOn)
    }

    @State private var currentBeat = 0

    private func setUp() {
        sides[.left] = SideState(remaining: match.team.count)
        sides[.right] = SideState(remaining: match.foes.count)
        restartPlayer(from: 0)
    }

    private func restartPlayer(from index: Int) {
        player?.cancel()
        let beats = Juice.beats(for: match.result, catalog: model.catalog, settings: settings)
        guard index < beats.count else { return finish() }
        let base = beats[index].at
        player = Task { @MainActor in
            let start = Date()
            for i in index..<beats.count {
                let wait = (beats[i].at - base) - Date().timeIntervalSince(start)
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                if Task.isCancelled { return }
                apply(beats[i], animated: true)
                currentBeat = i + 1
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
            if !Task.isCancelled { finish() }
        }
    }

    private func skip() {
        player?.cancel()
        let beats = Juice.beats(for: match.result, catalog: model.catalog, settings: settings)
        for b in beats.dropFirst(currentBeat) { apply(b, animated: false) }
        currentBeat = beats.count
        floats.removeAll()
        finish()
    }

    private func finish() {
        guard !finished else { return }
        if !recorded {
            recorded = true
            switch match.kind {
            case .quick: xpEarned = model.recordBattle(team: match.team, result: match.result)
            case .gauntlet: xpEarned = model.recordGauntlet(team: match.team, result: match.result)
            case let .arena(f, _): xpEarned = model.recordArena(f, team: match.team, result: match.result)
            case .arenaReplay: break
            }
        }
        if match.result.winner == .left {
            Haptics.shared.success()
            SoundPlayer.shared.play(.victory)
        } else {
            Haptics.shared.warning()
            SoundPlayer.shared.play(.defeat)
        }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) { finished = true }
    }

    private func other(_ s: BattleEngine.Side) -> BattleEngine.Side { s == .left ? .right : .left }

    private func name(_ id: String) -> String { model.catalog.type(id)?.name ?? id }

    private func apply(_ b: BattleBeat, animated: Bool) {
        let e = b.event
        let who = name(e.fighter)
        let move = e.ability.map { $0.rawValue.replacingOccurrences(of: "_", with: " ") } ?? ""

        func setHP(_ side: BattleEngine.Side, _ hp: Int) {
            guard var st = sides[side] else { return }
            if animated {
                withAnimation(.easeOut(duration: 0.18)) { st.hp = hp; sides[side] = st }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 380_000_000)
                    withAnimation(.easeInOut(duration: 0.5)) { sides[side]?.ghost = hp }
                }
            } else {
                st.hp = hp
                st.ghost = hp
                sides[side] = st
            }
        }

        switch e.kind {
        case .enter:
            let t = model.catalog.type(e.fighter)
            let mx = t.map { model.catalog.stats(for: $0.archetype).hp } ?? 1
            withAnimation(animated ? Animation.spring(response: 0.5, dampingFraction: 0.7) : nil) {
                sides[e.side]?.fighter = e.fighter
                sides[e.side]?.hp = mx
                sides[e.side]?.ghost = mx
                sides[e.side]?.maxHP = mx
            }
            log.append("\(who) enters the fight.")
        case .move:
            if e.side == .left { roundNo = e.round }
            log.append("\(who) uses \(move).")
        case .damage:
            if let hp = e.targetHP { setHP(other(e.side), hp) }
        case .heal, .burnTick:
            if let hp = e.targetHP { setHP(e.side, hp) }
        case .faint:
            setHP(e.side, 0)
            sides[e.side]?.remaining = max(0, (sides[e.side]?.remaining ?? 1) - 1)
            log.append("\(who) is out!")
        case .skipped:
            log.append("\(who) is stunned and can't move.")
        case .dodge, .shield, .stunned, .missedStun, .focus, .weaken:
            break
        }

        guard animated else { return }

        if let sound = SoundEffect.forBattle(e) { SoundPlayer.shared.play(sound, volume: Float(0.5 + 0.5 * b.strength)) }
        if !reduceMotion, let actor = model.catalog.type(e.fighter),
           let fx = BattleFX.effect(for: e, actorElement: actor.element) {
            let side = fx.anchor == .actor ? e.side : other(e.side)
            // moving effects fly away from whoever caused them
            let attackerSide = e.kind == .damage ? e.side : other(side)
            let item = FXItem(side: side, fx: fx, direction: attackerSide == .left ? 1 : -1)
            effects.append(item)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64((fx.duration + 0.1) * 1_000_000_000))
                effects.removeAll { $0.id == item.id }
            }
        }
        if (e.kind == .damage && e.crit) || e.kind == .faint {
            let target = e.kind == .faint ? e.side : other(e.side)
            shockOrigin = UnitPoint(x: target == .left ? 0.25 : 0.75, y: 0.4)
            shock += 1
        }

        if let f = b.float, let side = b.floatSide {
            let item: FloatItem
            switch f {
            case let .damage(n, crit): item = FloatItem(side: side, text: crit ? "\(n)!" : "\(n)", color: crit ? Color(hex: "#FFD23F") : .white, big: crit, dx: jitter())
            case let .heal(n): item = FloatItem(side: side, text: "+\(n)", color: Theme.positive, big: false, dx: jitter())
            case let .burn(n): item = FloatItem(side: side, text: "\(n)", color: Color(hex: "#FF8A3D"), big: false, dx: jitter())
            case .dodge: item = FloatItem(side: side, text: "MISS", color: Color(hex: "#7CC8FF"), big: false, dx: jitter())
            case let .status(s): item = FloatItem(side: side, text: s, color: Color(hex: "#C9B8FF"), big: false, dx: 0)
            }
            floats.append(item)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_100_000_000)
                floats.removeAll { $0.id == item.id }
            }
        }
        if b.shake > 0 {
            shakeAmp = b.shake
            withAnimation(.linear(duration: 0.16)) { shakes += 2 }
        }
        if b.flash, let side = b.floatSide {
            sides[side]?.flash = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(Juice.flashDuration * 1_000_000_000))
                withAnimation(.easeOut(duration: 0.12)) { sides[side]?.flash = false }
            }
        }
        if let h = b.haptic { Haptics.shared.play(h) }
    }

    private func jitter() -> CGFloat { CGFloat.random(in: -24...24) }
}

/// Heat shimmer over the backdrop when a fire fighter leads.
private struct FireHaze: ViewModifier {
    let on: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if on { content.heatHaze(3) } else { content }
    }
}
