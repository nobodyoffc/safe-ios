import Foundation
import FCCore

/// A UTXO transaction read and written with or without SegWit witnesses
/// (BIP144), the BIP143 digest of native SegWit inputs and the legacy
/// digest of classic ones. The port of Safe for Android's `SegwitTx`:
/// BCH, BTC and DOGE requests are built, shown and checked through it.
struct UtxoTx: Equatable {

    enum Failure: Error, CustomStringConvertible {
        case malformed(String)

        var description: String {
            switch self {
            case .malformed(let why): return String(localized: "Not a transaction: \(why)")
            }
        }
    }

    static let sighashAll: UInt32 = 0x01

    struct Input: Equatable {
        /// The previous TX hash as serialized (the txid byte-reversed).
        var prevHash: Data
        var index: UInt32
        var scriptSig: Data
        var sequence: UInt32
        var witness: [Data] = []

        /// The previous TX id as shown, and as a request's `birthTxId`.
        var prevTxId: String { Hex.encode(Data(prevHash.reversed())) }
    }

    struct Output: Equatable {
        var value: UInt64
        var script: Data
    }

    var version: UInt32 = 2
    var inputs: [Input] = []
    var outputs: [Output] = []
    var locktime: UInt32 = 0

    // MARK: reading

    /// Exactly one TX, with or without witnesses.
    static func parse(_ data: Data) throws -> UtxoTx {
        var r = Reader(bytes: [UInt8](data))
        var tx = UtxoTx()
        tx.version = try r.u32()
        var segwit = false
        if r.remaining >= 2, r.bytes[r.p] == 0, r.bytes[r.p + 1] == 1 {
            segwit = true
            r.p += 2
        }
        let inputCount = try r.varInt()
        guard inputCount > 0 else { throw Failure.malformed("no inputs") }
        for _ in 0 ..< inputCount {
            let hash = try r.take(32)
            let index = try r.u32()
            let script = try r.take(try r.varLen())
            let sequence = try r.u32()
            tx.inputs.append(Input(prevHash: hash, index: index, scriptSig: script, sequence: sequence))
        }
        let outputCount = try r.varInt()
        for _ in 0 ..< outputCount {
            let value = try r.u64()
            tx.outputs.append(Output(value: value, script: try r.take(try r.varLen())))
        }
        if segwit {
            var any = false
            for i in tx.inputs.indices {
                let n = try r.varInt()
                for _ in 0 ..< n { tx.inputs[i].witness.append(try r.take(try r.varLen())) }
                if n > 0 { any = true }
            }
            // BIP144: a TX with the marker must carry some witness data.
            guard any else { throw Failure.malformed("SegWit marker without witnesses") }
        }
        tx.locktime = try r.u32()
        guard r.remaining == 0 else { throw Failure.malformed("extra bytes after the transaction") }
        return tx
    }

    static func parse(hex: String) throws -> UtxoTx {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Hex.decodeOrNil(cleaned), !data.isEmpty else { throw Failure.malformed("not hex") }
        return try parse(data)
    }

    // MARK: writing

    var hasWitness: Bool { inputs.contains { !$0.witness.isEmpty } }

    /// BIP144 with marker, flag and witnesses when `withWitness` and there are any.
    func serialize(withWitness: Bool) -> Data {
        let w = withWitness && hasWitness
        var out = Data()
        out.append(Self.le32(version))
        if w { out.append(contentsOf: [0x00, 0x01]) }
        out.append(VarInt.encode(UInt64(inputs.count)))
        for input in inputs {
            out.append(input.prevHash)
            out.append(Self.le32(input.index))
            out.append(Self.varBytes(input.scriptSig))
            out.append(Self.le32(input.sequence))
        }
        out.append(VarInt.encode(UInt64(outputs.count)))
        for output in outputs {
            out.append(Self.le64(output.value))
            out.append(Self.varBytes(output.script))
        }
        if w {
            for input in inputs {
                out.append(VarInt.encode(UInt64(input.witness.count)))
                for item in input.witness { out.append(Self.varBytes(item)) }
            }
        }
        out.append(Self.le32(locktime))
        return out
    }

    /// The hash of the serialization without witnesses, byte-reversed, as hex.
    var txid: String { Hex.encode(Data(Hash.doubleSha256(serialize(withWitness: false)).reversed())) }

    /// This TX with every scriptSig and witness emptied: a signed TX
    /// becomes the TX that was signed.
    var withoutSignatures: Data {
        var copy = self
        for i in copy.inputs.indices {
            copy.inputs[i].scriptSig = Data()
            copy.inputs[i].witness = []
        }
        return copy.serialize(withWitness: false)
    }

    /// True if every input carries a scriptSig or a witness.
    var allInputsSigned: Bool { inputs.allSatisfy { !$0.scriptSig.isEmpty || !$0.witness.isEmpty } }

    // MARK: digests

    /// BIP143: input `index`, spending `amount` satoshi locked by `scriptCode`.
    func bip143Digest(index: Int, scriptCode: Data, amount: UInt64, sighashType: UInt32) -> Data {
        var prevouts = Data()
        var sequences = Data()
        for input in inputs {
            prevouts.append(input.prevHash)
            prevouts.append(Self.le32(input.index))
            sequences.append(Self.le32(input.sequence))
        }
        var outs = Data()
        for output in outputs {
            outs.append(Self.le64(output.value))
            outs.append(Self.varBytes(output.script))
        }
        let input = inputs[index]
        var pre = Data()
        pre.append(Self.le32(version))
        pre.append(Hash.doubleSha256(prevouts))
        pre.append(Hash.doubleSha256(sequences))
        pre.append(input.prevHash)
        pre.append(Self.le32(input.index))
        pre.append(Self.varBytes(scriptCode))
        pre.append(Self.le64(amount))
        pre.append(Self.le32(input.sequence))
        pre.append(Hash.doubleSha256(outs))
        pre.append(Self.le32(locktime))
        pre.append(Self.le32(sighashType))
        return Hash.doubleSha256(pre)
    }

    /// The legacy (pre-SegWit) digest of input `index`, locked by `scriptCode`.
    func legacyDigest(index: Int, scriptCode: Data, sighashType: UInt32) -> Data {
        var copy = self
        for j in copy.inputs.indices {
            copy.inputs[j].scriptSig = j == index ? scriptCode : Data()
            copy.inputs[j].witness = []
        }
        var pre = copy.serialize(withWitness: false)
        pre.append(Self.le32(sighashType))
        return Hash.doubleSha256(pre)
    }

    // MARK: signing (BTC, DOGE)

    /// Signs every input of `unsigned` as a coin of `prikey`, SIGHASH_ALL,
    /// RFC 6979 low-S ECDSA in DER: a bc1q… input with the BIP143 digest
    /// and the witness `[signature, pubkey]`; a classic one (`legacy[i]`)
    /// with the legacy digest and the scriptSig `<signature> <pubkey>`.
    /// `amounts` are the inputs' values; BIP143 commits to them, the
    /// legacy digest does not (the caller checks them first).
    static func signEcdsa(unsigned: Data, amounts: [Int64], legacy: [Bool], prikey: Data) throws -> Data {
        let base = try parse(unsigned)
        var tx = base
        guard amounts.count == base.inputs.count, legacy.count == base.inputs.count else {
            throw Failure.malformed("one amount and kind per input is needed")
        }
        let pubkey = try Secp256k1.publicKey(fromPrivateKey: prikey)
        let scriptCode = Scripts.p2pkh(Hash.hash160(pubkey))
        // Every digest is of the unsigned TX: signing one input never changes another's.
        for i in base.inputs.indices {
            guard amounts[i] > 0 else { throw Failure.malformed("input \(i) has no amount") }
            let digest = legacy[i]
                ? base.legacyDigest(index: i, scriptCode: scriptCode, sighashType: sighashAll)
                : base.bip143Digest(index: i, scriptCode: scriptCode, amount: UInt64(amounts[i]), sighashType: sighashAll)
            let signature = try Secp256k1.signSighash(privateKey: prikey, sighash: digest) + Data([UInt8(sighashAll)])
            if legacy[i] {
                // Pushes of up to 75 bytes: the length is the opcode.
                tx.inputs[i].scriptSig = varBytes(signature) + varBytes(pubkey)
                tx.inputs[i].witness = []
            } else {
                tx.inputs[i].scriptSig = Data()
                tx.inputs[i].witness = [signature, pubkey]
            }
        }
        return tx.serialize(withWitness: true)
    }

    // MARK: bytes

    static func le32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    static func le64(_ v: UInt64) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    static func varBytes(_ b: Data) -> Data { VarInt.encode(UInt64(b.count)) + b }

    private struct Reader {
        let bytes: [UInt8]
        var p = 0

        var remaining: Int { bytes.count - p }

        func need(_ n: UInt64) throws {
            guard n <= UInt64(remaining) else { throw Failure.malformed("incomplete") }
        }

        mutating func take(_ n: UInt64) throws -> Data {
            try need(n)
            defer { p += Int(n) }
            return Data(bytes[p ..< p + Int(n)])
        }

        mutating func u32() throws -> UInt32 {
            try need(4)
            defer { p += 4 }
            return UInt32(bytes[p]) | UInt32(bytes[p + 1]) << 8 | UInt32(bytes[p + 2]) << 16 | UInt32(bytes[p + 3]) << 24
        }

        mutating func u64() throws -> UInt64 {
            let lo = UInt64(try u32())
            let hi = UInt64(try u32())
            guard hi < 0x8000_0000 else { throw Failure.malformed("value out of range") }
            return lo | hi << 32
        }

        mutating func varInt() throws -> UInt64 {
            try need(1)
            let first = bytes[p]
            p += 1
            switch first {
            case 0 ..< 0xfd: return UInt64(first)
            case 0xfd:
                try need(2)
                defer { p += 2 }
                return UInt64(bytes[p]) | UInt64(bytes[p + 1]) << 8
            case 0xfe: return UInt64(try u32())
            default: throw Failure.malformed("count too large")
            }
        }

        /// A length that must fit in what is left.
        mutating func varLen() throws -> UInt64 {
            let n = try varInt()
            try need(n)
            return n
        }
    }
}
