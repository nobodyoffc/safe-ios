import SwiftUI
import UIKit
import FCCore
import FCDomain
import FCUI

/// Crypto tools pane — Android's `tools/` activities in one screen:
/// Encrypt, Decrypt, Sign, Verify, Hash, Random. Each tool is a small
/// form over the FCCore/FCDomain primitives; results are click-to-copy.
/// Taken from Freer for iOS; where Freer uses its live identity, Safe
/// asks which of the vault's keys to use.
struct ToolsView: View {
    let session: SafeSession

    private enum Tool: String, CaseIterable, Identifiable {
        case encrypt = "Encrypt"
        case decrypt = "Decrypt"
        case sign = "Sign"
        case verify = "Verify"
        case hash = "Hash"
        case random = "Random"
        var id: String { rawValue }
    }

    @State private var tool: Tool = .encrypt

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ChoiceChips("Tool", selection: $tool)

            ScrollView {
                Group {
                    switch tool {
                    case .encrypt: EncryptToolView(session: session)
                    case .decrypt: DecryptToolView(session: session)
                    case .sign:    SignToolView(session: session)
                    case .verify:  VerifyToolView(session: session)
                    case .hash:    HashToolView()
                    case .random:  RandomToolView()
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(NSColor.controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Spacer(minLength: 0)
        }
        .padding()
        .sheetFrame(minWidth: 480)
        .navigationTitle("Tools")
        .toolBottomBar()
    }
}

// MARK: - Shared bits
//
// `ToolTextEditor`, `ToolResultTable` and `errorText` live in
// ToolFormControls.swift, shared with ConvertView.

/// Result block: monospaced, hidden until non-empty. A tap on the text
/// copies it; the buttons beside the label say so, and add the QR code.
private struct ToolResult: View {
    let label: String
    let text: String

    var body: some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(label).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    ToolValueActions(label: label, value: text)
                }
                ScrollView(.horizontal) {
                    CopyableText(text, font: .system(.body, design: .monospaced))
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(NSColor.textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }
}

// MARK: - Encrypt

private struct EncryptToolView: View {
    let session: SafeSession

    private enum KeyMode: String, CaseIterable, Identifiable {
        case password = "Password"
        case symkey = "Symkey"
        case pubkey = "Pubkey"
        var id: String { rawValue }
    }

    @State private var text = ""
    @State private var key = ""
    @State private var mode: KeyMode = .password
    @State private var hexAsBytes = false
    @State private var result = ""
    @State private var error: String?
    @State private var picking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Encrypt text").font(.headline)

            ToolTextEditor(placeholder: String(localized: "Text to be encrypted"), text: $text)
            Toggle("Treat text as hex bytes", isOn: $hexAsBytes)

            ChoiceChips("Key type", selection: $mode)

            HStack {
                TextField(keyHint, text: $key)
                    .fieldInputStyle()
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if mode == .pubkey {
                    IconButton("person.crop.circle", "Choose a FID") { picking = true }
                }
            }

            if let error {
                CopyableText(error, font: .caption).foregroundStyle(.red)
            }
            ToolResult(label: String(localized: "Cipher (CryptoDataStr JSON)"), text: result)
        }
        // In the pane's bottom bar: Clear first, the operation under the thumb.
        .toolBarActions([
            ToolBarAction(String(localized: "Clear"), systemImage: "xmark") {
                text = ""; key = ""; result = ""; error = nil
                hexAsBytes = false; mode = .password
            },
            ToolBarAction(String(localized: "Encrypt"), systemImage: "play.fill", disabled: text.isEmpty || key.isEmpty, action: encrypt),
        ])
        .sheet(isPresented: $picking) {
            FidPickerSheet(session: session, includeMultisigs: false, needsPubkey: true) { fid in
                key = session.pubkeyHex(for: fid) ?? ""
            }
        }
    }

    private var keyHint: String {
        switch mode {
        case .password: return String(localized: "Password")
        case .symkey:   return String(localized: "Symkey — 32 bytes in hex")
        case .pubkey:   return String(localized: "Pubkey — 33 bytes in hex")
        }
    }

    private func encrypt() {
        result = ""; error = nil
        let plaintext: Data
        if hexAsBytes {
            guard let bytes = Data(fcHex: text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                error = String(localized: "Text is not valid hex"); return
            }
            plaintext = bytes
        } else {
            plaintext = Data(text.utf8)
        }
        do {
            switch mode {
            case .password:
                result = try TextCipher.encryptWithPassword(plaintext, password: Data(key.utf8))
            case .symkey:
                guard let symkey = Data(fcHex: key), symkey.count == 32 else {
                    error = String(localized: "The symkey should be 32 bytes in hex"); return
                }
                result = try TextCipher.encryptWithSymkey(plaintext, symkey: symkey)
            case .pubkey:
                guard let pubkey = Data(fcHex: key), pubkey.count == 33 else {
                    error = String(localized: "It is not a pubkey (33 bytes hex)"); return
                }
                result = try TextCipher.encryptWithPubkey(plaintext, pubkey: pubkey)
            }
        } catch {
            self.error = String(localized: "Encryption failed: \(errorText(error))")
        }
    }
}

// MARK: - Decrypt

private struct DecryptToolView: View {
    let session: SafeSession

    @State private var cipher = ""
    @State private var key = ""
    @State private var myKey: String?
    @State private var toHex = false
    @State private var result = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Decrypt a cipher").font(.headline)

            ToolTextEditor(placeholder: String(localized: "Cipher (CryptoDataStr JSON)"), text: $cipher)

            MyKeyChooser(session: session, fid: $myKey, title: "Use one of my keys (for pubkey-encrypted ciphers)")
            if myKey == nil {
                TextField("Password, symkey hex, or prikey hex — per the cipher's type", text: $key)
                    .fieldInputStyle()
                    .font(.system(.body, design: .monospaced))
            }
            Toggle("Show result as hex", isOn: $toHex)

            if let error {
                CopyableText(error, font: .caption).foregroundStyle(.red)
            }
            ToolResult(label: String(localized: "Plaintext"), text: result)
        }
        // In the pane's bottom bar: Clear first, the operation under the thumb.
        .toolBarActions([
            ToolBarAction(String(localized: "Clear"), systemImage: "xmark") {
                cipher = ""; key = ""; result = ""; error = nil; toHex = false; myKey = nil
            },
            ToolBarAction(String(localized: "Decrypt"), systemImage: "play.fill", disabled: cipher.isEmpty, action: decrypt),
        ])
    }

    private func decrypt() {
        result = ""; error = nil
        do {
            let envelope = try TextCipher.parse(cipher)
            let plaintext: Data
            switch envelope.type {
            case "Password":
                guard !key.isEmpty, myKey == nil else {
                    error = String(localized: "This cipher needs its password: clear the chosen key and type it")
                    return
                }
                plaintext = try TextCipher.decrypt(envelope: envelope, password: Data(key.utf8))
            case "Symkey":
                guard let symkey = Data(fcHex: key), symkey.count == 32 else {
                    error = String(localized: "This cipher needs its 32-byte symkey in hex")
                    return
                }
                plaintext = try TextCipher.decrypt(envelope: envelope, symkey: symkey)
            case "AsyOneWay", "AsyTwoWay", nil:
                let privkey: Data
                if let chosen = myKey.flatMap({ session.key(fid: $0) }) {
                    privkey = try session.prikey(of: chosen)
                } else if let parsed = Data(fcHex: key), parsed.count == 32 {
                    privkey = parsed
                } else {
                    error = String(localized: "This cipher needs a 32-byte prikey in hex")
                    return
                }
                plaintext = try AsyOneWayCipher.decrypt(cipherString: cipher, privkey: privkey)
            case .some(let other):
                error = String(localized: "Unsupported cipher type '\(other)'")
                return
            }
            result = toHex ? plaintext.fcToolsPaneHex : (String(data: plaintext, encoding: .utf8) ?? plaintext.fcToolsPaneHex)
        } catch {
            self.error = String(localized: "Failed to decrypt: \(errorText(error))")
        }
    }
}

// MARK: - Sign

private struct SignToolView: View {
    let session: SafeSession

    @State private var message = ""
    @State private var alg: MsgSignature.Alg = .ecdsa
    @State private var symkeyHex = ""
    @State private var result = ""
    @State private var error: String?
    /// A file being signed; the signature goes next to it.
    @State private var file: URL?
    @State private var fileIsText = true
    @State private var savedTo: URL?
    @State private var replacing: URL?
    @State private var dropping = false
    @State private var signer: String?

    /// A text file up to this size is signed as it is; a larger or binary
    /// file is signed as its DID. Signed messages carry a 2-byte length.
    private static let maxTextBytes = 60_000

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sign a message or a file").font(.headline)

            ToolTextEditor(placeholder: String(localized: "Text to be signed"), text: $message)
                .disabled(file != nil)

            // Its own target: the text view above takes a dropped file
            // itself, inserting its contents, and never passes the drop on.
            HStack(spacing: 12) {
                Button { pickFile() } label: {
                    Label(file?.lastPathComponent ?? String(localized: "Sign a File…"), systemImage: "doc")
                }
                if file != nil {
                    Button("Use text instead") { file = nil; message = ""; savedTo = nil }
                }
                Label(dropping ? "Release to sign this file" : "or drop a file here", systemImage: "arrow.down.doc")
                    .font(.callout)
                    .foregroundStyle(dropping ? Color.accentColor : .secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(dropping ? Color.accentColor : Color.secondary.opacity(0.5),
                                      style: StrokeStyle(lineWidth: dropping ? 2 : 1, dash: [5, 4])))
                    .contentShape(Rectangle())
                    .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
                        guard let provider = providers.first else { return false }
                        _ = provider.loadObject(ofClass: URL.self) { url, _ in
                            guard let url, url.isFileURL else { return }
                            Task { @MainActor in load(url) }
                        }
                        return true
                    }
            }
            if let file {
                Text(fileIsText
                     ? "The file's text is signed as it is. The signature is saved as \(Self.signatureURL(for: file).lastPathComponent) in the same folder."
                     : "Not a text file of up to 60 KB, so its DID (sha256x2) is signed. The signature is saved as \(Self.signatureURL(for: file).lastPathComponent) in the same folder.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            ChoiceChips("Algorithm", selection: $alg, options: [
                (MsgSignature.Alg.ecdsa, String(localized: "ECDSA")),
                (MsgSignature.Alg.schnorr, String(localized: "Schnorr")),
                (MsgSignature.Alg.symkey, String(localized: "Symkey")),
            ])

            if alg == .symkey {
                TextField("Symkey — 32 bytes in hex", text: $symkeyHex)
                    .fieldInputStyle()
                    .font(.system(.body, design: .monospaced))
            } else {
                MyKeyChooser(session: session, fid: $signer, title: "Signing key")
            }

            if let error {
                CopyableText(error, font: .caption).foregroundStyle(.red)
            }
            if let savedTo {
                HStack {
                    Label("Saved \(savedTo.lastPathComponent)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    // The signature was written beside a copy of the file inside the
                    // app; sharing it is how it leaves.
                    Button("Share…") { FilePanel.share([savedTo]) }
                }
                .font(.callout)
            }
            ToolResult(label: String(localized: "Signature JSON"), text: result)
        }
        // In the pane's bottom bar: Clear first, the operation under the thumb.
        .toolBarActions([
            ToolBarAction(String(localized: "Clear"), systemImage: "xmark") {
                message = ""; symkeyHex = ""; result = ""; error = nil; alg = .ecdsa
                file = nil; savedTo = nil
            },
            ToolBarAction(file == nil ? String(localized: "Sign") : String(localized: "Sign and Save"), systemImage: "play.fill", disabled: message.isEmpty || (alg != .symkey && signer == nil), action: sign),
        ])
        .alert("Replace \(replacing?.lastPathComponent ?? "")?", isPresented: Binding(
            get: { replacing != nil }, set: { if !$0 { replacing = nil } })) {
            Button("Replace", role: .destructive) {
                if let url = replacing { save(to: url) }
                replacing = nil
            }
            Button("Cancel", role: .cancel) { replacing = nil }
        } message: {
            Text("A signature file of that name is already in the folder.")
        }
    }

    /// `DIDS.txt` → `DIDS.sig.json`, beside it.
    static func signatureURL(for file: URL) -> URL {
        file.deletingPathExtension().appendingPathExtension("sig.json")
    }

    private func pickFile() {
        Task { @MainActor in
            guard let url = await FilePanel.open().first else { return }
            load(url)
        }
    }

    private func load(_ url: URL) {
        result = ""; error = nil; savedTo = nil
        do {
            let data = try Data(contentsOf: url)
            if data.count <= Self.maxTextBytes, let text = String(data: data, encoding: .utf8), !text.isEmpty {
                message = text
                fileIsText = true
            } else {
                // The same line a DIDS.txt has, so the same tools check it.
                let did = Hex.encode(Hash.doubleSha256(data)).lowercased()
                message = String(localized: "# DID = sha256x2 (FVEP11)\n\(did)  \(url.lastPathComponent)\n")
                fileIsText = false
            }
            file = url
        } catch {
            self.error = String(localized: "Failed to read the file: \(error.localizedDescription)")
        }
    }

    private func sign() {
        result = ""; error = nil; savedTo = nil
        do {
            let signature: MsgSignature
            if alg == .symkey {
                guard let symkey = Data(fcHex: symkeyHex), !symkey.isEmpty else {
                    error = String(localized: "The symkey should be hex"); return
                }
                signature = MsgSignature.sign(message: message, symkey: symkey)
            } else {
                guard let key = signer.flatMap({ session.key(fid: $0) }) else { return }
                signature = try MsgSignature.sign(
                    message: message, privkey: session.prikey(of: key), alg: alg
                )
            }
            result = signature.toJson()
        } catch {
            self.error = String(localized: "Failed to sign: \(errorText(error))")
            return
        }
        guard let file else { return }
        let target = Self.signatureURL(for: file)
        if FileManager.default.fileExists(atPath: target.path) {
            replacing = target
        } else {
            save(to: target)
        }
    }

    private func save(to url: URL) {
        do {
            try Data((result + "\n").utf8).write(to: url, options: .atomic)
            savedTo = url
        } catch {
            self.error = String(localized: "Signed, but could not save \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }
}

// MARK: - Verify

private struct VerifyToolView: View {
    let session: SafeSession

    @State private var signatureJson = ""
    /// Who a valid key signature came from.
    @State private var signer: String?
    @State private var key = ""
    @State private var verdict: Bool?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Verify a signature").font(.headline)

            ToolTextEditor(placeholder: String(localized: "Signature JSON"), text: $signatureJson)

            TextField("Symkey hex (symkey signatures) or FID (when the JSON lacks one)", text: $key)
                .fieldInputStyle()
                .font(.system(.body, design: .monospaced))

            if let verdict {
                Label(
                    verdict ? "Valid" : "Invalid",
                    systemImage: verdict ? "checkmark.seal.fill" : "xmark.seal.fill"
                )
                .foregroundStyle(verdict ? .green : .red)
            }

            if verdict == true, let signer {
                FidLine(fid: signer, label: session.label(for: signer))
            }

            if let error {
                CopyableText(error, font: .caption).foregroundStyle(.red)
            }
        }
        // In the pane's bottom bar: Clear first, the operation under the thumb.
        .toolBarActions([
            ToolBarAction(String(localized: "Clear"), systemImage: "xmark") {
                signatureJson = ""; key = ""; verdict = nil; error = nil
            },
            ToolBarAction(String(localized: "Verify"), systemImage: "play.fill", disabled: signatureJson.isEmpty, action: verify),
        ])
    }

    private func verify() {
        verdict = nil; error = nil; signer = nil
        do {
            var signature = try MsgSignature.fromJson(signatureJson)
            let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            if signature.alg == .symkey {
                guard let symkey = Data(fcHex: trimmedKey), !symkey.isEmpty else {
                    error = String(localized: "Symkey (hex) required for a symmetric signature")
                    return
                }
                verdict = signature.verify(symkey: symkey)
            } else {
                // Like Android: a FID typed into the key box fills a
                // missing fid field.
                if signature.fid == nil, !trimmedKey.isEmpty {
                    signature.fid = trimmedKey
                }
                verdict = signature.verify()
                if verdict == true, let fid = signature.fid {
                    signer = fid
                }
            }
        } catch {
            self.error = String(localized: "Not a valid signature: \(errorText(error))")
            verdict = false
        }
    }
}

// MARK: - Hash

private struct HashToolView: View {
    private enum Algorithm: String, CaseIterable, Identifiable {
        case sha256 = "SHA256"
        case sha256x2 = "SHA256x2"
        case argon2id = "Argon2id"
        case md5 = "MD5"
        case keccak256 = "Keccak256"
        case ripemd160 = "RIPEMD160"
        var id: String { rawValue }
    }

    @State private var text = ""
    @State private var algorithm: Algorithm = .sha256
    @State private var asHex = false
    @State private var fileName: String?
    @State private var fileData: Data?
    @State private var result = ""
    @State private var error: String?
    @State private var hashing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hash text or a file").font(.headline)

            ToolTextEditor(placeholder: String(localized: "Text to be hashed"), text: $text)
                .opacity(fileData == nil ? 1 : 0.5)
                .disabled(fileData != nil)
            Toggle("Treat text as hex bytes", isOn: $asHex)
                .disabled(fileData != nil)

            HStack {
                Button {
                    pickFile()
                } label: {
                    Label(fileName ?? String(localized: "Hash a file…"), systemImage: "doc")
                }
                if fileData != nil {
                    Button("Use text instead") { fileName = nil; fileData = nil }
                }
            }

            ChoiceChips("Algorithm", selection: $algorithm)

            if hashing { ProgressView().controlSize(.small) }

            if let error {
                CopyableText(error, font: .caption).foregroundStyle(.red)
            }
            ToolResult(label: String(localized: "Digest (hex)"), text: result)
        }
        // In the pane's bottom bar: Clear first, the operation under the thumb.
        .toolBarActions([
            ToolBarAction(String(localized: "Clear"), systemImage: "xmark") {
                text = ""; result = ""; error = nil
                asHex = false; fileName = nil; fileData = nil
            },
            ToolBarAction(String(localized: "Hash"), systemImage: "play.fill", disabled: (text.isEmpty && fileData == nil) || hashing, action: hash),
        ])
    }

    private func pickFile() {
        Task { @MainActor in
            guard let url = await FilePanel.open().first else { return }
            do {
                fileData = try Data(contentsOf: url)
                fileName = url.lastPathComponent
                error = nil
            } catch {
                self.error = String(localized: "Failed to read file: \(error.localizedDescription)")
            }
        }
    }

    private func hash() {
        result = ""; error = nil
        let input: Data
        if let fileData {
            input = fileData
        } else if asHex {
            guard let bytes = Data(fcHex: text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                error = String(localized: "Text is not valid hex"); return
            }
            input = bytes
        } else {
            input = Data(text.utf8)
        }
        let digest: Data
        switch algorithm {
        case .argon2id:
            // Freer parameters (t=3, m=64 MiB, p=1, 32 bytes) and the empty
            // FTSP28 salt, so a phrase hashed here equals its phrase key.
            // Slow by design: run it off the main thread.
            hashing = true
            Task {
                let outcome = await Task.detached(priority: .userInitiated) {
                    Result { try Argon2.hashID(password: input, salt: PhraseKey.argon2idSalt) }
                }.value
                hashing = false
                switch outcome {
                case .success(let d): result = d.fcToolsPaneHex
                case .failure(let e): error = "\(e)"
                }
            }
            return
        case .sha256:    digest = Hash.sha256(input)
        case .sha256x2:  digest = Hash.doubleSha256(input)
        case .md5:       digest = Hash.md5(input)
        case .keccak256: digest = Hash.keccak256(input)
        case .ripemd160: digest = Hash.ripemd160(input)
        }
        result = digest.fcToolsPaneHex
    }
}

// MARK: - Random

private struct RandomToolView: View {
    private enum Format: String, CaseIterable, Identifiable {
        case hex = "Hex"
        case base58 = "Base58"
        case base32 = "Base32"
        case integer = "Integer"
        var id: String { rawValue }
    }

    @State private var countText = "32"
    @State private var format: Format = .hex
    @State private var result = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Random bytes").font(.headline)

            HStack {
                TextField("Bytes", text: $countText)
                    .fieldInputStyle()
                    .frame(width: 80)
                ForEach([1, 4, 8, 16, 32], id: \.self) { n in
                    Button("\(n)") { countText = "\(n)" }
                        .buttonStyle(.bordered)
                }
            }

            ChoiceChips("Format", selection: $format)

            if let error {
                CopyableText(error, font: .caption).foregroundStyle(.red)
            }
            ToolResult(label: String(localized: "Random value"), text: result)
        }
        // In the pane's bottom bar: Clear first, the operation under the thumb.
        .toolBarActions([
            ToolBarAction(String(localized: "Clear"), systemImage: "xmark") {
                result = ""; error = nil; countText = "32"
            },
            ToolBarAction(String(localized: "New"), systemImage: "play.fill", action: generate),
        ])
    }

    private func generate() {
        result = ""; error = nil
        guard let count = Int(countText), count > 0, count <= 1024 else {
            error = String(localized: "Byte count must be between 1 and 1024")
            return
        }
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!)
        }
        guard status == errSecSuccess else {
            error = String(localized: "SecRandomCopyBytes failed (\(String(status)))")
            return
        }
        switch format {
        case .hex:
            result = bytes.fcToolsPaneHex
        case .base58:
            result = Base58.encode(bytes)
        case .base32:
            result = Base32.encode(bytes)
        case .integer:
            // Java: new BigInteger(1, bytes).toString() — unsigned
            // big-endian decimal.
            result = bytes.reduce(into: "0") { acc, byte in
                acc = decimalMultiplyAdd(acc, by: 256, plus: Int(byte))
            }
        }
    }

    /// Decimal-string arithmetic so a 1024-byte value needs no BigInt
    /// dependency: acc = acc * m + a.
    private func decimalMultiplyAdd(_ decimal: String, by m: Int, plus a: Int) -> String {
        var carry = a
        var digits = Array(decimal.utf8.reversed().map { Int($0 - 48) })
        for i in digits.indices {
            let v = digits[i] * m + carry
            digits[i] = v % 10
            carry = v / 10
        }
        while carry > 0 {
            digits.append(carry % 10)
            carry /= 10
        }
        while digits.count > 1 && digits.last == 0 { digits.removeLast() }
        return String(decoding: digits.reversed().map { UInt8($0 + 48) }, as: UTF8.self)
    }
}

// MARK: - hex helpers

private extension Data {
    var fcToolsPaneHex: String {
        map { String(format: "%02x", $0) }.joined()
    }

    /// Strict hex → bytes; nil on odd length or non-hex characters.
    init?(fcHex s: String) {
        guard s.count % 2 == 0 else { return nil }
        var data = Data(capacity: s.count / 2)
        var idx = s.startIndex
        while idx < s.endIndex {
            let next = s.index(idx, offsetBy: 2)
            guard let byte = UInt8(s[idx..<next], radix: 16) else { return nil }
            data.append(byte)
            idx = next
        }
        self = data
    }
}


/// Which of the vault's keys a tool should use: the chosen one, or a
/// button to choose. Where Freer has its live identity.
struct MyKeyChooser: View {
    let session: SafeSession
    @Binding var fid: String?
    let title: LocalizedStringKey

    @State private var picking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button { picking = true } label: {
                    HStack {
                        if let fid, let key = session.key(fid: fid) {
                            FidLine(fid: key.fid, label: key.label, avatar: 32)
                        } else {
                            Text("Choose a key").foregroundStyle(Color.accentColor)
                            Spacer()
                        }
                    }
                    .padding(8)
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tool.pickKey")
                if fid != nil {
                    IconButton("xmark.circle", "Clear") { fid = nil }
                }
            }
        }
        .sheet(isPresented: $picking) {
            KeyPickerSheet(session: session) { fid = $0.fid }
        }
    }
}
