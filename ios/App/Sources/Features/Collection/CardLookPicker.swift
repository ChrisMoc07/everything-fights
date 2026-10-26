import SwiftUI
import EverythingFightsKit

/// Choose a finish and flare for one fighter type. Locked ones say what mastery they need.
struct CardLookPicker: View {
    @Environment(AppModel.self) private var model
    let type: FighterType

    var body: some View {
        let level = model.progress.masteryLevel(type.id)
        let look = model.progress.look(for: type.id)
        let tint = Theme.elementColor(type.element)
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Card look", trailing: "unlocked by mastery")
            row("Finish", CardFinish.allCases, selected: look.finish, level: level, tint: tint) { f in
                model.setLook(CardLook(finish: f, flare: look.flare), for: type)
            }
            row("Flare", CardFlare.allCases, selected: look.flare, level: level, tint: tint) { f in
                model.setLook(CardLook(finish: look.finish, flare: f), for: type)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22, tint: tint)
    }

    private func row<T: Hashable>(_ title: String, _ all: [T], selected: T, level: Int, tint: Color, pick: @escaping (T) -> Void) -> some View
        where T: LookOption {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 10, weight: .heavy, design: .rounded)).tracking(1.2).foregroundStyle(Theme.textSecondary)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(all, id: \.self) { option in
                        let locked = option.unlockLevel > level
                        Button {
                            guard !locked else { Haptics.shared.warning(); return }
                            Haptics.shared.selection()
                            withAnimation(.snappy) { pick(option) }
                        } label: {
                            HStack(spacing: 5) {
                                if locked { Image(systemName: "lock.fill").font(.system(size: 10, weight: .bold)) }
                                Text(option.displayName).font(.system(.caption, design: .rounded).weight(.bold))
                                if locked { Text("★\(option.unlockLevel)").font(.system(size: 10, weight: .heavy)) }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(option == selected ? tint.opacity(0.3) : .white.opacity(0.06), in: Capsule())
                            .overlay(Capsule().strokeBorder(option == selected ? tint : .clear, lineWidth: 1.5))
                            .foregroundStyle(locked ? Theme.textSecondary : Theme.text)
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(locked ? "\(option.displayName), needs \(option.unlockLevel) mastery stars" : option.displayName)
                        .accessibilityAddTraits(option == selected ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// What the picker needs from a finish or flare.
protocol LookOption {
    var unlockLevel: Int { get }
    var displayName: String { get }
}

extension CardFinish: LookOption {}
extension CardFlare: LookOption {}
