import Foundation
import FCCore
import FCDomain

/// The chain a request spends on, from its `chain` field; a request
/// without one is FCH. FCH keeps its own path (`OfflineTx`); the others
/// are single-key spends whose addresses are read and shown in their own
/// format. Safe for Android's `TxChain`: the numbers here must stay the
/// same, or the TX Safe builds differs from the one MyCoins expects.
///
/// A key's own address on a chain (sender, inputs, change) is its "key
/// address": P2PKH on BCH and DOGE, native SegWit P2WPKH (bc1q…) on BTC.
enum TxChain: String, CaseIterable {
    case fch = "FCH"
    /// Signed like FCH: forkid digest and BCH Schnorr. CashAddr addresses.
    case bch = "BCH"
    /// bc1q… inputs signed with BIP143, classic 1… inputs with the legacy
    /// digest and their previous TXs. Pays 1…, 3… and bc1q…; never bc1p….
    case btc = "BTC"
    /// D… inputs signed with the legacy digest; every input comes with its previous TX.
    case doge = "DOGE"

    /// FCH when absent, nil when Safe does not sign for it.
    static func of(_ name: String?) -> TxChain? {
        guard let name = name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return .fch }
        return TxChain(rawValue: name.uppercased())
    }

    var unit: String { self == .fch ? "F" : rawValue }

    var displayName: String {
        switch self {
        case .fch: return "Freecash"
        case .bch: return "Bitcoin Cash"
        case .btc: return "Bitcoin"
        case .doge: return "Dogecoin"
        }
    }

    /// Smallest output Safe makes: a payment below it is refused, change
    /// below it goes to the fee. FCH, BCH and BTC nodes relay exactly 546.
    var minOutput: Int64 {
        switch self {
        case .doge: return 1_000_001 // over 0.01 DOGE, as on Android
        case .fch: return TxFee.dustSatoshi // 546 too
        default: return 546
        }
    }

    /// Lowest fee rate nodes relay, in coin per KB.
    var minFeeRate: Double { self == .doge ? 0.01 : 0.00001 }

    /// Highest fee rate Safe signs, in coin per KB (per 1000 vbytes on BTC).
    var maxFeeRate: Double {
        switch self {
        case .fch: return 0
        case .btc: return 0.002 // 200 sat/vB
        case .doge: return 0.1
        case .bch: return 0.0005 // 50 sat/byte
        }
    }

    /// Size of an input from `owner` for the fee.
    func inputSize(_ owner: String?) -> Int64 {
        switch self {
        case .doge: return 148
        case .btc: return BtcAddress.p2wpkhHash(owner) != nil ? 68 : 148
        default: return 141
        }
    }

    /// An input signed with the legacy digest, which does not commit to
    /// its value, so it needs its previous TX.
    func isLegacyInput(_ owner: String?) -> Bool {
        switch self {
        case .doge: return true
        case .btc: return BtcAddress.p2pkhHash(owner) != nil
        default: return false
        }
    }

    /// Version, counts and locktime; on BTC also the SegWit marker and flag.
    var baseSize: Int64 { self == .btc ? 11 : 10 }

    var feeRateUnit: String {
        switch self {
        case .doge: return "koinu/byte"
        case .btc: return "sat/vB"
        default: return "sat/byte"
        }
    }

    /// The output script paying `address`, or nil if it is not one of this chain's.
    func outputScript(_ address: String?) -> Data? {
        switch self {
        case .fch:
            guard let address, let a = try? FchAddress(fid: address, expectedVersionByte: nil) else { return nil }
            return FchAddress.isP2sh(fid: address) ? Scripts.p2sh(a.hash160) : Scripts.p2pkh(a.hash160)
        case .btc: return BtcAddress.outputScript(address)
        case .doge: return DogeAddress.outputScript(address)
        case .bch:
            guard let d = CashAddrReader.decode(address) else { return nil }
            return d.type == CashAddrReader.p2shType ? Scripts.p2sh(d.hash) : Scripts.p2pkh(d.hash)
        }
    }

    /// Serialized size of an output paying `address`.
    func outputSize(_ address: String?) -> Int64 {
        switch self {
        case .fch: return (address ?? "").hasPrefix("3") ? 32 : 34
        case .btc: return BtcAddress.outputSize(address)
        case .doge: return DogeAddress.outputScript(address).map { Int64(8 + 1 + $0.count) } ?? 34
        case .bch: return CashAddrReader.decode(address)?.type == CashAddrReader.p2shType ? 32 : 34
        }
    }

    /// True if `address` is a key address of this chain.
    func isKeyAddress(_ address: String?) -> Bool { keyHash160(address) != nil }

    /// The key address of a 20-byte public key hash (bc1q… on BTC).
    func address(hash160: Data) -> String {
        switch self {
        case .fch: return (try? FchAddress(hash160: hash160).fid) ?? ""
        case .btc: return BtcAddress.segwitV0(hash160)
        case .doge: return DogeAddress.p2pkhAddress(hash160)
        case .bch: return CashAddrReader.encode(type: CashAddrReader.p2pkhType, hash: hash160)
        }
    }

    /// The public key hash of a key address of this chain.
    func keyHash160(_ address: String?) -> Data? {
        switch self {
        case .fch:
            guard let address, address.hasPrefix("F"),
                  let a = try? FchAddress(fid: address) else { return nil }
            return a.hash160
        case .btc: return BtcAddress.p2wpkhHash(address)
        case .doge: return DogeAddress.p2pkhHash(address)
        case .bch:
            guard let d = CashAddrReader.decode(address), d.type == CashAddrReader.p2pkhType else { return nil }
            return d.hash
        }
    }

    /// The key hash of any single-key address: the key address, and on
    /// BTC also a classic 1… address.
    func anyKeyHash160(_ address: String?) -> Data? {
        keyHash160(address) ?? (self == .btc ? BtcAddress.p2pkhHash(address) : nil)
    }

    /// The address an output script pays, or nil (OP_RETURN and the like).
    func address(of script: Data) -> String? {
        switch self {
        case .btc: return BtcAddress.fromScript(script)
        case .doge: return DogeAddress.fromScript(script)
        case .fch:
            return OfflineTx.address(of: script)
        case .bch:
            if let h = Scripts.p2pkhHash(script) { return address(hash160: h) }
            if let h = Scripts.p2shHash(script) { return CashAddrReader.encode(type: CashAddrReader.p2shType, hash: h) }
            return nil
        }
    }
}
