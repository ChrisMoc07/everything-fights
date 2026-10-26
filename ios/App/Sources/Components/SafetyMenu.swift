import SwiftUI
import EverythingFightsKit

/// "…" menu for another player: report or block.
struct SafetyMenu: View {
    @Environment(AppModel.self) private var model
    let player: String
    var offerId: Int?
    @State private var confirmBlock = false

    var body: some View {
        Menu {
            Menu {
                ForEach(ReportReason.allCases, id: \.self) { reason in
                    Button(reason.label) { Task { await model.report(player, reason: reason, offerId: offerId) } }
                }
            } label: {
                Label("Report", systemImage: "flag")
            }
            Button(role: .destructive) { confirmBlock = true } label: { Label("Block \(player)", systemImage: "hand.raised") }
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(Theme.textSecondary)
                .accessibilityLabel("More options for \(player)")
        }
        .confirmationDialog("Block \(player)? Neither of you can send the other offers.", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) { Task { await model.block(player) } }
        }
    }
}
