import SwiftUI
import EverythingFightsKit

/// Everything that happened to you: trades that filled, rewards, who attacked your defense.
struct InboxView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var replay: BattleView.Match?
    @State private var loading: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if model.activity.isEmpty {
                        ContentUnavailableView("Nothing yet", systemImage: "tray",
                                               description: Text(model.isSignedIn ? "Trades, rewards and arena fights show up here." : "Sign in to see your activity."))
                            .padding(.top, 60)
                    }
                    ForEach(groups, id: \.title) { g in
                        VStack(alignment: .leading, spacing: 8) {
                            SectionTitle(text: g.title)
                            VStack(spacing: 0) {
                                ForEach(g.items) { item in
                                    row(item)
                                    if item.id != g.items.last?.id { Rectangle().fill(.white.opacity(0.06)).frame(height: 1).padding(.leading, 56) }
                                }
                            }
                            .glassCard(cornerRadius: 20)
                        }
                    }
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground(colors: [Color(hex: "#7AA2FF"), Theme.accentAlt], intensity: 0.18))
            .navigationTitle("Inbox")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .refreshable { await model.refreshActivity() }
            .task { await model.refreshActivity() }
            .onDisappear { model.markActivitySeen() }
            .fullScreenCover(item: $replay) { BattlePlayback(match: $0) }
        }
    }

    private struct DayGroup {
        let title: String
        let items: [ActivityItem]
    }

    private var groups: [DayGroup] {
        let cal = Calendar.current
        var out: [DayGroup] = []
        for item in model.activity {
            let d = item.date ?? .distantPast
            let title = cal.isDateInToday(d) ? "Today" : cal.isDateInYesterday(d) ? "Yesterday" : d.formatted(.dateTime.weekday(.wide).month().day())
            if out.last?.title == title {
                out[out.count - 1] = DayGroup(title: title, items: out[out.count - 1].items + [item])
            } else {
                out.append(DayGroup(title: title, items: [item]))
            }
        }
        return out
    }

    @ViewBuilder private func row(_ item: ActivityItem) -> some View {
        let d = item.describe(model.catalog)
        let color: Color = d.tone == .good ? Theme.positive : d.tone == .bad ? Theme.negative : Color(hex: "#7AA2FF")
        Button {
            guard item.kind == .arena, let id = item.battleId else { return }
            Task {
                loading = item.id
                replay = await model.arenaReplay(battleId: id)
                loading = nil
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: d.symbol)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(color)
                    .frame(width: 36, height: 36)
                    .background(color.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.title).font(.system(.subheadline, design: .rounded).weight(.bold)).lineLimit(1)
                    Text(d.detail).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
                Spacer()
                if loading == item.id {
                    ProgressView()
                } else if let date = item.date {
                    Text(date, style: .relative).font(.caption2.monospacedDigit()).foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: 70, alignment: .trailing)
                }
                if item.kind == .arena { Image(systemName: "play.circle.fill").foregroundStyle(Theme.textSecondary) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(item.kind != .arena)
    }
}

/// The bell in the corner, with a red dot for anything new.
struct InboxButton: View {
    @Environment(AppModel.self) private var model
    @Binding var open: Bool

    var body: some View {
        Button {
            Haptics.shared.selection()
            open = true
        } label: {
            Image(systemName: "bell.fill")
                .symbolEffect(.bounce, value: model.unreadActivity)
                .overlay(alignment: .topTrailing) {
                    if model.unreadActivity > 0 {
                        Text("\(min(model.unreadActivity, 9))")
                            .font(.system(size: 9, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(width: 15, height: 15)
                            .background(Theme.negative, in: Circle())
                            .offset(x: 8, y: -7)
                    }
                }
        }
        .accessibilityLabel(model.unreadActivity > 0 ? "Inbox, \(model.unreadActivity) new" : "Inbox")
    }
}
