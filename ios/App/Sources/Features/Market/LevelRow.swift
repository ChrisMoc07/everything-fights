import Charts
import SwiftUI
import EverythingFightsKit

struct LevelRow: View {
    let label: String
    let level: PriceLevel
    let color: Color
    let maxQty: Int

    var body: some View {
        HStack {
            Text(label.uppercased()).font(.system(size: 10, weight: .heavy, design: .rounded)).foregroundStyle(color).frame(width: 36, alignment: .leading)
            Text("\(level.price)").font(.system(.body, design: .rounded).weight(.bold).monospacedDigit())
            Spacer()
            Text("\(level.quantity) · \(level.orders) order\(level.orders == 1 ? "" : "s")")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(alignment: .trailing) {
            GeometryReader { g in
                RoundedRectangle(cornerRadius: 6)
                    .fill(color.opacity(0.14))
                    .frame(width: g.size.width * CGFloat(level.quantity) / CGFloat(maxQty))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}
