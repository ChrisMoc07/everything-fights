import SwiftUI
import EverythingFightsKit

/// Direct trades with other players. Offers waiting on you come first.
struct TradesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var composing = false
    var to = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Offers", selection: $tab) {
                        Text("For you\(model.offers.waiting.isEmpty ? "" : " (\(model.offers.waiting.count))")").tag(0)
                        Text("Sent").tag(1)
                    }
                    .pickerStyle(.segmented)

                    if let err = model.offerError {
                        Label(err, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                    }

                    let list = tab == 0 ? model.offers.incoming : model.offers.outgoing
                    if list.isEmpty {
                        ContentUnavailableView(tab == 0 ? "No offers yet" : "Nothing sent",
                                               systemImage: "arrow.left.arrow.right",
                                               description: Text(tab == 0 ? "When someone wants your fighters, it shows up here."
                                                                          : "Offer coins or fighters for someone else's."))
                            .padding(.top, 40)
                    }
                    ForEach(list.sorted { ($0.status == .open ? 0 : 1, -$0.id) < ($1.status == .open ? 0 : 1, -$1.id) }) { o in
                        OfferCard(offer: o)
                    }
                    Text("Nothing is locked while an offer is open. Both sides are checked the moment it's accepted, and the swap happens all at once.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.top, 6)
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground(colors: [Color(hex: "#7AA2FF"), Theme.positive], intensity: 0.18))
            .navigationTitle("Trades")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { composing = true } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("New offer")
                        .disabled(!model.isSignedIn)
                }
            }
            .refreshable { await model.refreshOffers() }
            .task { await model.refreshOffers() }
            .sheet(isPresented: $composing) { OfferComposer(draft: OfferDraft(to: to)) }
        }
    }
}
