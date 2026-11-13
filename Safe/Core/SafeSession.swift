import Foundation
import Observation
import FCCore
import FCDomain
import FCStorage

/// The open vault: its records, and the data key that reads them.
///
/// Lives from unlock to lock. Every record is a row of one encrypted
/// store keyed by the vault's data key; private keys and secret contents
/// are sealed a second time inside their rows, so a record read into
/// memory for a list still shows nothing secret until it is asked for.
///
/// Nothing here runs a KDF — the data key is in hand — so the calls are
/// quick enough for the main actor.
@MainActor
@Observable
final class SafeSession {

    enum Failure: Error, CustomStringConvertible {
        case noPrikey(String)
        case badCipher
        case notAKey

        var description: String {
            switch self {
            case .noPrikey(let fid):
                return String(localized: "\(fid) is watch-only: it has no private key here")
            case .badCipher:
                return String(localized: "This record cannot be decrypted")
            case .notAKey:
                return String(localized: "Not a valid 32-byte private key")
            }
        }
    }

    let vaultId: String

    @ObservationIgnored private let kv: EncryptedKVStore
    @ObservationIgnored private let dek: Data
    @ObservationIgnored private var password: Data

    @ObservationIgnored private let keyStore: TypedStore<KeyInfo>
    @ObservationIgnored private let fidStore: TypedStore<FidEntry>
    @ObservationIgnored private let secretStore: TypedStore<SafeSecret>
    @ObservationIgnored private let multisigStore: TypedStore<Multisig>
    @ObservationIgnored private let cashStore: TypedStore<Cash>
    @ObservationIgnored private let pendingStore: TypedStore<PendingTx>

    private(set) var keys: [KeyInfo] = []
    private(set) var fids: [FidEntry] = []
    private(set) var secrets: [SafeSecret] = []
    private(set) var multisigs: [Multisig] = []
    private(set) var cashes: [Cash] = []
    private(set) var pendingTxs: [PendingTx] = []

    init(entry: VaultEntry, dek: Data, password: Data) throws {
        self.vaultId = entry.id
        self.dek = dek
        self.password = password
        let kv = try EncryptedKVStore(databasePath: VaultStore.databasePath(of: entry.id), vaultKey: dek)
        self.kv = kv
        keyStore = TypedStore(kv: kv, namespace: "keys")
        fidStore = TypedStore(kv: kv, namespace: "fids")
        secretStore = TypedStore(kv: kv, namespace: "secrets")
        multisigStore = TypedStore(kv: kv, namespace: "multisigs")
        cashStore = TypedStore(kv: kv, namespace: "cashes")
        pendingStore = TypedStore(kv: kv, namespace: "pendingTxs")
        reloadAll()
    }

    func reloadAll() {
        keys = ((try? keyStore.all()) ?? []).map(\.value).sorted { $0.savedAt > $1.savedAt }
        fids = ((try? fidStore.all()) ?? []).map(\.value).sorted { $0.savedAt > $1.savedAt }
        secrets = ((try? secretStore.all()) ?? []).map(\.value).sorted { $0.savedAt > $1.savedAt }
        multisigs = ((try? multisigStore.all()) ?? []).map(\.value)
            .sorted { ($0.saveTime ?? "") > ($1.saveTime ?? "") }
        cashes = ((try? cashStore.all()) ?? []).map(\.value)
            .sorted { ($0.birthTime ?? 0, $0.birthTxId, $0.birthIndex) > ($1.birthTime ?? 0, $1.birthTxId, $1.birthIndex) }
        pendingTxs = ((try? pendingStore.all()) ?? []).map(\.value).sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: - the password

    /// Whether `candidate` is the password this vault was opened with —
    /// the gate in front of showing or exporting a private key.
    func passwordMatches(_ candidate: Data) -> Bool {
        guard candidate.count == password.count else { return false }
        return zip(candidate, password).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    /// A copy of the password, for an export sealed with it.
    var passwordCopy: Data { Data(password) }

    func passwordChanged(to new: Data) {
        password = new
    }

    // MARK: - keys

    var signingKeys: [KeyInfo] { keys.filter(\.hasPrivkey) }

    func key(fid: String) -> KeyInfo? { keys.first { $0.fid == fid } }

    /// Saves a private key. A key already here keeps its label unless a
    /// new one is given, and a watch-only entry of the same FID becomes
    /// a signing one.
    @discardableResult
    func addKey(prikey: Data, label: String = "") throws -> KeyInfo {
        guard prikey.count == 32 else { throw Failure.notAKey }
        var info = try KeyInfo.make(fromPrivkey: prikey, symkey: dek, label: label, kind: .main)
        if let old = key(fid: info.fid) {
            if label.isEmpty { info.label = old.label }
            if old.hasPrivkey { info.savedAt = old.savedAt }
        }
        try keyStore.put(info, key: info.fid)
        reloadKeys()
        return info
    }

    /// Saves a FID to watch, with its public key when that is known.
    /// Never replaces a key that can sign.
    @discardableResult
    func addWatchOnly(fid: String, pubkey: Data?, label: String = "") throws -> KeyInfo {
        _ = try FchAddress(fid: fid, expectedVersionByte: nil)
        if let old = key(fid: fid), old.hasPrivkey { return old }
        let old = key(fid: fid)
        let info = KeyInfo(
            fid: fid, pubkey: pubkey ?? old?.pubkey,
            label: label.isEmpty ? (old?.label ?? "") : label, kind: .watched
        )
        try keyStore.put(info, key: fid)
        reloadKeys()
        return info
    }

    /// The key's 32 private bytes. The caller wipes them when done.
    func prikey(of key: KeyInfo) throws -> Data {
        guard key.hasPrivkey else { throw Failure.noPrikey(key.fid) }
        return try key.decryptPrikey(symkey: dek)
    }

    func setKeyLabel(fid: String, label: String) throws {
        guard var info = key(fid: fid) else { return }
        info.label = label
        try keyStore.put(info, key: fid)
        reloadKeys()
    }

    func removeKeys(_ fidsToRemove: [String]) throws {
        try kv.write(fidsToRemove.map { keyStore.change(deleting: $0) })
        reloadKeys()
    }

    private func reloadKeys() {
        keys = ((try? keyStore.all()) ?? []).map(\.value).sorted { $0.savedAt > $1.savedAt }
    }

    // MARK: - the FID list

    func saveFid(_ entry: FidEntry) throws {
        var entry = entry
        if let old = fids.first(where: { $0.fid == entry.fid }) {
            entry.savedAt = old.savedAt
            if entry.pubkey == nil { entry.pubkey = old.pubkey }
        }
        try fidStore.put(entry, key: entry.fid)
        fids = ((try? fidStore.all()) ?? []).map(\.value).sorted { $0.savedAt > $1.savedAt }
    }

    func removeFids(_ list: [String]) throws {
        try kv.write(list.map { fidStore.change(deleting: $0) })
        fids.removeAll { list.contains($0.fid) }
    }

    // MARK: - secrets

    /// Saves a secret. `replacing` is the row an edit started from: its
    /// id changes with its title or content, so the old row goes.
    @discardableResult
    func saveSecret(
        title: String, type: String, memo: String, content: String,
        id: String? = nil, replacing old: String? = nil
    ) throws -> SafeSecret {
        let secret = SafeSecret(
            id: id ?? SafeSecret.makeId(title: title, content: content),
            title: title, type: type, memo: memo,
            contentCipher: try seal(Data(content.utf8)),
            savedAt: Date()
        )
        var changes = [secretStore.change(putting: secret, key: secret.id)]
        if let old, old != secret.id { changes.append(secretStore.change(deleting: old)) }
        try kv.write(changes)
        reloadSecrets()
        return secret
    }

    func content(of secret: SafeSecret) throws -> String {
        let plain = try open(secret.contentCipher)
        guard let text = String(data: plain, encoding: .utf8) else { throw Failure.badCipher }
        return text
    }

    func removeSecrets(_ ids: [String]) throws {
        try kv.write(ids.map { secretStore.change(deleting: $0) })
        reloadSecrets()
    }

    private func reloadSecrets() {
        secrets = ((try? secretStore.all()) ?? []).map(\.value).sorted { $0.savedAt > $1.savedAt }
    }

    // MARK: - multisigs

    func multisig(fid: String) -> Multisig? { multisigs.first { $0.id == fid } }

    func saveMultisig(_ multisig: Multisig) throws {
        guard let id = multisig.id else { return }
        var multisig = multisig
        if let old = self.multisig(fid: id) {
            if (multisig.label ?? "").isEmpty { multisig.label = old.label }
            multisig.saveTime = old.saveTime
        }
        if multisig.saveTime == nil { multisig.saveTime = BackupTime.text() }
        try multisigStore.put(multisig, key: id)
        reloadMultisigs()
    }

    func removeMultisigs(_ ids: [String]) throws {
        try kv.write(ids.map { multisigStore.change(deleting: $0) })
        reloadMultisigs()
    }

    private func reloadMultisigs() {
        multisigs = ((try? multisigStore.all()) ?? []).map(\.value)
            .sorted { ($0.saveTime ?? "") > ($1.saveTime ?? "") }
    }

    // MARK: - cashes

    /// Adds cashes, replacing rows with the same id. Returns how many
    /// were saved; a cash without a valid txid is skipped.
    @discardableResult
    func saveCashes(_ list: [Cash]) throws -> Int {
        var changes: [EncryptedKVStore.Change] = []
        for var cash in list {
            guard let id = cash.cashId else { continue }
            cash.id = id
            changes.append(cashStore.change(putting: cash, key: id))
        }
        try kv.write(changes)
        reloadCashes()
        return changes.count
    }

    func removeCashes(_ ids: [String]) throws {
        try kv.write(ids.map { cashStore.change(deleting: $0) })
        reloadCashes()
    }

    private func reloadCashes() {
        cashes = ((try? cashStore.all()) ?? []).map(\.value)
            .sorted { ($0.birthTime ?? 0, $0.birthTxId, $0.birthIndex) > ($1.birthTime ?? 0, $1.birthTxId, $1.birthIndex) }
    }

    // MARK: - pending transactions

    func savePending(_ tx: PendingTx) throws {
        try pendingStore.put(tx, key: tx.id)
        pendingTxs = ((try? pendingStore.all()) ?? []).map(\.value).sorted { $0.createdAt > $1.createdAt }
    }

    func removePending(_ id: String) throws {
        try pendingStore.delete(id)
        pendingTxs.removeAll { $0.id == id }
    }

    /// One transaction for "the chain took it": the spent cashes go, the
    /// new ones arrive and the pending record is dropped, or none of it.
    func applyPending(_ id: String, removing spent: [String], adding born: [Cash]) throws {
        var changes = spent.map { cashStore.change(deleting: $0) }
        for var cash in born {
            guard let cashId = cash.cashId else { continue }
            cash.id = cashId
            changes.append(cashStore.change(putting: cash, key: cashId))
        }
        changes.append(pendingStore.change(deleting: id))
        try kv.write(changes)
        reloadCashes()
        pendingTxs.removeAll { $0.id == id }
    }

    // MARK: - everything

    /// Every FID this vault answers for: its keys, watched or not, and
    /// its multisig groups.
    var ownedFids: Set<String> {
        Set(keys.map(\.fid)).union(multisigs.compactMap(\.id))
    }

    /// The name this vault knows a FID by, if any.
    func label(for fid: String) -> String? {
        if let key = key(fid: fid), !key.label.isEmpty { return key.label }
        if let entry = fids.first(where: { $0.fid == fid }), !entry.label.isEmpty { return entry.label }
        if let group = multisig(fid: fid), let label = group.label, !label.isEmpty { return label }
        return nil
    }

    /// The public key this vault knows for a FID, as hex.
    func pubkeyHex(for fid: String) -> String? {
        if let pubkey = key(fid: fid)?.pubkey { return Hex.encode(pubkey) }
        if let pubkey = fids.first(where: { $0.fid == fid })?.pubkey { return Hex.encode(pubkey) }
        return nil
    }

    /// Empties the vault. The vault itself, and its password, remain.
    func clearAll() throws {
        var changes: [EncryptedKVStore.Change] = []
        changes += try keyStore.keys().map { keyStore.change(deleting: $0) }
        changes += try fidStore.keys().map { fidStore.change(deleting: $0) }
        changes += try secretStore.keys().map { secretStore.change(deleting: $0) }
        changes += try multisigStore.keys().map { multisigStore.change(deleting: $0) }
        changes += try cashStore.keys().map { cashStore.change(deleting: $0) }
        changes += try pendingStore.keys().map { pendingStore.change(deleting: $0) }
        try kv.write(changes)
        reloadAll()
    }

    // MARK: - sealing inside a row

    private func seal(_ plaintext: Data) throws -> String {
        try CryptoBundle.sealSymkey(plaintext: plaintext, symkey: dek).base64EncodedString()
    }

    private func open(_ cipher: String) throws -> Data {
        guard let bundle = Data(base64Encoded: cipher) else { throw Failure.badCipher }
        do {
            return try CryptoBundle.open(bundle: bundle, symkey: dek)
        } catch {
            throw Failure.badCipher
        }
    }
}
