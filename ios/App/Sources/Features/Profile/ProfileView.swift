import SwiftUI
import EverythingFightsKit

/// The You tab: level, streaks, quests, achievements, frames, leaderboard and settings.
struct ProfileView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    levelCard
                    QuestList(quests: model.quests, compact: false)
                    achievements
                    frames
                    NavigationLink { LeaderboardView() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "trophy.fill")
                                .font(.title3)
                                .foregroundStyle(Color(hex: "#E8A400"))
                                .frame(width: 44, height: 44)
                                .background(Color(hex: "#E8A400").opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Leaderboard").font(.system(.headline, design: .rounded).weight(.heavy))
                                Text("Top collectors on the server").font(.caption).foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary)
                        }
                        .padding(14)
                        .glassCard(cornerRadius: 22, tint: Color(hex: "#E8A400"))
                    }
                    .buttonStyle(PressableStyle())
                    NavigationLink { SettingsView() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "gearshape.fill")
                                .font(.title3)
                                .foregroundStyle(Theme.textSecondary)
                                .frame(width: 44, height: 44)
                                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Account & settings").font(.system(.headline, design: .rounded).weight(.heavy))
                                Text(model.isSignedIn ? "Signed in as \(model.state.playerID ?? "?")" : "Not signed in")
                                    .font(.caption).foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary)
                        }
                        .padding(14)
                        .glassCard(cornerRadius: 22)
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .foregroundStyle(Theme.text)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground(colors: [Color(hex: "#E8A400"), Theme.accentAlt, Color(hex: "#7C5CFF")], intensity: 0.2))
            .navigationTitle("You")
        }
    }

    private var levelCard: some View {
        let lv = model.level
        let stats = model.progress.stats
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(.white.opacity(0.08), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: CGFloat(lv.into) / CGFloat(max(lv.needed, 1)))
                        .stroke(LinearGradient(colors: [Color(hex: "#FFD23F"), Theme.accent], startPoint: .top, endPoint: .bottom),
                                style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: Color(hex: "#FFD23F").opacity(0.6), radius: 8)
                    VStack(spacing: -2) {
                        Text("LV").font(.system(size: 10, weight: .heavy, design: .rounded)).foregroundStyle(Theme.textSecondary)
                        RollingNumber(value: lv.level, font: Theme.display(30))
                    }
                }
                .frame(width: 86, height: 86)
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.state.playerID ?? "Trainer").font(Theme.display(24)).lineLimit(1)
                    Text("\(lv.into) / \(lv.needed) XP to level \(lv.level + 1)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                    HStack(spacing: 6) {
                        Pill(text: "\(model.scanStreak)-day streak", symbol: "flame.fill",
                             color: model.scanStreak > 0 ? Color(hex: "#FF8A3D") : Theme.textSecondary)
                    }
                }
            }
            HStack(spacing: 0) {
                statTile("Scans", stats.scans)
                statTile("Wins", stats.battlesWon)
                statTile("Best streak", stats.bestWinStreak)
                statTile("Gauntlet", stats.gauntletBest)
            }
        }
        .padding(18)
        .glassCard(cornerRadius: 26, tint: Color(hex: "#FFD23F"))
        .underglow(Color(hex: "#E8A400"), radius: 18, opacity: 0.25, period: 3)
    }

    private func statTile(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            RollingNumber(value: value, font: Theme.display(20))
            Text(label.uppercased()).font(.system(size: 9, weight: .heavy, design: .rounded)).tracking(0.8).foregroundStyle(Theme.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private var achievements: some View {
        let book = model.book
        let stats = model.progress.stats
        let unlocked = model.progress.achievements
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Achievements", trailing: "\(unlocked.count)/\(Achievement.all.count)")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 10)], spacing: 10) {
                ForEach(Achievement.all) { a in
                    let done = unlocked[a.id] != nil
                    VStack(spacing: 6) {
                        Image(systemName: a.symbol)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(done ? AnyShapeStyle(LinearGradient(colors: [Color(hex: "#FFD23F"), Theme.accent], startPoint: .top, endPoint: .bottom))
                                                  : AnyShapeStyle(Theme.textSecondary.opacity(0.5)))
                            .frame(width: 46, height: 46)
                            .background(done ? Color(hex: "#E8A400").opacity(0.15) : Color.white.opacity(0.04), in: Circle())
                            .shadow(color: done ? Color(hex: "#E8A400").opacity(0.6) : .clear, radius: 8)
                        Text(a.title).font(.system(size: 11, weight: .heavy, design: .rounded)).lineLimit(1)
                        if done {
                            Text(a.detail).font(.system(size: 9)).foregroundStyle(Theme.textSecondary).lineLimit(2).multilineTextAlignment(.center)
                        } else {
                            GradientBar(value: Double(a.progress(stats, book)) / Double(a.target), height: 4)
                                .padding(.horizontal, 8)
                        }
                    }
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 112)
                    .background(.white.opacity(done ? 0.06 : 0.02), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .opacity(done ? 1 : 0.75)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(a.title): \(a.detail) \(done ? "Unlocked" : "Locked")")
                }
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }

    private var frames: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Card frame")
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(CardFrame.allCases, id: \.self) { f in
                        let unlocked = f.unlockLevel <= model.level.level
                        let selected = model.progress.frame == f
                        Button {
                            guard unlocked else { Haptics.shared.warning(); return }
                            Haptics.shared.selection()
                            model.selectFrame(f)
                        } label: {
                            VStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.card)
                                    .frame(width: 64, height: 88)
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.frameGradient(f), lineWidth: 4))
                                    .overlay {
                                        if !unlocked {
                                            Image(systemName: "lock.fill").foregroundStyle(Theme.textSecondary)
                                        }
                                    }
                                    .shadow(color: selected ? Theme.accent.opacity(0.7) : .clear, radius: 10)
                                Text(unlocked ? f.displayName : "Lv \(f.unlockLevel)")
                                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                                    .foregroundStyle(selected ? Theme.accent : Theme.textSecondary)
                            }
                            .opacity(unlocked ? 1 : 0.5)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            Text("Frames are looks only, unlocked by trainer level.").font(.caption).foregroundStyle(Theme.textSecondary)
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }
}
