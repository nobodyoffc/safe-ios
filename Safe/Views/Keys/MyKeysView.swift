import SwiftUI
import FCCore
import FCDomain
import FCUI

/// My Keys: every key in the vault, the ones that can sign and the ones
/// only watched. Android's `MyKeysActivity`.
struct MyKeysView: View {
    let session: SafeSession

    @State private var selecting = false
    @State private var selection: Set<String> = []
    @State private var detail: KeyInfo?
    @State private var sheet: Sheet?
    @State private var confirmDelete = false
    @State private var notice: Notice?

    private enum Sheet: String, Identifiable {
        case importKeys, newKeys, phrase, mnemonic, export
        var id: String { rawValue }
    }

    private var chosen: [KeyInfo] {
        selecting ? session.keys.filter { selection.contains($0.fid) } : session.keys
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.keys.isEmpty {
                EmptyHint(title: "No keys yet", systemImage: "key",
                          detail: "Tap + to import a key, make random ones, or derive one from a phrase.")
                Spacer(minLength: 0)
            } else {
                List {
                    Section {
                        ForEach(session.keys) { key in
                            row(key)
                        }
                    } header: {
                        Text("\(String(session.keys.count)) keys, \(String(session.signingKeys.count)) can sign")
                    } footer: {
                        NoticeLine(notice: notice)
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("My Keys")
        .bottomBar {
            if selecting {
                Button { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                    .disabled(selection.isEmpty)
                    .tint(.red)
            }
            Button {
                selecting.toggle()
                selection = []
            } label: {
                Label("Select", systemImage: selecting ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .disabled(session.keys.isEmpty)
            .accessibilityIdentifier("keys.select")
            Button { sheet = .export } label: { Label("Export", systemImage: "square.and.arrow.up") }
                .disabled(chosen.filter(\.hasPrivkey).isEmpty)
                .accessibilityIdentifier("keys.export")
            Menu {
                Button("Import keys") { sheet = .importKeys }
                Button("Random keys / Find a nice FID") { sheet = .newKeys }
                Button("Input phrase") { sheet = .phrase }
                Button("Import mnemonic") { sheet = .mnemonic }
            } label: {
                Label("Add", systemImage: "plus")
            }
            .accessibilityIdentifier("keys.add")
        }
        .sheet(item: $detail) { key in
            KeyDetailSheet(session: session, fid: key.fid)
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .importKeys: ImportKeysSheet(session: session)
            case .newKeys: NewKeysSheet(session: session)
            case .phrase: PhraseKeySheet(session: session)
            case .mnemonic: MnemonicKeySheet(session: session)
            case .export: ExportKeysSheet(session: session, keys: chosen.filter(\.hasPrivkey))
            }
        }
        .confirmationDialog(
            "Delete \(String(selection.count)) keys? A key that is not backed up is lost for good.",
            isPresented: $confirmDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                do {
                    try session.removeKeys(Array(selection))
                    selection = []
                    selecting = false
                } catch {
                    notice = .error(error)
                }
            }
        }
    }

    private func row(_ key: KeyInfo) -> some View {
        Button {
            if selecting {
                if selection.contains(key.fid) { selection.remove(key.fid) } else { selection.insert(key.fid) }
            } else {
                detail = key
            }
        } label: {
            HStack {
                if selecting {
                    Image(systemName: selection.contains(key.fid) ? "checkmark.square.fill" : "square")
                        .foregroundStyle(selection.contains(key.fid) ? Color.accentColor : Color.secondary)
                        .imageScale(.large)
                }
                FidLine(fid: key.fid, label: key.label,
                        note: key.hasPrivkey ? nil : String(localized: "Watch-only"))
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("key.\(key.fid)")
    }
}

/// One key: its label, FID, public key and addresses on other chains, and
/// behind the password, its private key.
struct KeyDetailSheet: View {
    let session: SafeSession
    let fid: String
    @Environment(\.dismiss) private var dismiss

    @State private var label = ""
    @State private var gate = false
    @State private var prikeyHex: String?
    @State private var showFidQr = false
    @State private var showPubkeyQr = false
    @State private var confirmDelete = false
    @State private var notice: Notice?

    private var key: KeyInfo? { session.key(fid: fid) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    FidAvatarView(fid: fid, size: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(key?.hasPrivkey == true ? "Signing key" : "Watch-only")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        CopyableText(fid, font: .system(.callout, design: .monospaced))
                    }
                }
                HStack(alignment: .bottom) {
                    PlainField(label: String(localized: "Label"), text: $label)
                    Button("Save") {
                        do {
                            try session.setKeyLabel(fid: fid, label: label.trimmingCharacters(in: .whitespaces))
                            notice = .info(String(localized: "Label saved"))
                        } catch {
                            notice = .error(error)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(label == (key?.label ?? ""))
                }
                NoticeLine(notice: notice)
                ToolResultTable(rows: rows)
                if let prikeyHex {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Anyone who sees this controls the key.", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.orange)
                        ToolResultTable(rows: prikeyRows(prikeyHex))
                    }
                }
            }
            .padding(16)
        }
        .sheetFrame(width: 520, height: 640)
        .bottomBar {
            Button { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                .tint(.red)
            Menu {
                Button("FID") { showFidQr = true }
                if key?.pubkey != nil {
                    // The public key alone: MyCoins adds it as a watch-only
                    // key and brings its unsigned TXs here to sign. Never the
                    // key's record, which carries the private key cipher.
                    Button("Public key, for watch-only wallets such as MyCoins") { showPubkeyQr = true }
                }
            } label: { Label("QR code", systemImage: "qrcode") }
                .accessibilityIdentifier("key.qr")
            if key?.hasPrivkey == true {
                Button {
                    if prikeyHex == nil { gate = true } else { prikeyHex = nil }
                } label: {
                    Label("Show private key", systemImage: prikeyHex == nil ? "eye" : "eye.slash")
                }
                .accessibilityIdentifier("key.reveal")
            }
        }
        .onAppear { label = key?.label ?? "" }
        .sheet(isPresented: $gate) {
            PasswordGateSheet(session: session, reason: "Enter your password to show the private key.") {
                reveal()
            }
        }
        .sheet(isPresented: $showFidQr) {
            QrDisplaySheet(title: "FID", content: fid) { showFidQr = false }
        }
        .sheet(isPresented: $showPubkeyQr) {
            QrDisplaySheet(title: String(localized: "Public key"), content: key?.pubkey.map(Hex.encode) ?? "") {
                showPubkeyQr = false
            }
        }
        .confirmationDialog(
            "Delete this key? A key that is not backed up is lost for good.",
            isPresented: $confirmDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                try? session.removeKeys([fid])
                dismiss()
            }
        }
    }

    private var rows: [(String, String)] {
        var rows: [(String, String)] = [("FID", fid)]
        if let pubkey = key?.pubkey {
            let hex = Hex.encode(pubkey)
            rows.append((String(localized: "Public key"), hex))
            if let addresses = try? ChainAddresses.fromPubkey(hex) {
                for (chain, address) in addresses where chain != .fch {
                    rows.append((chain.rawValue, address))
                }
            }
        }
        return rows
    }

    private func prikeyRows(_ hex: String) -> [(String, String)] {
        guard let data = Hex.decodeOrNil(hex) else { return [] }
        return [
            (String(localized: "Private key (hex)"), hex),
            (String(localized: "Private key (WIF compressed)"), WifPrivkey.encode(privkey: data, compressed: true)),
        ]
    }

    private func reveal() {
        guard let key else { return }
        do {
            prikeyHex = Hex.encode(try session.prikey(of: key))
        } catch {
            notice = .error(error)
        }
    }
}

/// Android's `ChangePasswordActivity`.
struct ChangePasswordSheet: View {
    let session: SafeSession
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var old = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var working = false
    @State private var notice: Notice?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Change password").font(.title3.bold())
            Text("The vault's records stay as they are: only the password that opens them changes. Backups made under the old password still need the old password.")
                .font(.callout)
                .foregroundStyle(.secondary)
            SecretField(label: String(localized: "Current password"), text: $old)
            SecretField(label: String(localized: "New password"), text: $new)
            SecretField(label: String(localized: "Confirm new password"), text: $confirm)
            NoticeLine(notice: notice)
            if working { ProgressView() }
        }
        .padding(16)
        .sheetFrame(width: 440)
        .bottomBar {
            Button {
                Task { await change() }
            } label: {
                Text("Change").frame(minHeight: 30)
            }
            .disabled(working || old.isEmpty || new.isEmpty || confirm.isEmpty)
            .accessibilityIdentifier("password.change")
        }
        .interactiveDismissDisabled(working)
    }

    private func change() async {
        notice = nil
        guard new.count >= VaultStore.minPasswordLength else {
            notice = .error(String(localized: "Password must be at least \(String(VaultStore.minPasswordLength)) characters long"))
            return
        }
        guard new == confirm else {
            notice = .error(String(localized: "Passwords do not match"))
            return
        }
        working = true
        defer { working = false }
        do {
            try await appState.changePassword(old: Data(old.utf8), new: Data(new.utf8))
            old = ""; new = ""; confirm = ""
            notice = .info(String(localized: "Password changed."))
        } catch {
            notice = .error(error)
        }
    }
}
