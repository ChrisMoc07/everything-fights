import SwiftUI
import EverythingFightsKit

/// Today's quests. Compact on the Scan tab, full on the You tab.
struct QuestList: View {
    @Environment(AppModel.self) private var model
    let quests: [Quest]
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Daily quests", trailing: "\(quests.filter(\.done).count)/\(quests.count)")
            ForEach(quests) { q in
                HStack(spacing: 12) {
                    Image(systemName: q.done ? "checkmark" : q.symbol)
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(q.done ? .black : Theme.text)
                        .frame(width: 36, height: 36)
                        .background(q.done ? AnyShapeStyle(Theme.positive) : AnyShapeStyle(Color.white.opacity(0.08)), in: Circle())
                        .shadow(color: q.done ? Theme.positive.opacity(0.6) : .clear, radius: 6)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(q.title(model.catalog))
                                .font(.system(.subheadline, design: .rounded).weight(.bold))
                                .strikethrough(q.done, color: Theme.textSecondary)
                                .foregroundStyle(q.done ? Theme.textSecondary : Theme.text)
                                .lineLimit(compact ? 1 : 2)
                            Spacer(minLength: 4)
                            Text("+\(q.rewardXP) XP").font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(Color(hex: "#E8A400"))
                        }
                        if !q.done && q.target > 1 {
                            GradientBar(value: Double(q.progress) / Double(q.target), height: 5)
                        }
                    }
                }
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }
}
