import Foundation
import FCCore
import FCDomain

// Backups, in the format Safe for Android and Safe for Mac read and write
// (FTSP31): JSON objects one after another, a blank line between them —
// a `BackupKey` line, a `BackupHeader` line, then one object per item.
//
// Reading keys is FCDomain's `KeyBackup`; this file writes key and secret
// backups, reads secret backups, and carries multisig groups and TOTP
// seeds, which travel in the clear because nothing in them is secret from
// whoever they are handed to.

/// How an export is sealed — Android's three radio buttons.
enum ExportMode: String, CaseIterable, Identifiable {
    /// Under the vault's own password. Nothing new to write down.
    case appPassword
    /// Under a fresh 128-bit password, shown once and kept apart from the data.
    case randomPassword
    /// Not at all.
    case none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appPassword: return String(localized: "Current Password")
        case .randomPassword: return String(localized: "Random Password")
        case .none: return String(localized: "Don't encrypt")
        }
    }
}

struct ExportResult: Sendable {
    var text: String
    /// Set for ``ExportMode/randomPassword``: the only place it exists.
    var randomPassword: String?
    var count: Int
    /// `text`'s objects, one by one, for QR codes that start each item on
    /// a code of its own.
    var items: [ExportItem] = []
    /// ``ExportMode/none``: a lost middle code goes unnoticed, so the QR
    /// sheet says so.
    var unencrypted = false
}

/// One object of an export, as it goes on its own QR code(s). `label` and
/// `fileTag` are only shown and put in saved file names, never in a code:
/// the codes carry exactly what Android and Mac read.
struct ExportItem: Sendable {
    var json: String
    var label: String
    /// An FID, for saved PNG names. Never a secret's title.
    var fileTag: String?
    /// Set on the header, which is rewritten with `qrCodes` filled in once
    /// the codes are counted, as Android and Mac do.
    var header: BackupHeader?

    static func header(_ header: BackupHeader) -> ExportItem {
        ExportItem(json: header.json(), label: String(localized: "Backup header"), header: header)
    }

    static func hint(_ json: String) -> ExportItem {
        ExportItem(json: json, label: String(localized: "Password hint"))
    }

    /// "label · FID", or just the FID.
    static func fidLabel(_ label: String?, _ fid: String) -> String {
        [label, fid].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }
}

/// Android's `BackupHeader`, its fields in Gson's order.
struct BackupHeader: Sendable {
    var time: String
    var items: Int
    var alg: String?
    var tClass: String

    func json(qrCodes: Int? = nil) -> String {
        var fields: [(String, Any)] = [("time", time), ("items", items)]
        if let qrCodes { fields.append(("qrCodes", qrCodes)) }
        if let alg { fields.append(("alg", alg)) }
        fields.append(("tClass", tClass))
        return Backup.json(ordered: fields)
    }
}

enum Backup {

    static let randomPasswordHint = "The password was shown once at export and is kept apart from this data."
    static let appPasswordHint = "App password cannot be shown — keep it carefully."
    static let algorithm = "AesGcm256@No1_NrC7"

    enum Failure: Error, CustomStringConvertible {
        case nothingToExport
        case passwordRequired
        case wrongPassword
        case nothingFound

        var description: String {
            switch self {
            case .nothingToExport: return String(localized: "Nothing to export")
            case .passwordRequired: return String(localized: "This backup is encrypted. Enter its password.")
            case .wrongPassword: return String(localized: "That password doesn't open this backup")
            case .nothingFound: return String(localized: "Nothing to import was found in that text")
            }
        }
    }

    /// A 128-bit random password, 26 Base32 characters.
    static func makeRandomPassword() -> String {
        Base32.encode(randomBytes(16)).replacingOccurrences(of: "=", with: "")
    }

    // MARK: - keys

    /// One key as it leaves the vault: decrypted on the main actor, sealed
    /// off it.
    struct PlainKey: Sendable {
        var fid: String
        var label: String
        var savedAt: Date
        var prikey: Data
    }

    /// Runs one Argon2id per key when encrypting; call off the main actor.
    static func exportKeys(_ keys: [PlainKey], mode: ExportMode, appPassword: Data) throws -> ExportResult {
        guard !keys.isEmpty else { throw Failure.nothingToExport }
        let time = BackupTime.text()
        var items: [ExportItem] = []
        var randomPassword: String?
        let password: Data
        switch mode {
        case .appPassword:
            password = appPassword
        case .randomPassword:
            let made = makeRandomPassword()
            randomPassword = made
            password = Data(made.utf8)
        case .none:
            password = Data()
        }
        if mode != .none {
            items.append(.hint(json(ordered: [
                ("time", time),
                ("hint", mode == .randomPassword ? randomPasswordHint : appPasswordHint),
            ])))
            items.append(.header(BackupHeader(time: time, items: keys.count, alg: algorithm, tClass: "KeyInfo")))
        }
        for key in keys {
            var fields: [(String, Any)] = [("id", key.fid)]
            if mode == .none {
                fields.append(("prikey", Hex.encode(key.prikey)))
            } else {
                let bundle = try CryptoBundle.sealPassword(plaintext: key.prikey, password: password)
                fields.append(("prikeyCipher", bundle.base64EncodedString()))
            }
            if !key.label.isEmpty { fields.append(("label", key.label)) }
            fields.append(("saveTime", BackupTime.text(key.savedAt)))
            items.append(ExportItem(json: json(ordered: fields), label: ExportItem.fidLabel(key.label, key.fid), fileTag: key.fid))
        }
        return ExportResult(text: items.map(\.json).joined(separator: "\n\n"), randomPassword: randomPassword,
                            count: keys.count, items: items, unencrypted: mode == .none)
    }

    // MARK: - secrets

    struct PlainSecret: Sendable {
        var id: String?
        var title: String
        var type: String
        var memo: String
        var content: String
    }

    /// Each secret is a whole password envelope around its JSON — not, as
    /// with keys, a cipher field inside a plain object.
    static func exportSecrets(_ secrets: [PlainSecret], mode: ExportMode, appPassword: Data) throws -> ExportResult {
        guard !secrets.isEmpty else { throw Failure.nothingToExport }
        let time = BackupTime.text()
        var items: [ExportItem] = []
        var randomPassword: String?
        let password: Data
        switch mode {
        case .appPassword:
            password = appPassword
        case .randomPassword:
            let made = makeRandomPassword()
            randomPassword = made
            password = Data(made.utf8)
        case .none:
            password = Data()
        }
        if mode != .none {
            items.append(.hint(json(ordered: [
                ("time", time),
                ("hint", mode == .randomPassword ? randomPasswordHint : appPasswordHint),
            ])))
        }
        items.append(.header(BackupHeader(time: time, items: secrets.count, alg: algorithm, tClass: "Secret")))
        for secret in secrets {
            var fields: [(String, Any)] = []
            if let id = secret.id { fields.append(("id", id)) }
            fields.append(("title", secret.title))
            fields.append(("type", secret.type))
            if !secret.memo.isEmpty { fields.append(("memo", secret.memo)) }
            fields.append(("content", secret.content))
            let body = json(ordered: fields)
            let label = secret.title.isEmpty ? String(localized: "(no title)") : secret.title
            if mode == .none {
                items.append(ExportItem(json: body, label: label))
            } else {
                let envelope = try TextCipher.encryptWithPassword(Data(body.utf8), password: password)
                items.append(ExportItem(json: withoutKeyName(envelope), label: label))
            }
        }
        return ExportResult(text: items.map(\.json).joined(separator: "\n\n"), randomPassword: randomPassword,
                            count: secrets.count, items: items, unencrypted: mode == .none)
    }

    struct SecretScan {
        var plain: [PlainSecret] = []
        var sealed: [String] = []
        /// The password a version-1 backup carried inside itself.
        var carriedPassword: String?
        var hint: String?

        var needsPassword: Bool { !sealed.isEmpty && carriedPassword == nil }
        var isEmpty: Bool { plain.isEmpty && sealed.isEmpty }
    }

    /// Sorts a backup's objects without running a KDF.
    static func scanSecrets(_ text: String) -> SecretScan {
        var scan = SecretScan()
        for object in JsonObjects.split(text) {
            guard let fields = JsonObjects.fields(object) else { continue }
            if fields["cipher"] is String, fields["iv"] is String {
                scan.sealed.append(object)
                continue
            }
            if let secret = plainSecret(fields) {
                scan.plain.append(secret)
                continue
            }
            if let password = fields["password"] as? String, !password.isEmpty { scan.carriedPassword = password }
            if let hint = fields["hint"] as? String, !hint.isEmpty { scan.hint = hint }
        }
        return scan
    }

    /// Opens every sealed secret. One Argon2id each; call off the main actor.
    /// Throws ``Failure/wrongPassword`` only when none of them opened.
    static func openSecrets(_ scan: SecretScan, password: Data?) throws -> [PlainSecret] {
        var out = scan.plain
        if !scan.sealed.isEmpty {
            guard let key = scan.carriedPassword.map({ Data($0.utf8) }) ?? password, !key.isEmpty else {
                throw Failure.passwordRequired
            }
            var opened = 0
            for envelope in scan.sealed {
                guard let plain = try? KeyInput.openCipher(envelope, password: key),
                      let text = String(data: plain, encoding: .utf8) else { continue }
                opened += 1
                for object in JsonObjects.split(text) {
                    if let fields = JsonObjects.fields(object), let secret = plainSecret(fields) {
                        out.append(secret)
                    }
                }
            }
            if opened == 0 { throw Failure.wrongPassword }
        }
        guard !out.isEmpty else { throw Failure.nothingFound }
        return out
    }

    private static func plainSecret(_ fields: [String: Any]) -> PlainSecret? {
        guard let content = fields["content"] as? String, !content.isEmpty else { return nil }
        let title = (fields["title"] as? String) ?? ""
        return PlainSecret(
            id: fields["id"] as? String,
            title: title.isEmpty ? String(localized: "(no title)") : title,
            type: (fields["type"] as? String) ?? SecretKind.secret.rawValue,
            memo: (fields["memo"] as? String) ?? "",
            content: content
        )
    }

    // MARK: - multisig groups

    static func exportMultisigs(_ groups: [Multisig]) -> String {
        multisigItems(groups).map(\.json).joined(separator: "\n\n")
    }

    /// One item per group, for QR codes.
    static func multisigItems(_ groups: [Multisig]) -> [ExportItem] {
        groups.compactMap { group -> ExportItem? in
            guard let id = group.id, let script = group.redeemScript else { return nil }
            var fields: [(String, Any)] = [("id", id)]
            if let m = group.m { fields.append(("m", m)) }
            if let n = group.n { fields.append(("n", n)) }
            if let pubkeys = group.pubkeys { fields.append(("pubkeys", pubkeys)) }
            if let fids = group.fids { fields.append(("fids", fids)) }
            fields.append(("redeemScript", script))
            if let label = group.label, !label.isEmpty { fields.append(("label", label)) }
            if let saveTime = group.saveTime { fields.append(("saveTime", saveTime)) }
            return ExportItem(json: json(ordered: fields), label: ExportItem.fidLabel(group.label, id), fileTag: id)
        }
    }

    /// Groups from pasted text: exported objects, or a bare redeem script.
    /// A group is rebuilt from its script or its keys, never taken on its
    /// word: the FID is derived here.
    static func importMultisigs(_ text: String) throws -> [Multisig] {
        var out: [Multisig] = []
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.hasPrefix("{"), !trimmed.hasPrefix("["), let group = try? Multisig(redeemScriptHex: trimmed) {
            return [group]
        }
        for object in JsonObjects.split(text) {
            guard let fields = JsonObjects.fields(object) else { continue }
            var group: Multisig?
            if let script = fields["redeemScript"] as? String, !script.isEmpty {
                group = try? Multisig(redeemScriptHex: script)
            } else if let pubkeys = fields["pubkeys"] as? [String], let m = fields["m"] as? Int {
                group = try? Multisig(pubkeys: pubkeys, m: m)
            }
            guard var found = group else { continue }
            found.label = fields["label"] as? String
            out.append(found)
        }
        guard !out.isEmpty else { throw Failure.nothingFound }
        return out
    }

    // MARK: - JSON

    /// Pretty JSON with the fields in the order given — the order Gson
    /// writes them on Android, so two exports of one key compare by eye.
    static func json(ordered fields: [(String, Any)]) -> String {
        let lines = fields.map { name, value -> String in
            "  \(quoted(name)): \(literal(value))"
        }
        return "{\n" + lines.joined(separator: ",\n") + "\n}"
    }

    private static func literal(_ value: Any) -> String {
        switch value {
        case let text as String: return quoted(text)
        case let number as Int: return String(number)
        case let number as Int64: return String(number)
        case let flag as Bool: return flag ? "true" : "false"
        case let list as [String]: return "[" + list.map(quoted).joined(separator: ", ") + "]"
        default: return "null"
        }
    }

    private static func quoted(_ text: String) -> String {
        // JSONEncoder gets every escape right; `/` needs none.
        guard let data = try? JSONEncoder().encode(text), let out = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return out.replacingOccurrences(of: "\\/", with: "/")
    }

    /// A password cipher names no key (FVEP8): the key changes with every salt.
    private static func withoutKeyName(_ envelope: String) -> String {
        guard var fields = JsonObjects.fields(envelope) else { return envelope }
        fields.removeValue(forKey: "keyName")
        let order = ["type", "alg", "kdf", "cipher", "iv"]
        let known = order.compactMap { name in fields[name].map { (name, $0) } }
        let rest = fields.keys.filter { !order.contains($0) }.sorted().compactMap { name in fields[name].map { (name, $0) } }
        return json(ordered: known + rest)
    }
}

/// Concatenated JSON objects, the shape every backup has.
enum JsonObjects {

    /// Each well-formed `{…}` in `text`, in order. A damaged object — a
    /// lost QR code — is skipped instead of swallowing the ones after it;
    /// see `JsonObjectSplitter`. Objects inside a top-level array are found
    /// too.
    static func split(_ text: String) -> [String] {
        JsonObjectSplitter.split(text)
    }

    /// The `items` a backup's header declares, or nil when it has none.
    static func declaredItems(_ text: String) -> Int? {
        split(text).lazy.compactMap(headerItems).first
    }

    /// How far a backup being scanned code by code has got: whole entries
    /// (the header and the password hint don't count, as in the header's
    /// own `items`), what the header declares, and whether an item still
    /// waits for its next code.
    struct Progress: Equatable {
        var items: Int
        var declared: Int?
        var partial: Bool
    }

    static func progress(_ text: String) -> Progress {
        var out = Progress(items: 0, declared: nil, partial: JsonObjectSplitter.endsOpen(text))
        for object in split(text) {
            if let declared = headerItems(object) {
                if out.declared == nil { out.declared = declared }
            } else if !isBackupKey(object) {
                out.items += 1
            }
        }
        return out
    }

    private static func headerItems(_ object: String) -> Int? {
        guard let fields = fields(object), fields["tClass"] is String, fields["time"] is String else { return nil }
        return fields["items"] as? Int
    }

    /// Only `BackupKey`'s fields: `password`, `symkey`, `time`, `hint`.
    private static func isBackupKey(_ object: String) -> Bool {
        guard let keys = fields(object)?.keys, !keys.isEmpty else { return false }
        let allowed: Set<String> = ["password", "symkey", "time", "hint"]
        return keys.allSatisfy(allowed.contains) && Set(keys) != ["time"]
    }

    static func fields(_ object: String) -> [String: Any]? {
        guard let data = object.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

// MARK: - TOTP

/// One-time-password seeds, in the forms other authenticators speak.
enum TotpCodec {

    struct Entry: Equatable {
        var label: String
        /// Base32, upper case, no padding or spaces.
        var seed: String
    }

    enum Failure: Error, CustomStringConvertible {
        case missingSecret
        case badSeed
        case unrecognized

        var description: String {
            switch self {
            case .missingSecret: return String(localized: "The otpauth URI has no secret")
            case .badSeed: return String(localized: "Invalid Base32 seed")
            case .unrecognized: return String(localized: "Unrecognized format")
            }
        }
    }

    /// Reads `otpauth://` URIs (one per line), `{secret, label}` JSON —
    /// one object or several — or a bare Base32 seed.
    static func parse(_ text: String) throws -> [Entry] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Failure.unrecognized }
        if trimmed.lowercased().hasPrefix("otpauth://") {
            return try trimmed.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .map(parseUri)
        }
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            let entries = try JsonObjects.split(trimmed).compactMap { object -> Entry? in
                guard let fields = JsonObjects.fields(object) else { return nil }
                guard let secret = fields["secret"] as? String else { throw Failure.missingSecret }
                return Entry(label: (fields["label"] as? String) ?? "", seed: try normalized(secret))
            }
            guard !entries.isEmpty else { throw Failure.unrecognized }
            return entries
        }
        return [Entry(label: "", seed: try normalized(trimmed))]
    }

    private static func parseUri(_ line: String) throws -> Entry {
        guard let components = URLComponents(string: line) else { throw Failure.unrecognized }
        let items = components.queryItems ?? []
        guard let secret = items.first(where: { $0.name.lowercased() == "secret" })?.value else {
            throw Failure.missingSecret
        }
        let issuer = items.first { $0.name.lowercased() == "issuer" }?.value
        var account = components.path
        while account.hasPrefix("/") { account.removeFirst() }
        if let colon = account.firstIndex(of: ":") {
            let head = account[..<colon].trimmingCharacters(in: .whitespaces)
            let tail = account[account.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            account = (issuer ?? head).isEmpty ? tail : "\(issuer ?? head): \(tail)"
        } else if let issuer, !issuer.isEmpty {
            account = account.isEmpty ? issuer : "\(issuer): \(account)"
        }
        return Entry(label: account, seed: try normalized(secret))
    }

    /// Base32 as authenticators print it — spaced, lower case, padded —
    /// made canonical, and checked.
    static func normalized(_ seed: String) throws -> String {
        let cleaned = seed.uppercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "=" }
        guard !cleaned.isEmpty, (try? decode(cleaned)) != nil else { throw Failure.badSeed }
        return cleaned
    }

    static func decode(_ seed: String) throws -> Data {
        var padded = seed
        while padded.count % 8 != 0 { padded += "=" }
        if let data = try? Base32.decode(padded), !data.isEmpty { return data }
        if let data = try? Base32.decode(seed), !data.isEmpty { return data }
        throw Failure.badSeed
    }

    static func otpauth(_ entry: Entry) -> String {
        var issuer: String?
        var account = entry.label.isEmpty ? "TOTP" : entry.label
        if let colon = account.firstIndex(of: ":"), colon != account.startIndex {
            issuer = account[..<colon].trimmingCharacters(in: .whitespaces)
            account = account[account.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        func encoded(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text }
        var uri = "otpauth://totp/"
        if let issuer, !issuer.isEmpty { uri += encoded(issuer) + ":" }
        uri += encoded(account) + "?secret=" + entry.seed
        if let issuer, !issuer.isEmpty { uri += "&issuer=" + encoded(issuer) }
        return uri
    }

    static func json(_ entries: [Entry]) -> String {
        let objects = entries.map { entry in
            Backup.json(ordered: [("secret", entry.seed), ("label", entry.label)])
                .split(separator: "\n").map { "  " + $0 }.joined(separator: "\n")
        }
        return "[\n" + objects.joined(separator: ",\n") + "\n]"
    }
}
