import SwiftUI
import EverythingFightsKit

/// Small caps section heading.
struct SectionTitle: View {
    let text: String
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text.uppercased())
                .font(.system(.caption, design: .rounded).weight(.heavy))
                .tracking(1.6)
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            if let trailing {
                Text(trailing).font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
        }
    }
}
