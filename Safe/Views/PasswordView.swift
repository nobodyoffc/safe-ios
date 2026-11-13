import SwiftUI
import FCUI

/// The locked app: one password field. **Unlock** opens the vault the
/// password belongs to; **Create new password** makes another vault.
///
/// A password is a vault, as on Android: there is no list of vaults to
/// pick from, and the screen says nothing about how many exist — except
/// on a device with none at all, where it goes straight to creating one.
struct PasswordView: View {
    @Environment(AppState.self) private var appState

    @State private var password = ""
    @State private var working = false
    @State private var creating = false
    @State private var hasVaults = !VaultStore.list().isEmpty

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "lock.shield")
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor)
            Text("Safe").font(.largeTitle.bold())
            Text("Protect your passwords, keys, secrets and privacy with cryptography")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if hasVaults {
                VStack(spacing: 12) {
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .fieldInputStyle()
                        .frame(maxWidth: 360)
                        .onSubmit { Task { await unlock() } }
                        .disabled(working)
                        .accessibilityIdentifier("unlock.password")

                    if let error = appState.lastError {
                        Text(error).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center)
                    } else if let notice = appState.lockNotice {
                        Text(notice).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }

                    Button {
                        Task { await unlock() }
                    } label: {
                        HStack(spacing: 8) {
                            if working { ProgressView().controlSize(.small) }
                            Text(working ? "Verifying password..." : "Unlock")
                        }
                        .frame(maxWidth: 328)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(working || password.isEmpty)
                    .accessibilityIdentifier("unlock.confirm")

                    Button("Create new password") { creating = true }
                        .disabled(working)
                        .padding(.top, 4)
                        .accessibilityIdentifier("unlock.create")
                }
            } else {
                Button {
                    creating = true
                } label: {
                    Text("Create Password").frame(maxWidth: 328)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("unlock.create")

                if let error = appState.lastError {
                    Text(error).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center)
                }
            }
            Spacer()
            Text("Only offline data is truly safe. Please keep your device offline. Turn off WIFI, mobile data, Bluetooth, etc.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $creating, onDismiss: { hasVaults = !VaultStore.list().isEmpty }) {
            CreatePasswordSheet()
        }
    }

    private func unlock() async {
        guard !working, !password.isEmpty else { return }
        working = true
        defer { working = false }
        let data = Data(password.utf8)
        password = ""
        await appState.unlock(password: data)
    }
}

/// Android's `CreatePasswordActivity`: the password twice, six characters
/// at least, and a reminder that nothing can recover it.
struct CreatePasswordSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var confirm = ""
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Create Password").font(.title3.bold())
            Text("Each password opens its own vault. It cannot be recovered: if you forget it, what it protects is gone. Back up your keys once you have added them.")
                .font(.callout)
                .foregroundStyle(.secondary)
            SecretField(label: String(localized: "Password"), text: $password)
            SecretField(label: String(localized: "Confirm Password"), text: $confirm)
            if let problem {
                Text(problem).font(.callout).foregroundStyle(.red)
            }
            if working {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Working…").foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .sheetFrame(width: 440)
        .bottomBar {
            Button {
                Task { await create() }
            } label: {
                Text("Create").frame(minHeight: 30)
            }
            .disabled(working || password.isEmpty || confirm.isEmpty)
            .accessibilityIdentifier("create.confirm")
        }
        .interactiveDismissDisabled(working)
    }

    private func create() async {
        guard !working else { return }
        problem = nil
        guard password.count >= VaultStore.minPasswordLength else {
            problem = String(localized: "Password must be at least \(String(VaultStore.minPasswordLength)) characters long")
            return
        }
        guard password == confirm else {
            problem = String(localized: "Passwords do not match")
            return
        }
        working = true
        defer { working = false }
        await appState.create(password: Data(password.utf8))
        if let error = appState.lastError {
            problem = error
            appState.lastError = nil
        } else {
            dismiss()
        }
    }
}
