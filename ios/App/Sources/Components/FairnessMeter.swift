import SwiftUI
import EverythingFightsKit

/// A little balance bar: where a deal sits between "you lose" and "you win", at market prices.
struct FairnessMeter: View {
    let fairness: Fairness

    private var color: Color {
        switch fairness.verdict {
        case .great: return Theme.positive
        case .fair: return Color(hex: "#7AA2FF")
        case .poor: return Theme.negative
        }
    }

    private var label: String {
        switch fairness.verdict {
        case .great: return "Good for you"
        case .fair: return "About even"
        case .poor: return "You'd lose value"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label.uppercased()).font(.system(size: 11, weight: .heavy, design: .rounded)).tracking(1.2).foregroundStyle(color)
                Spacer()
                Text("\(fairness.youGive) → \(fairness.youGet)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [Theme.negative.opacity(0.35), .white.opacity(0.08), Theme.positive.opacity(0.35)],
                                                  startPoint: .leading, endPoint: .trailing))
                    Rectangle().fill(.white.opacity(0.3)).frame(width: 1).offset(x: g.size.width / 2)
                    Circle()
                        .fill(color)
                        .frame(width: 14, height: 14)
                        .shadow(color: color.opacity(0.8), radius: 6)
                        .offset(x: (g.size.width - 14) * (fairness.balance + 1) / 2)
                }
            }
            .frame(height: 14)
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: fairness)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label). You give about \(fairness.youGive) coins of value and get \(fairness.youGet).")
    }
}
