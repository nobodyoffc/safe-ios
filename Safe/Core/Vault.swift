import Foundation
import FCCore
import FCDomain
import FCStorage

/// One vault on this device, as the index file lists it.
///
/// The same model as Safe for Android 2.4 and Safe for Mac 1.1: a random id
/// and a random 32-byte data key, the key stored wrapped under
/// Argon2id(password). Nothing derived from the password is kept, so the
/// file gives no faster way to test a guess than Argon2id itself.
struct VaultEntry: Codable, Equatable {
    /// 12 hex characters, random.
    var id: String
    var createdAt: Date
    /// The data key as a Base64 password bundle (FTSP30, AES-256-GCM).
    var dekCipher: String
}

/// The vaults on this device: which exist, and how each is opened.
///
/// A password picks its vault: unlocking tries the password against each
/// entry's wrapped key, so two passwords are two separate vaults, as on
/// Android. Every call here that takes a password runs Argon2id at least
/// once; keep them off the main actor.
enum VaultStore {

    enum Failure: Error, CustomStringConvertible {
        case passwordInUse
        case wrongPassword
        case io(String)

        var description: String {
            switch self {
            case .passwordInUse:
                return String(localized: "This password already exists. Please choose a different password.")
            case .wrongPassword:
                return String(localized: "Incorrect password")
            case .io(let detail):
                return detail
            }
        }
    }

    static let minPasswordLength = 6

    /// `Application Support/Safe`, kept out of iCloud and device backups:
    /// the vault leaves this phone only as a backup the user exports.
    static var baseDirectory: URL {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Safe", isDirectory: true)
    }

    private static var indexUrl: URL { baseDirectory.appendingPathComponent("vaults.json") }

    static func directory(of id: String) -> URL {
        baseDirectory.appendingPathComponent("vaults", isDirectory: true)
            .appendingPathComponent(id, isDirectory: true)
    }

    static func databasePath(of id: String) -> String {
        directory(of: id).appendingPathComponent("store.sqlite").path
    }

    // MARK: - index

    static func list() -> [VaultEntry] {
        guard let data = try? Data(contentsOf: indexUrl) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return (try? decoder.decode([VaultEntry].self, from: data)) ?? []
    }

    /// Written whole and renamed into place: the wrapped keys live only
    /// here, so a torn file would be every vault lost.
    private static func save(_ entries: [VaultEntry]) throws {
        do {
            try prepareBaseDirectory()
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .millisecondsSince1970
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(entries).write(to: indexUrl, options: [.atomic, .completeFileProtection])
        } catch {
            throw Failure.io(String(describing: error))
        }
    }

    private static func prepareBaseDirectory() throws {
        var dir = baseDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
    }

    // MARK: - open, create, change, remove

    /// The vault `password` opens and its data key, or nil when it opens none.
    ///
    /// With no vault on the device it still runs the KDF once, so "wrong
    /// password" takes as long as it does where one exists.
    static func unlock(password: Data) -> (entry: VaultEntry, dek: Data)? {
        let entries = list()
        if entries.isEmpty {
            _ = try? Argon2.hashID(password: password, salt: randomBytes(12))
            return nil
        }
        for entry in entries {
            if let dek = unwrap(entry.dekCipher, password: password) {
                return (entry, dek)
            }
        }
        return nil
    }

    /// Makes a vault for `password`, unless the password already opens one.
    static func create(password: Data) throws -> (entry: VaultEntry, dek: Data) {
        if unlock(password: password) != nil { throw Failure.passwordInUse }
        let dek = randomBytes(32)
        let entry = VaultEntry(
            id: Hex.encode(randomBytes(6)),
            createdAt: Date(),
            dekCipher: try wrap(dek, password: password)
        )
        do {
            try FileManager.default.createDirectory(at: directory(of: entry.id), withIntermediateDirectories: true)
        } catch {
            throw Failure.io(String(describing: error))
        }
        try save(list() + [entry])
        return (entry, dek)
    }

    /// Wraps the vault's data key under `new`. No record is touched: the
    /// data key, and so every cipher in the vault, stays the same.
    static func changePassword(vaultId: String, old: Data, new: Data) throws {
        var entries = list()
        guard let index = entries.firstIndex(where: { $0.id == vaultId }),
              let dek = unwrap(entries[index].dekCipher, password: old) else {
            throw Failure.wrongPassword
        }
        if unlock(password: new) != nil { throw Failure.passwordInUse }
        entries[index].dekCipher = try wrap(dek, password: new)
        try save(entries)
    }

    /// Deletes one vault: its entry and its files.
    static func remove(vaultId: String) throws {
        try save(list().filter { $0.id != vaultId })
        try? FileManager.default.removeItem(at: directory(of: vaultId))
    }

    // MARK: - the wrapped key

    private static func wrap(_ dek: Data, password: Data) throws -> String {
        try CryptoBundle.sealPassword(plaintext: dek, password: password).base64EncodedString()
    }

    private static func unwrap(_ cipher: String, password: Data) -> Data? {
        guard let bundle = Data(base64Encoded: cipher),
              let dek = try? CryptoBundle.open(bundle: bundle, password: password),
              dek.count == 32 else { return nil }
        return dek
    }
}

/// `count` bytes from the system's generator.
func randomBytes(_ count: Int) -> Data {
    var bytes = [UInt8](repeating: 0, count: count)
    let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
    precondition(status == errSecSuccess, "the system random generator failed")
    return Data(bytes)
}
