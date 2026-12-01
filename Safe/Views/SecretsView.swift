import SwiftUI
import UniformTypeIdentifiers
import FCCore
import FCDomain
import FCUI

/// Secrets: passwords, notes, spare keys — anything worth encrypting.
/// Android's `SecretActivity`.
struct SecretsView: View {
    let session: SafeSession

    @State private var query = ""
    @State private var selecting = false
    @State private var selection: Set<String> = []
    @State private var detail: SafeSecret?
    @State private var sheet: Sheet?
    @State private var confirmDelete = false
    @State private var notice: Notice?

    private enum Sheet: String, Identifiable {
        case add, export, importSecrets
        var id: String { rawValue }
    }

    private var shown: [SafeSecret] {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return session.secrets }
        return session.secrets.filter {
            $0.title.lowercased().contains(needle) || $0.memo.lowercased().contains(needle)
                || $0.type.lowercased().contains(needle)
        }
    }

    private var chosen: [SafeSecret] {
        selecting ? session.secrets.filter { selection.contains($0.id) } : session.secrets
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.secrets.isEmpty {
                EmptyHint(title: "No secrets yet", systemImage: "lock.doc",
                          detail: "Tap + to save a password, a note or a key.")
                Spacer(minLength: 0)
            } else {
                SearchField(String(localized: "Search title, type or memo"), text: $query, maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                List {
                    ForEach(shown) { secret in row(secret) }
                    NoticeLine(notice: notice)
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Secrets")
        .bottomBar(more: {
            Menu {
                Button("Export secrets") { sheet = .export }
                    .disabled(chosen.isEmpty)
                Button("Import secrets") { sheet = .importSecrets }
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("secrets.more")
        }) {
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
            .disabled(session.secrets.isEmpty)
            Button { sheet = .add } label: { Label("Add", systemImage: "plus") }
                .accessibilityIdentifier("secrets.add")
        }
        .sheet(item: $detail) { secret in
            SecretDetailSheet(session: session, secretId: secret.id)
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .add: SecretEditorSheet(session: session, editing: nil)
            case .export: ExportSecretsSheet(session: session, secrets: chosen)
            case .importSecrets: ImportSecretsSheet(session: session)
            }
        }
        .confirmationDialog("Delete \(String(selection.count)) secrets?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                do {
                    try session.removeSecrets(Array(selection))
                    selection = []
                    selecting = false
                } catch {
                    notice = .error(error)
                }
            }
        }
    }

    private func row(_ secret: SafeSecret) -> some View {
        Button {
            if selecting {
                if selection.contains(secret.id) { selection.remove(secret.id) } else { selection.insert(secret.id) }
            } else {
                detail = secret
            }
        } label: {
            HStack(spacing: 12) {
                if selecting {
                    Image(systemName: selection.contains(secret.id) ? "checkmark.square.fill" : "square")
                        .foregroundStyle(selection.contains(secret.id) ? Color.accentColor : Color.secondary)
                        .imageScale(.large)
                }
                Image(systemName: Self.symbol(for: secret.type))
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(secret.title).font(.body.weight(.medium)).lineLimit(1)
                    Text(secret.memo.isEmpty ? secret.type : "\(secret.type) · \(secret.memo)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("secret.\(secret.title)")
    }

    static func symbol(for type: String) -> String {
        switch SecretKind(rawValue: type) {
        case .password: return "ellipsis.rectangle"
        case .text: return "doc.text"
        case .prikey: return "key"
        case .symkey: return "key.horizontal"
        case .totp: return "timer"
        case .secret, nil: return "lock"
        }
    }
}

/// One secret. Its content stays hidden until asked for.
struct SecretDetailSheet: View {
    let session: SafeSession
    let secretId: String
    @Environment(\.dismiss) private var dismiss

    @State private var content: String?
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var notice: Notice?

    private var secret: SafeSecret? { session.secrets.first { $0.id == secretId } }

    var body: some View {
        ScrollView {
            if let secret {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Image(systemName: SecretsView.symbol(for: secret.type)).font(.title2).foregroundStyle(Color.accentColor)
                        Text(secret.title).font(.title3.bold())
                    }
                    ToolResultTable(rows: [
                        (String(localized: "Type"), secret.type),
                        (String(localized: "Memo"), secret.memo),
                    ].filter { !$0.1.isEmpty })
                    if let content {
                        OutputBox(label: String(localized: "Content"), text: content)
                    } else {
                        Text("The content is hidden. Tap the eye to show it.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    NoticeLine(notice: notice)
                }
                .padding(16)
            }
        }
        .sheetFrame(width: 520, height: 560)
        .bottomBar {
            Button { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                .tint(.red)
            Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
            Button {
                guard let secret else { return }
                do {
                    copyToClipboard(try session.content(of: secret))
                    notice = .info(String(localized: "Copied to clipboard"))
                } catch {
                    notice = .error(error)
                }
            } label: { Label("Copy", systemImage: "doc.on.doc") }
            Button {
                guard let secret else { return }
                if content != nil { content = nil; return }
                do { content = try session.content(of: secret) } catch { notice = .error(error) }
            } label: {
                Label("Show", systemImage: content == nil ? "eye" : "eye.slash")
            }
            .accessibilityIdentifier("secret.show")
        }
        .sheet(isPresented: $editing, onDismiss: { if secret == nil { dismiss() } }) {
            if let secret { SecretEditorSheet(session: session, editing: secret) }
        }
        .confirmationDialog("Delete this secret?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                try? session.removeSecrets([secretId])
                dismiss()
            }
        }
    }
}

/// Create or edit a secret — Android's `CreateSecretActivity` and
/// `UpdateSecretActivity`.
struct SecretEditorSheet: View {
    let session: SafeSession
    let editing: SafeSecret?
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var kind: SecretKind = .password
    @State private var content = ""
    @State private var memo = ""
    @State private var notice: Notice?
    @State private var randomLength = 32
    @State private var randomEncoding: RandomEncoding = .hex

    /// How generated bytes are written into the content.
    enum RandomEncoding: String, CaseIterable, Hashable {
        case hex = "Hex"
        case base32 = "Base32"
    }

    static let randomLengths = [16, 20, 24, 32, 48, 64]

    /// Kinds whose content can be random bytes; a password has its own
    /// generator and text has none.
    private var takesRandomBytes: Bool {
        kind == .prikey || kind == .symkey || kind == .totp || kind == .secret
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(editing == nil ? "New secret" : "Edit secret").font(.title3.bold())
                PlainField(label: String(localized: "Title"), text: $title)
                ChoiceChips("Type", selection: $kind, options: SecretKind.allCases.map { ($0, $0.title) })
                InputBox(label: String(localized: "Content"), text: $content, maxLines: 8) {
                    if kind == .password || takesRandomBytes {
                        IconButton("dice", "Random") { content = randomContent() }
                            .accessibilityIdentifier("secret.random")
                    }
                }
                if takesRandomBytes {
                    randomOptions
                }
                PlainField(label: String(localized: "Memo"), text: $memo)
                NoticeLine(notice: notice)
            }
            .padding(16)
        }
        .sheetFrame(width: 520, height: 600)
        .bottomBar {
            Button { save() } label: { Label("Save", systemImage: "checkmark") }
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || content.isEmpty)
                .accessibilityIdentifier("secret.save")
        }
        .onAppear {
            guard let editing else { return }
            title = editing.title
            memo = editing.memo
            kind = SecretKind(rawValue: editing.type) ?? .secret
            content = (try? session.content(of: editing)) ?? ""
            applyRandomDefaults()
        }
        .onChange(of: kind) { applyRandomDefaults() }
    }

    /// The length and encoding of the dice's bytes.
    private var randomOptions: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("Bytes", selection: $randomLength) {
                    ForEach(Self.randomLengths, id: \.self) { length in
                        Text("\(String(length)) bytes").tag(length)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("\(String(randomLength)) bytes")
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            }
            .accessibilityIdentifier("secret.randomLength")
            ChoiceChips("Encoding", selection: $randomEncoding,
                        options: RandomEncoding.allCases.map { ($0, $0.rawValue) })
        }
    }

    /// 16 bytes in Base32 for a TOTP seed, 32 bytes in hex for the rest.
    private func applyRandomDefaults() {
        if kind == .totp {
            randomLength = 16
            randomEncoding = .base32
        } else {
            randomLength = 32
            randomEncoding = .hex
        }
    }

    /// Random bytes of the chosen length and encoding; 20 characters for
    /// a password, from an alphabet without the look-alikes.
    private func randomContent() -> String {
        if takesRandomBytes {
            let bytes = randomBytes(randomLength)
            switch randomEncoding {
            case .hex: return Hex.encode(bytes)
            case .base32: return Base32.encode(bytes)
            }
        }
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%^&*-_=+")
        // `Int.random` draws from the system's generator, which is a
        // cryptographic one on Apple platforms.
        return String((0 ..< 20).map { _ in alphabet[Int.random(in: 0 ..< alphabet.count)] })
    }

    private func save() {
        do {
            // A TOTP secret's content is its Base32 seed, kept canonical.
            let body = kind == .totp ? try TotpCodec.normalized(content) : content
            try session.saveSecret(
                title: title.trimmingCharacters(in: .whitespaces),
                type: kind.rawValue,
                memo: memo.trimmingCharacters(in: .whitespaces),
                content: body,
                replacing: editing?.id
            )
            dismiss()
        } catch {
            notice = .error(error)
        }
    }
}

/// Export or back up secrets.
struct ExportSecretsSheet: View {
    let session: SafeSession
    let secrets: [SafeSecret]

    @State private var mode: ExportMode = .randomPassword
    @State private var gate = false
    @State private var working = false
    @State private var result: ExportResult?
    @State private var notice: Notice?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Export secrets").font(.title3.bold())
                Text("\(String(secrets.count)) secrets will be exported.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                ExportModeChooser(mode: $mode)
                NoticeLine(notice: notice)
                if working {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Working…").foregroundStyle(.secondary)
                    }
                }
                if let result {
                    ExportResultView(result: result, fileName: "safe-secrets-\(BackupTime.stamp()).json",
                                     qrTitle: String(localized: "Exported secrets"), qrFileBase: "secrets")
                }
            }
            .padding(16)
        }
        .sheetFrame(width: 520, height: 640)
        .bottomBar {
            Button { gate = true } label: { Label("Export", systemImage: "square.and.arrow.up") }
                .disabled(working || secrets.isEmpty)
                .accessibilityIdentifier("export.run")
        }
        .sheet(isPresented: $gate) {
            PasswordGateSheet(session: session, reason: "Enter your password to export secrets.") {
                Task { await run() }
            }
        }
    }

    private func run() async {
        notice = nil
        result = nil
        working = true
        defer { working = false }
        do {
            let plain = try secrets.map { secret in
                Backup.PlainSecret(id: secret.id, title: secret.title, type: secret.type,
                                   memo: secret.memo, content: try session.content(of: secret))
            }
            let chosen = mode
            let appPassword = session.passwordCopy
            result = try await Task.detached(priority: .userInitiated) {
                try Backup.exportSecrets(plain, mode: chosen, appPassword: appPassword)
            }.value
        } catch {
            notice = .error(error)
        }
    }
}

/// Import secrets from a backup made by any Safe.
struct ImportSecretsSheet: View {
    let session: SafeSession

    @State private var text = ""
    @State private var password = ""
    @State private var working = false
    @State private var notice: Notice?

    private var scan: Backup.SecretScan { Backup.scanSecrets(text) }

    var body: some View {
        let scan = scan
        VStack(alignment: .leading, spacing: 14) {
            Text("Import secrets").font(.title3.bold())
            InputBox(label: String(localized: "Backup of secrets"),
                     prompt: String(localized: "Paste, scan or open a backup"), text: $text, maxLines: 8,
                     appendScans: true) {
                IconButton("folder", "From a file") { Task { await pickFile() } }
            }
            BackupScanProgress(text: text)
            if !text.isEmpty {
                Text(scan.isEmpty
                     ? String(localized: "No secrets were found in that text.")
                     : String(localized: "\(String(scan.plain.count + scan.sealed.count)) secrets found, \(String(scan.sealed.count)) of them encrypted."))
                    .font(.callout)
                    .foregroundStyle(scan.isEmpty ? Color.red : Color.secondary)
            }
            if scan.needsPassword {
                if let hint = scan.hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
                SecretField(label: String(localized: "Password of the backup"), text: $password)
            }
            NoticeLine(notice: notice)
            if working {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Working…").foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .sheetFrame(width: 520)
        .bottomBar {
            Button {
                Task { await run() }
            } label: {
                Label("Import", systemImage: "square.and.arrow.down")
            }
            .disabled(working || scan.isEmpty || (scan.needsPassword && password.isEmpty))
            .accessibilityIdentifier("import.run")
        }
        .interactiveDismissDisabled(working)
    }

    private func pickFile() async {
        guard let url = await FilePanel.open(types: [.item]).first else { return }
        if let content = try? String(contentsOf: url, encoding: .utf8) {
            text = content
        } else {
            notice = .error(String(localized: "That file is not text."))
        }
    }

    private func run() async {
        notice = nil
        working = true
        defer { working = false }
        let found = scan
        let secret = password.isEmpty ? nil : Data(password.utf8)
        do {
            let opened = try await Task.detached(priority: .userInitiated) {
                try Backup.openSecrets(found, password: secret)
            }.value
            for item in opened {
                try session.saveSecret(title: item.title, type: item.type, memo: item.memo,
                                       content: item.content, id: item.id)
            }
            let short = JsonObjects.shortfall(text, imported: found.plain.count + found.sealed.count)
            text = ""
            password = ""
            notice = short.map { Notice(text: String(localized: "Saved \(String(opened.count)) secrets") + ". " + $0, isError: true) }
                ?? .info(String(localized: "Saved \(String(opened.count)) secrets"))
        } catch {
            notice = .error(error)
        }
    }
}
