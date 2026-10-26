import SwiftUI
import EverythingFightsKit

/// First Apple sign-in: pick the name other players will see.
struct ChooseNameView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var name: String
    @State private var available: Bool?
    @State private var error: String?
    @State private var saving = false

    init(suggestion: String) {
        _name = State(initialValue: suggestion)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Pick your name").font(Theme.display(30))
            Text("It's what other players see on the ladder and in trades. You can't change it later.")
                .font(.subheadline).foregroundStyle(Theme.textSecondary)
            HStack {
                TextField("name", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.title3, design: .rounded).weight(.bold))
                statusIcon
            }
            .padding(14)
            .glassCard(cornerRadius: 18, tint: available == false ? Theme.negative : Theme.accent)
            if let error { Label(error, systemImage: "exclamationmark.circle.fill").font(.footnote).foregroundStyle(.orange) }
            Spacer()
            Button {
                Task {
                    saving = true
                    error = await model.finishAppleSignIn(name: name)
                    saving = false
                    if error == nil { dismiss() }
                }
            } label: {
                if saving { ProgressView().tint(.white) } else { Text("That's me") }
            }
            .buttonStyle(GlowButtonStyle())
            .disabled(!PlayerName.isValid(name) || available == false || saving)
        }
        .padding(24)
        .background(AuroraBackground(intensity: 0.25))
        .presentationDetents([.medium])
        .interactiveDismissDisabled(saving)
        .task(id: name) {
            available = nil
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            available = await model.nameAvailable(name)
        }
    }

    @ViewBuilder private var statusIcon: some View {
        switch available {
        case true?: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.positive)
        case false?: Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.negative)
        case nil: ProgressView().opacity(PlayerName.isValid(name) ? 1 : 0)
        }
    }
}
