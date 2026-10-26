import AuthenticationServices
import SwiftUI
import EverythingFightsKit

/// Sign in with Apple, plus the test-server login for development.
struct AccountSection: View {
    @Environment(AppModel.self) private var model
    @State private var nonce = PlayerName.nonce()
    @State private var devName = ""

    var body: some View {
        Section {
            if model.isSignedIn {
                LabeledContent("Player", value: model.state.playerID ?? "?")
                Button("Sync now") { Task { await model.sync() } }.disabled(model.isSyncing)
                Button("Sign out", role: .destructive) { model.signOut() }
            } else {
                SignInWithAppleButton(.signIn) { request in
                    nonce = PlayerName.nonce()
                    request.requestedScopes = [.fullName]
                    request.nonce = AppleSignIn.sha256(nonce)
                } onCompletion: { result in
                    switch result {
                    case let .success(auth):
                        guard let c = AppleSignIn.credential(from: auth) else { return }
                        let raw = nonce
                        Task { await model.signInWithApple(c, nonce: raw) }
                    case .failure:
                        break // they closed the sheet
                    }
                }
                .signInWithAppleButtonStyle(.white)
                .frame(height: 48)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

                DisclosureGroup("Test server login") {
                    TextField("Player name", text: $devName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Sign in") { Task { await model.signIn(playerID: devName) } }
                        .disabled(!PlayerName.isValid(devName))
                }
            }
            if let msg = model.lastSyncMessage { Text(msg).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text("Account")
        } footer: {
            if !model.isSignedIn { Text("Apple only shares a private id with us. Your photos never leave your phone.") }
        }
        .sheet(item: Binding(get: { model.pendingApple }, set: { if $0 == nil { model.pendingApple = nil } })) {
            ChooseNameView(suggestion: $0.suggestion)
        }
    }
}
