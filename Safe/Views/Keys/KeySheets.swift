import SwiftUI
import UniformTypeIdentifiers
import FCCore
import FCDomain
import FCUI

/// One box for every way a key arrives: a private key in hex or WIF, a
/// public key or FID to watch, a password cipher, or a backup from Safe or
/// Freer. Android's Import Keys screen.
struct ImportKeysSheet: View {
    let session: SafeSession

    @State private var text = ""
    @State private var label = ""
    @State private var password = ""
    @State private var working = false
    @State private var notice: Notice?

    private var kind: KeyInput.Kind { KeyInput.detect(text) }

    private var backup: KeyBackup? { kind == .backup ? KeyBackup.parse(text) : nil }

    private var needsPassword: Bool {
        if kind == .cipher { return true }
        if let backup { return backup.needsPassword && backup.password == nil }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import keys").font(.title3.bold())
            InputBox(
                label: String(localized: "Key, cipher or backup"),
                prompt: String(localized: "Private key, public key, FID, cipher or backup"),
                text: $text, maxLines: 8, appendScans: true
            ) {
                IconButton("folder", "From a file") { Task { await pickFile() } }
            }
            BackupScanProgress(text: text)
            Text(describe(kind))
                .font(.callout)
                .foregroundStyle(isProblem(kind) ? Color.red : Color.secondary)
                .accessibilityIdentifier("import.kind")
            if let hint = backup?.hint, needsPassword {
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
            if needsPassword {
                SecretField(label: String(localized: "Password of the cipher or backup"), text: $password)
            }
            if kind != .backup {
                PlainField(label: String(localized: "Label (optional)"), text: $label)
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
            Button { text = ""; password = ""; notice = nil } label: { Label("Clear", systemImage: "xmark.circle") }
                .disabled(text.isEmpty)
            Button {
                Task { await run() }
            } label: {
                Label("Import", systemImage: "square.and.arrow.down")
            }
            .disabled(working || !canImport)
            .accessibilityIdentifier("import.run")
        }
        .interactiveDismissDisabled(working)
    }

    private var canImport: Bool {
        switch kind {
        case .prikey, .pubkey, .fid: return true
        case .cipher: return !password.isEmpty
        case .backup: return backup != nil && (!needsPassword || !password.isEmpty)
        default: return false
        }
    }

    private func isProblem(_ kind: KeyInput.Kind) -> Bool {
        switch kind {
        case .badPrikey, .badPubkey, .badFid, .multiple, .unknown, .nonPasswordCipher: return true
        default: return false
        }
    }

    private func describe(_ kind: KeyInput.Kind) -> String {
        switch kind {
        case .empty: return String(localized: "Paste, scan or open what you want to import.")
        case .prikey: return String(localized: "A private key: it will be able to sign.")
        case .pubkey: return String(localized: "A public key: saved watch-only.")
        case .fid: return String(localized: "A FID: saved watch-only.")
        case .cipher: return String(localized: "A password cipher: enter the password it was made with.")
        case .nonPasswordCipher: return String(localized: "This cipher was not made with a password, so it cannot be opened here.")
        case .backup:
            guard let backup else { return String(localized: "JSON, but no key was found in it.") }
            if backup.itemClass == "Secret" {
                return String(localized: "This is a backup of secrets. Use Import secrets for it.")
            }
            return backup.needsPassword
                ? String(localized: "An encrypted backup of \(String(backup.entries.count)) keys.")
                : String(localized: "A backup of \(String(backup.entries.count)) keys, not encrypted.")
        case .badPrikey: return String(localized: "Looks like a private key, but it is not a valid one. Check each character.")
        case .badPubkey: return String(localized: "Looks like a public key, but it is not a valid one.")
        case .badFid: return String(localized: "Looks like a FID, but its checksum fails.")
        case .multiple: return String(localized: "Several items: only a backup may carry more than one key.")
        case .unknown: return String(localized: "Not a key, a cipher or a backup.")
        }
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
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = label.trimmingCharacters(in: .whitespaces)
        do {
            switch kind {
            case .prikey:
                guard let prikey = KeyInput.prikey32(from: input) else { return }
                try session.addKey(prikey: prikey, label: name)
                finished(saved: 1, failed: 0)
            case .pubkey:
                let pubkey = try Hex.decode(try PubkeyFormats.pubkey33(from: input))
                try session.addWatchOnly(fid: try FchAddress(publicKey: pubkey).fid, pubkey: pubkey, label: name)
                finished(saved: 1, failed: 0)
            case .fid:
                try session.addWatchOnly(fid: input, pubkey: nil, label: name)
                finished(saved: 1, failed: 0)
            case .cipher:
                let secret = Data(password.utf8)
                let opened = try await Task.detached(priority: .userInitiated) {
                    try Self.open(cipher: input, password: secret)
                }.value
                try save(opened, fallbackLabel: name)
            case .backup:
                guard let backup else { return }
                let secret = backup.password.map { Data($0.utf8) } ?? Data(password.utf8)
                let opened = await Task.detached(priority: .userInitiated) {
                    Self.open(backup: backup, password: secret)
                }.value
                if opened.keys.isEmpty, opened.watched.isEmpty, opened.failed > 0 {
                    notice = .error(opened.firstError ?? String(localized: "That password doesn't open this backup"))
                    return
                }
                try save(opened, fallbackLabel: "")
                if let short = JsonObjects.shortfall(input, imported: opened.keys.count + opened.watched.count + opened.failed) {
                    notice = Notice(text: [notice?.text, short].compactMap { $0 }.joined(separator: ". "), isError: true)
                }
            default:
                break
            }
        } catch {
            notice = .error(error)
        }
    }

    private struct Opened: Sendable {
        var keys: [(prikey: Data, label: String)] = []
        var watched: [(fid: String, label: String)] = []
        var failed = 0
        var firstError: String?
    }

    /// A single cipher: a private key, or a key JSON that holds one.
    private nonisolated static func open(cipher: String, password: Data) throws -> Opened {
        let plain = try KeyInput.openCipher(cipher, password: password)
        var out = Opened()
        if let prikey = KeyInput.prikey(fromPlaintext: plain) {
            out.keys.append((prikey, ""))
        } else if let text = String(data: plain, encoding: .utf8), let inner = KeyBackup.parse(text) {
            out = open(backup: inner, password: password)
        } else {
            throw KeyBackup.Failure.noPrikeyInside
        }
        return out
    }

    private nonisolated static func open(backup: KeyBackup, password: Data) -> Opened {
        var out = Opened()
        for entry in backup.entries {
            if entry.canSign {
                do {
                    let prikey = try backup.open(entry, password: password)
                    out.keys.append((prikey, entry.label ?? ""))
                } catch {
                    out.failed += 1
                    if out.firstError == nil { out.firstError = String(describing: error) }
                }
            } else if let fid = entry.fid {
                out.watched.append((fid, entry.label ?? ""))
            } else {
                out.failed += 1
            }
        }
        return out
    }

    private func save(_ opened: Opened, fallbackLabel: String) throws {
        for key in opened.keys {
            try session.addKey(prikey: key.prikey, label: key.label.isEmpty ? fallbackLabel : key.label)
        }
        for watched in opened.watched {
            try session.addWatchOnly(fid: watched.fid, pubkey: nil, label: watched.label)
        }
        finished(saved: opened.keys.count + opened.watched.count, failed: opened.failed)
    }

    private func finished(saved: Int, failed: Int) {
        text = ""
        password = ""
        label = ""
        notice = failed == 0
            ? .info(String(localized: "Saved \(String(saved)) keys"))
            : Notice(text: String(localized: "Saved \(String(saved)) keys; \(String(failed)) could not be opened"), isError: true)
    }
}

/// Random keys to pick from, or keys whose FID ends as asked — Android's
/// Random Keys and Find a Nice FID in one screen, as on the Mac.
struct NewKeysSheet: View {
    let session: SafeSession

    private struct Candidate: Identifiable {
        let id = UUID()
        let fid: String
        let prikey: Data
    }

    @State private var suffix = ""
    @State private var candidates: [Candidate] = []
    @State private var selection: Set<UUID> = []
    @State private var label = ""
    @State private var search: Task<Void, Never>?
    @State private var searching = false
    @State private var notice: Notice?

    private static let base58 = Set("123456789abcdefghjklmnpqrstuvwxyz")

    private var suffixProblem: String? {
        let bad = Set(suffix.lowercased()).subtracting(Self.base58)
        if !bad.isEmpty {
            return String(localized: "An FID never has \(bad.sorted().map { "\"\($0)\"" }.joined(separator: " ")) in it.")
        }
        return suffix.count > 8 ? String(localized: "Too long to find in a reasonable time.") : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Random keys").font(.title3.bold()).padding(.horizontal, 16).padding(.top, 16)
            VStack(alignment: .leading, spacing: 10) {
                PlainField(label: String(localized: "FID ends with (optional)"), text: $suffix)
                Text(suffixProblem ?? String(localized: "Upper and lower case count as the same. Each added character takes about 58 times longer."))
                    .font(.caption)
                    .foregroundStyle(suffixProblem == nil ? Color.secondary : Color.red)
                PlainField(label: String(localized: "Label (optional)"), text: $label)
                NoticeLine(notice: notice)
            }
            .padding(.horizontal, 16)
            List(candidates) { candidate in
                Button {
                    if selection.contains(candidate.id) { selection.remove(candidate.id) } else { selection.insert(candidate.id) }
                } label: {
                    HStack {
                        Image(systemName: selection.contains(candidate.id) ? "checkmark.square.fill" : "square")
                            .foregroundStyle(selection.contains(candidate.id) ? Color.accentColor : Color.secondary)
                            .imageScale(.large)
                        FidAvatarView(fid: candidate.fid, size: 36)
                        Text(candidate.fid)
                            .font(.system(.footnote, design: .monospaced))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .overlay {
                if searching { ProgressView("Searching…").padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10)) }
            }
        }
        .sheetFrame(width: 520, height: 640)
        .bottomBar {
            if searching {
                Button { stop() } label: { Label("Stop", systemImage: "stop.fill") }
            } else {
                Button { start() } label: { Label(candidates.isEmpty ? "Start" : "More", systemImage: "dice") }
                    .disabled(suffixProblem != nil)
                    .accessibilityIdentifier("newkeys.start")
            }
            Button { save() } label: { Label("Save", systemImage: "checkmark") }
                .disabled(selection.isEmpty)
                .accessibilityIdentifier("newkeys.save")
        }
        .onAppear { if candidates.isEmpty { start() } }
        .onDisappear { stop() }
    }

    private func start() {
        notice = nil
        let wanted = suffix.trimmingCharacters(in: .whitespaces).lowercased()
        if wanted.isEmpty {
            for _ in 0 ..< 5 { if let made = Self.random() { candidates.append(made) } }
            return
        }
        searching = true
        search = Task {
            let found = await Self.find(suffix: wanted)
            searching = false
            if let found { candidates.insert(found, at: 0) }
        }
    }

    private func stop() {
        search?.cancel()
        search = nil
        searching = false
    }

    private func save() {
        do {
            var saved = 0
            for candidate in candidates where selection.contains(candidate.id) {
                try session.addKey(prikey: candidate.prikey, label: label.trimmingCharacters(in: .whitespaces))
                saved += 1
            }
            candidates.removeAll { selection.contains($0.id) }
            selection = []
            notice = .info(String(localized: "Saved \(String(saved)) keys"))
        } catch {
            notice = .error(error)
        }
    }

    private nonisolated static func random() -> Candidate? {
        let prikey = randomBytes(32)
        guard let pubkey = try? Secp256k1.publicKey(fromPrivateKey: prikey),
              let fid = try? FchAddress(publicKey: pubkey).fid else { return nil }
        return Candidate(fid: fid, prikey: prikey)
    }

    /// One worker per core, each making keys until one of them matches or
    /// the search is cancelled.
    private nonisolated static func find(suffix: String) async -> Candidate? {
        let workers = max(1, ProcessInfo.processInfo.activeProcessorCount - 1)
        return await withTaskGroup(of: Candidate?.self) { group in
            for _ in 0 ..< workers {
                group.addTask(priority: .utility) {
                    while !Task.isCancelled {
                        for _ in 0 ..< 200 {
                            if let made = random(), made.fid.lowercased().hasSuffix(suffix) { return made }
                        }
                    }
                    return nil
                }
            }
            var found: Candidate?
            for await result in group {
                if let result {
                    found = result
                    break
                }
            }
            group.cancelAll()
            return found
        }
    }
}

/// A key made from a phrase: the same phrase always makes the same key.
struct PhraseKeySheet: View {
    let session: SafeSession

    @State private var phrase = ""
    @State private var label = ""
    @State private var scheme: PhraseKey.Scheme = .argon2id
    @State private var working = false
    @State private var notice: Notice?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Input phrase").font(.title3.bold())
            InputBox(label: String(localized: "Phrase"),
                     prompt: String(localized: "The same phrase always makes the same key"),
                     text: $phrase, maxLines: 5, monospaced: false)
            PlainField(label: String(localized: "Label (optional)"), text: $label)
            ChoiceChips("Key derivation", selection: $scheme, options: [
                (.argon2id, String(localized: "Argon2id (recommended)")),
                (.legacySha256, "SHA256"),
            ])
            Text(scheme == .argon2id
                 ? "Argon2id is slow and memory-hard, making it much harder to brute-force the phrase."
                 : "Plain SHA256 gives no protection against brute-force or dictionary attacks: a low-entropy phrase can be recovered easily. Use it only to recreate a key that was made with SHA256.")
                .font(.caption)
                .foregroundStyle(scheme == .argon2id ? Color.secondary : Color.orange)
            NoticeLine(notice: notice)
            if working { ProgressView() }
        }
        .padding(16)
        .sheetFrame(width: 520)
        .bottomBar {
            Button {
                Task { await save() }
            } label: {
                Label("Save", systemImage: "checkmark")
            }
            .disabled(working || phrase.isEmpty)
            .accessibilityIdentifier("phrase.save")
        }
    }

    private func save() async {
        working = true
        defer { working = false }
        let text = phrase
        let chosen = scheme
        do {
            let prikey = try await Task.detached(priority: .userInitiated) {
                try PhraseKey.privateKey(fromPhrase: text, scheme: chosen)
            }.value
            let key = try session.addKey(prikey: prikey, label: label.trimmingCharacters(in: .whitespaces))
            phrase = ""
            notice = .info(String(localized: "Saved \(key.fid)"))
        } catch {
            notice = .error(error)
        }
    }
}

/// Ports keys from another wallet's BIP39 mnemonic: tick addresses, save
/// their keys. The phrase itself is never saved.
struct MnemonicKeySheet: View {
    let session: SafeSession

    @State private var model = MnemonicImport()
    @State private var label = ""
    @State private var working = false
    @State private var notice: Notice?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Import mnemonic").font(.title3.bold())
                MnemonicImportSection(model: model, disabled: working)
                PlainField(label: String(localized: "Label (optional)"), text: $label)
                NoticeLine(notice: notice)
                if working { ProgressView() }
            }
            .padding(16)
        }
        .sheetFrame(width: 560)
        .bottomBar {
            Button {
                Task { await save() }
            } label: {
                Label("Save", systemImage: "checkmark")
            }
            .disabled(working || !model.canImport)
            .accessibilityIdentifier("mnemonic.save")
        }
    }

    private func save() async {
        working = true
        defer { working = false }
        notice = nil
        do {
            let keys = try await model.deriveTicked()
            // A key already here keeps its own label.
            let fresh = keys.filter { session.key(fid: $0.fid)?.hasPrivkey != true }
            for key in fresh {
                try session.addKey(prikey: key.prikey,
                                   label: MnemonicImport.label(base: label, path: key.path, count: fresh.count))
            }
            let skipped = keys.count - fresh.count
            model.clear()
            notice = .info(skipped == 0
                ? String(localized: "Saved \(fresh.count) keys")
                : String(localized: "Saved \(fresh.count) keys; \(skipped) already here"))
        } catch {
            notice = .error(error)
        }
    }
}

/// Export or back up keys, sealed one of Android's three ways.
struct ExportKeysSheet: View {
    let session: SafeSession
    let keys: [KeyInfo]

    @State private var mode: ExportMode = .randomPassword
    @State private var gate = false
    @State private var working = false
    @State private var result: ExportResult?
    @State private var notice: Notice?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Export keys").font(.title3.bold())
                Text("\(String(keys.count)) keys that can sign will be exported. Watch-only keys have nothing secret to back up.")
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
                    ExportResultView(result: result, fileName: "safe-keys-\(BackupTime.stamp()).json",
                                     qrTitle: String(localized: "Exported keys"), qrFileBase: "keys")
                }
            }
            .padding(16)
        }
        .sheetFrame(width: 520, height: 640)
        .bottomBar {
            Button { gate = true } label: { Label("Export", systemImage: "square.and.arrow.up") }
                .disabled(working || keys.isEmpty)
                .accessibilityIdentifier("export.run")
        }
        .sheet(isPresented: $gate) {
            PasswordGateSheet(session: session, reason: "Enter your password to export private keys.") {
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
            let plain = try keys.map { key in
                Backup.PlainKey(fid: key.fid, label: key.label, savedAt: key.savedAt, prikey: try session.prikey(of: key))
            }
            let chosen = mode
            let appPassword = session.passwordCopy
            result = try await Task.detached(priority: .userInitiated) {
                try Backup.exportKeys(plain, mode: chosen, appPassword: appPassword)
            }.value
        } catch {
            notice = .error(error)
        }
    }
}

/// The three ways to seal an export, and what each means.
struct ExportModeChooser: View {
    @Binding var mode: ExportMode

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ChoiceChips("Encryption", selection: $mode, options: ExportMode.allCases.map { ($0, $0.title) })
            Text(detail)
                .font(.caption)
                .foregroundStyle(mode == .none ? Color.orange : Color.secondary)
        }
    }

    private var detail: LocalizedStringKey {
        switch mode {
        case .appPassword:
            return "Sealed with this vault's password. Whoever restores it needs that password."
        case .randomPassword:
            return "Sealed with a new random password, shown once. Keep it apart from the backup: together they are the keys."
        case .none:
            return "Not encrypted. Anyone who sees this export has everything in it."
        }
    }
}

/// What an export made: the random password, if one was made, then the text.
struct ExportResultView: View {
    let result: ExportResult
    let fileName: String
    var qrTitle = String(localized: "QR code")
    var qrFileBase = "qr"

    @State private var showQr = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let password = result.randomPassword {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Write this password down now. It is shown only once and is not in the backup.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                    OutputBox(label: String(localized: "Random Password"), text: password)
                }
            }
            OutputBox(label: String(localized: "Backup (\(String(result.count)) items)"), text: result.text, fileName: fileName,
                      onQr: result.items.isEmpty ? nil : { showQr = true })
        }
        .sheet(isPresented: $showQr) {
            BackupQrSheet(title: qrTitle, items: result.items, unencrypted: result.unencrypted, fileBase: qrFileBase)
        }
    }
}
