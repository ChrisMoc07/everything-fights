import SwiftUI
import EverythingFightsKit

/// Set "tell me when it goes above/below X" for one fighter.
struct PriceAlertSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let type: FighterType
    let lastPrice: Int
    @State private var direction: PriceAlert.Direction = .below
    @State private var price = 1

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("When the price goes", selection: $direction) {
                        Text("Below").tag(PriceAlert.Direction.below)
                        Text("Above").tag(PriceAlert.Direction.above)
                    }
                    .pickerStyle(.segmented)
                    Stepper(value: $price, in: 1...1_000_000) {
                        HStack {
                            Text("Price")
                            Spacer()
                            Text("\(price) coins").font(.system(.body, design: .rounded).weight(.bold).monospacedDigit())
                        }
                    }
                    Button {
                        model.addAlert(type, direction: direction, price: price)
                        dismiss()
                    } label: {
                        Label("Add alert", systemImage: "bell.badge.fill")
                    }
                    .disabled(model.state.watchlist.alerts.count >= Watchlist.maxAlerts)
                } header: {
                    Text("Now \(lastPrice) coins")
                } footer: {
                    Text("Checked whenever market prices refresh. Each alert goes off once.")
                }

                let mine = model.state.watchlist.alerts(for: type.id)
                if !mine.isEmpty {
                    Section("Your \(type.name) alerts") {
                        ForEach(mine) { a in
                            HStack {
                                Image(systemName: a.direction == .above ? "arrow.up.right" : "arrow.down.right")
                                    .foregroundStyle(a.direction == .above ? Theme.positive : Theme.negative)
                                Text("\(a.direction == .above ? "Above" : "Below") \(a.price)")
                                Spacer()
                                if a.fired {
                                    Button("Re-arm") { model.rearmAlert(a.id) }.font(.caption.weight(.bold))
                                } else {
                                    Text("waiting").font(.caption).foregroundStyle(Theme.textSecondary)
                                }
                            }
                            .swipeActions { Button("Delete", role: .destructive) { model.removeAlert(a.id) } }
                        }
                    }
                }
            }
            .navigationTitle("\(type.name) alerts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .onAppear {
                // start just under the current price; that's the alert most people want
                price = max(1, lastPrice - max(1, lastPrice / 10))
            }
        }
    }
}
