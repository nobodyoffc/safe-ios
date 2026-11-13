import Foundation
import FCCore
import FCDomain

/// An entry of the FID list: someone else's FID, kept to pay or to build a
/// multisig with. Android's `FidListActivity`, the Mac's `DesktopFid`.
struct FidEntry: Codable, Equatable, Identifiable, Hashable {
    var fid: String
    var label: String
    /// 33-byte compressed public key, when the entry was added by one.
    /// A multisig needs its members' public keys, not just their FIDs.
    var pubkey: Data?
    var savedAt: Date

    var id: String { fid }
}

/// A secret as the vault keeps it. `content` is never stored in the clear:
/// `contentCipher` is a symkey bundle under the vault's data key.
struct SafeSecret: Codable, Equatable, Identifiable, Hashable {
    /// `sha256x2(title + content)` hex, as Android's `Secret.checkIdWithCreate`
    /// makes it, so the same secret imported twice lands on the same row.
    var id: String
    var title: String
    /// One of ``SecretKind``'s tags; kept a string so an unknown one from
    /// another app survives a round trip.
    var type: String
    var memo: String
    var contentCipher: String
    var savedAt: Date

    var isTotp: Bool { type.caseInsensitiveCompare(SecretKind.totp.rawValue) == .orderedSame }

    static func makeId(title: String, content: String) -> String {
        Hex.encode(Hash.doubleSha256(Data((title + content).utf8)))
    }
}

/// Android's `Secret.Type`. The raw values are what a backup carries.
enum SecretKind: String, CaseIterable, Identifiable {
    case password
    case text
    case prikey
    case symkey
    case totp = "TOTP"
    case secret

    var id: String { rawValue }

    var title: String {
        switch self {
        case .password: return String(localized: "Password")
        case .text: return String(localized: "Text")
        case .prikey: return String(localized: "Prikey")
        case .symkey: return String(localized: "Symkey")
        case .totp: return "TOTP"
        case .secret: return String(localized: "Secret")
        }
    }
}

/// A signed transaction kept until the user knows whether it reached the
/// chain. Safe never goes online, so only they can tell; **Apply** then
/// updates the cash list and **Discard** drops the record.
struct PendingTx: Codable, Equatable, Identifiable, Hashable {
    /// The txid.
    var id: String
    var createdAt: Date
    var multisig: Bool
    /// The unsigned document: it names the cashes spent.
    var rawJson: String
    var signedHex: String
    var sender: String
    var inputCount: Int
    var outputCount: Int
    var totalOut: Int64
}

extension KeyInfo: @retroactive Identifiable {
    public var id: String { fid }
}

extension KeyInfo {
    /// The label, or the FID's head when there is none.
    var displayName: String {
        label.isEmpty ? String(fid.prefix(8)) : label
    }
}

extension Multisig {
    var displayLabel: String {
        if let label, !label.isEmpty { return label }
        return String(localized: "(no label)")
    }
}

/// Coins as text: satoshis shown as FCH with no trailing zeros.
enum Fch {
    static func text(_ sats: Int64) -> String {
        let negative = sats < 0
        let magnitude = sats.magnitude
        let whole = magnitude / 100_000_000
        let fraction = magnitude % 100_000_000
        var out = String(whole)
        if fraction > 0 {
            var digits = String(format: "%08llu", fraction)
            while digits.hasSuffix("0") { digits.removeLast() }
            out += "." + digits
        }
        return (negative ? "-" : "") + out
    }

    /// Satoshis from typed coins, exact to the satoshi. Nil when the text
    /// is not a number, is negative, or has more than eight decimals.
    static func sats(from text: String) -> Int64? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, parts.allSatisfy({ $0.allSatisfy(\.isASCIIDigit) }) else { return nil }
        let wholeText = parts[0].isEmpty ? "0" : String(parts[0])
        var fractionText = parts.count == 2 ? String(parts[1]) : ""
        guard fractionText.count <= 8, parts.count == 1 || !(parts[0].isEmpty && parts[1].isEmpty) else { return nil }
        while fractionText.count < 8 { fractionText += "0" }
        guard let whole = Int64(wholeText), let fraction = Int64(fractionText) else { return nil }
        let (scaled, o1) = whole.multipliedReportingOverflow(by: 100_000_000)
        let (total, o2) = scaled.addingReportingOverflow(fraction)
        return o1 || o2 ? nil : total
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0" ... "9").contains(self) }
}

/// The time format Android writes into backups.
enum BackupTime {
    static func text(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    /// For a file name: no spaces, no colons.
    static func stamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}
