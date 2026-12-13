import Foundation
import FCCore

// Addresses of the chains Safe signs for besides FCH, read as strictly as
// Safe for Android reads them (FC-AJDK `CashAddr`, `BtcAddress`,
// `DogeAddress`): a mistyped or foreign address is refused rather than
// turned into a wrong hash. FCCore writes these addresses; reading them is
// here.

/// Output scripts.
enum Scripts {
    static func p2pkh(_ hash160: Data) -> Data {
        Data([0x76, 0xa9, 0x14]) + hash160 + Data([0x88, 0xac])
    }

    static func p2sh(_ hash160: Data) -> Data {
        Data([0xa9, 0x14]) + hash160 + Data([0x87])
    }

    /// `OP_0 <program>`: P2WPKH for 20 bytes, P2WSH for 32.
    static func witnessV0(_ program: Data) -> Data {
        Data([0x00, UInt8(program.count)]) + program
    }

    /// The hash a P2PKH script pays, or nil.
    static func p2pkhHash(_ script: Data) -> Data? {
        let s = [UInt8](script)
        guard s.count == 25, s[0] == 0x76, s[1] == 0xa9, s[2] == 20, s[23] == 0x88, s[24] == 0xac else { return nil }
        return Data(s[3 ..< 23])
    }

    /// The hash a P2SH script pays, or nil.
    static func p2shHash(_ script: Data) -> Data? {
        let s = [UInt8](script)
        guard s.count == 23, s[0] == 0xa9, s[1] == 20, s[22] == 0x87 else { return nil }
        return Data(s[2 ..< 22])
    }
}

/// Regroups bits (BIP173 reference). Nil when the padding is invalid.
enum BitGroups {
    static func convert(_ data: [UInt8], from: Int, to: Int, pad: Bool) -> [UInt8]? {
        var acc = 0
        var bits = 0
        let maxv = (1 << to) - 1
        var out: [UInt8] = []
        for value in data {
            guard Int(value) >> from == 0 else { return nil }
            acc = (acc << from) | Int(value)
            bits += from
            while bits >= to {
                bits -= to
                out.append(UInt8((acc >> bits) & maxv))
            }
        }
        if pad {
            if bits > 0 { out.append(UInt8((acc << (to - bits)) & maxv)) }
        } else if bits >= from || ((acc << (to - bits)) & maxv) != 0 {
            return nil
        }
        return out
    }
}

/// BIP173 Bech32 (checksum constant 1). A Bech32m address (bc1p…) fails
/// its checksum here, which is how Taproot is refused.
enum Bech32Reader {
    static let charset = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l")

    private static func polymod(_ values: [UInt8]) -> UInt32 {
        let gen: [UInt32] = [0x3b6a_57b2, 0x2650_8e6d, 0x1ea1_19fa, 0x3d42_33dd, 0x2a14_62b3]
        var chk: UInt32 = 1
        for v in values {
            let top = chk >> 25
            chk = (chk & 0x1ff_ffff) << 5 ^ UInt32(v)
            for i in 0 ..< 5 where (top >> UInt32(i)) & 1 == 1 { chk ^= gen[i] }
        }
        return chk
    }

    private static func hrpExpand(_ hrp: [UInt8]) -> [UInt8] {
        hrp.map { $0 >> 5 } + [0] + hrp.map { $0 & 31 }
    }

    /// The human-readable part and the data words, checksum removed.
    static func decode(_ text: String) -> (hrp: String, data: [UInt8])? {
        let bytes = Array(text.utf8)
        guard bytes.count >= 8, bytes.count <= 90 else { return nil }
        guard bytes.allSatisfy({ $0 >= 33 && $0 <= 126 }) else { return nil }
        let lower = text.lowercased()
        guard text == lower || text == text.uppercased() else { return nil }
        guard let sep = lower.lastIndex(of: "1") else { return nil }
        let hrp = String(lower[..<sep])
        let rest = lower[lower.index(after: sep)...]
        guard !hrp.isEmpty, rest.count >= 6 else { return nil }
        var data: [UInt8] = []
        for c in rest {
            guard let v = charset.firstIndex(of: c) else { return nil }
            data.append(UInt8(v))
        }
        guard polymod(hrpExpand(Array(hrp.utf8)) + data) == 1 else { return nil }
        return (hrp, Array(data.dropLast(6)))
    }
}

/// Bitcoin Cash CashAddr, mainnet, 20-byte hashes.
enum CashAddrReader {
    static let prefix = "bitcoincash"
    static let p2pkhType = 0
    static let p2shType = 1
    private static let charset = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l")

    static func encode(type: Int, hash: Data) -> String {
        (try? CashAddr.encodeWithPrefix(hash: hash, kind: type == p2shType ? .p2sh : .p2pkh)) ?? ""
    }

    private static func polymod(_ values: [UInt8]) -> UInt64 {
        var c: UInt64 = 1
        for value in values {
            let c0 = c >> 35
            c = ((c & 0x07_ffff_ffff) << 5) ^ UInt64(value)
            if c0 & 0x01 != 0 { c ^= 0x98_f2bc_8e61 }
            if c0 & 0x02 != 0 { c ^= 0x79_b76d_99e2 }
            if c0 & 0x04 != 0 { c ^= 0xf3_3e5f_b3c4 }
            if c0 & 0x08 != 0 { c ^= 0xae_2eab_e2a8 }
            if c0 & 0x10 != 0 { c ^= 0x1e_4f43_e470 }
        }
        return c ^ 1
    }

    /// Type and hash of a mainnet CashAddr, with or without its prefix.
    static func decode(_ address: String?) -> (type: Int, hash: Data)? {
        guard let address, !address.isEmpty else { return nil }
        guard address == address.lowercased() || address == address.uppercased() else { return nil }
        var addr = address.lowercased()
        var pre = prefix
        if let colon = addr.firstIndex(of: ":") {
            pre = String(addr[..<colon])
            addr = String(addr[addr.index(after: colon)...])
            guard pre == prefix else { return nil }
        }
        guard addr.count == 42 else { return nil }
        var data: [UInt8] = []
        for c in addr {
            guard let v = charset.firstIndex(of: c) else { return nil }
            data.append(UInt8(v))
        }
        let prefixWords = Array(pre.utf8).map { $0 & 0x1f }
        guard polymod(prefixWords + [0] + data) == 0 else { return nil }
        guard let payload = BitGroups.convert(Array(data.dropLast(8)), from: 5, to: 8, pad: false),
              payload.count == 21 else { return nil }
        let version = Int(payload[0])
        guard version & 0x80 == 0, version & 0x07 == 0 else { return nil }
        let type = version >> 3
        guard type == p2pkhType || type == p2shType else { return nil }
        return (type, Data(payload[1...]))
    }
}

/// Base58Check addresses: a version byte and a 20-byte hash.
enum Base58Address {
    static func decode(_ address: String?) -> (version: UInt8, hash: Data)? {
        guard let address else { return nil }
        guard let payload = try? Base58Check.decode(address.trimmingCharacters(in: .whitespaces)),
              payload.count == 21 else { return nil }
        return (payload[payload.startIndex], Data(payload.dropFirst()))
    }

    static func encode(version: UInt8, hash: Data) -> String {
        Base58Check.encode(Data([version]) + hash)
    }
}

/// Bitcoin mainnet: 1…, 3… and native SegWit v0 bc1q… (P2WPKH, P2WSH).
enum BtcAddress {
    static let hrp = "bc"

    static func outputScript(_ address: String?) -> Data? {
        guard let a = address?.trimmingCharacters(in: .whitespaces), !a.isEmpty else { return nil }
        if a.lowercased().hasPrefix(hrp + "1") {
            return segwitV0Program(a).map(Scripts.witnessV0)
        }
        guard let d = Base58Address.decode(a) else { return nil }
        switch d.version {
        case 0x00: return Scripts.p2pkh(d.hash)
        case 0x05: return Scripts.p2sh(d.hash)
        default: return nil
        }
    }

    /// The key hash of a bc1q… P2WPKH address.
    static func p2wpkhHash(_ address: String?) -> Data? {
        guard let a = address?.trimmingCharacters(in: .whitespaces),
              let program = segwitV0Program(a), program.count == 20 else { return nil }
        return program
    }

    /// The key hash of a classic 1… address.
    static func p2pkhHash(_ address: String?) -> Data? {
        guard let d = Base58Address.decode(address), d.version == 0x00 else { return nil }
        return d.hash
    }

    static func segwitV0(_ program: Data) -> String {
        (try? Bech32.segwitAddress(hash160: program, hrp: hrp, witnessVersion: 0)) ?? ""
    }

    static func p2pkhAddress(_ hash: Data) -> String { Base58Address.encode(version: 0x00, hash: hash) }
    static func p2shAddress(_ hash: Data) -> String { Base58Address.encode(version: 0x05, hash: hash) }

    static func fromScript(_ script: Data) -> String? {
        if let h = Scripts.p2pkhHash(script) { return p2pkhAddress(h) }
        if let h = Scripts.p2shHash(script) { return p2shAddress(h) }
        let s = [UInt8](script)
        if s.count == 22 || s.count == 34, s[0] == 0x00, Int(s[1]) == s.count - 2 {
            return segwitV0(Data(s[2...]))
        }
        return nil
    }

    /// 34 (1…), 32 (3…), 31 (bc1q P2WPKH), 43 (P2WSH).
    static func outputSize(_ address: String?) -> Int64 {
        guard let script = outputScript(address) else { return 34 }
        return Int64(8 + 1 + script.count)
    }

    private static func segwitV0Program(_ address: String) -> Data? {
        guard let d = Bech32Reader.decode(address), d.hrp == hrp, let version = d.data.first, version == 0,
              let program = BitGroups.convert(Array(d.data.dropFirst()), from: 5, to: 8, pad: false),
              program.count == 20 || program.count == 32 else { return nil }
        return Data(program)
    }
}

/// Dogecoin mainnet: D… (P2PKH, 0x1e) and P2SH (0x16). No SegWit.
enum DogeAddress {
    static func outputScript(_ address: String?) -> Data? {
        guard let d = Base58Address.decode(address) else { return nil }
        switch d.version {
        case 0x1e: return Scripts.p2pkh(d.hash)
        case 0x16: return Scripts.p2sh(d.hash)
        default: return nil
        }
    }

    static func p2pkhHash(_ address: String?) -> Data? {
        guard let d = Base58Address.decode(address), d.version == 0x1e else { return nil }
        return d.hash
    }

    static func p2pkhAddress(_ hash: Data) -> String { Base58Address.encode(version: 0x1e, hash: hash) }

    static func fromScript(_ script: Data) -> String? {
        if let h = Scripts.p2pkhHash(script) { return p2pkhAddress(h) }
        if let h = Scripts.p2shHash(script) { return Base58Address.encode(version: 0x16, hash: h) }
        return nil
    }
}
