import Foundation
import FCCore
import FCDomain

// Transactions, offline. Safe never sees the chain: an online wallet (or
// the user, by hand) says which cashes exist, Safe builds and signs, and
// the signed hex leaves as text or a QR code for something online to
// broadcast. The document that travels is `RawTxInfo`, the same JSON
// Safe for Android, Safe for Mac and Freer exchange.

enum OfflineTx {

    enum Failure: Error, CustomStringConvertible {
        case notATx
        case senderMismatch(key: String, sender: String)
        case notMultisig
        case alreadySigned(String)
        case badHex
        case otherChain(String)

        var description: String {
            switch self {
            case .notATx:
                return String(localized: "That is not a transaction document (RawTxInfo JSON)")
            case .senderMismatch(let key, let sender):
                return String(localized: "The chosen key (\(key)) is not the transaction's sender (\(sender)). Choose the matching key.")
            case .notMultisig:
                return String(localized: "This is not a multisig transaction. Use Sign TX for it.")
            case .alreadySigned(let fid):
                return String(localized: "\(fid) has already signed this transaction")
            case .badHex:
                return String(localized: "That is not a transaction in hex")
            case .otherChain(let chain):
                return String(localized: "This is a \(chain) request: sign it in Sign TX. Multisig is supported on FCH only.")
            }
        }
    }

    // MARK: - reading a document

    /// Reads a `RawTxInfo` from pasted or scanned JSON, repairing what a
    /// signer can repair: a CLTV input that carries only its lock time,
    /// and a multisig document from Safe for Android or Mac, which names
    /// the group in `senderMultisig` rather than on each input.
    static func parse(_ json: String) throws -> RawTxInfo {
        let text = json.trimmingCharacters(in: .whitespacesAndNewlines)
        // A BCH, BTC, DOGE or ETH request would read as an FCH spend here.
        if let chain = ChainRequest.otherChain(in: text) { throw Failure.otherChain(chain) }
        guard text.hasPrefix("{"), var info = try? RawTxInfo.fromJson(text),
              info.inputs != nil || info.outputs != nil else {
            throw Failure.notATx
        }
        if let fields = JsonObjects.fields(text),
           let group = fields["senderMultisig"] as? [String: Any],
           let script = group["redeemScript"] as? String, !script.isEmpty,
           let multisig = try? Multisig(redeemScriptHex: script) {
            info.senderMultisig = multisig
            info.inputs = info.inputs?.map { slot in
                guard (slot.redeemScript ?? "").isEmpty, (slot.lockTime ?? 0) <= 0 else { return slot }
                var filled = slot
                filled.redeemScript = script
                return filled
            }
            if info.sender == nil { info.sender = multisig.id }
        }
        if let inputs = info.inputs {
            info.inputs = AdvancedTxBuilder.fillMissingRedeemScripts(inputs)
        }
        return info
    }

    /// Whether the document spends from a multisig group.
    static func isMultisig(_ info: RawTxInfo) -> Bool {
        (try? MultisigCosign.group(of: info)) != nil
    }

    /// The JSON to hand on. A multisig document also names its group in
    /// `senderMultisig`, where Safe for Android and Mac look for it.
    static func exportJson(_ info: RawTxInfo) throws -> String {
        let json = try info.exportJson()
        guard let group = try? MultisigCosign.group(of: info),
              var fields = JsonObjects.fields(json),
              let multisig = try? Multisig(pubkeys: group.pubkeys, m: group.m, n: group.n) else {
            return json
        }
        var block: [String: Any] = ["m": group.m, "n": group.n, "pubkeys": group.pubkeys, "fids": group.fids]
        block["id"] = multisig.id
        block["redeemScript"] = multisig.redeemScript
        fields["senderMultisig"] = block
        guard let data = try? JSONSerialization.data(withJSONObject: fields, options: [.prettyPrinted, .sortedKeys]),
              let out = String(data: data, encoding: .utf8) else { return json }
        return out.replacingOccurrences(of: "\\/", with: "/")
    }

    // MARK: - what a document will do

    /// The numbers behind a document, for showing before signing.
    struct Summary {
        var built: AdvancedTxBuilder.Built
        var totalIn: Int64
        var totalOut: Int64
        var fee: Int64 { built.fee }
        var change: Int64 { built.change }
        var txid: String { built.transaction.txidDisplay }
    }

    static func summarize(_ info: RawTxInfo) throws -> Summary {
        let built = try AdvancedTxBuilder.build(info, inputCashes: cashes(of: info))
        return Summary(built: built, totalIn: info.totalIn, totalOut: info.totalOut)
    }

    private static func cashes(of info: RawTxInfo) -> [Cash] {
        (info.inputs ?? []).compactMap { Cash(slot: $0) }
    }

    // MARK: - signing

    struct Signed {
        var hex: String
        var txid: String
        var transaction: Transaction
        /// The document as signed, sender and owners filled in.
        var info: RawTxInfo
    }

    /// Signs every input with one key: plain and time-locked single-sig
    /// inputs. A sender the document names must be the key's own FID.
    static func sign(_ info: RawTxInfo, prikey: Data) throws -> Signed {
        let fid = try FchAddress(publicKey: Secp256k1.publicKey(fromPrivateKey: prikey)).fid
        var info = info
        if let sender = info.sender, !sender.isEmpty, sender != fid {
            throw Failure.senderMismatch(key: fid, sender: sender)
        }
        info.sender = fid
        info.inputs = info.inputs?.map { slot in
            var slot = slot
            if (slot.owner ?? "").isEmpty { slot.owner = fid }
            return slot
        }
        let built = try AdvancedTxBuilder.build(info, inputCashes: cashes(of: info))
        let signed = try AdvancedTxBuilder.signAll(built.transaction, slots: info.inputs ?? [], privkey: prikey)
        return Signed(hex: Hex.encode(signed.serialized), txid: signed.txidDisplay, transaction: signed, info: info)
    }

    /// Adds one member's signatures to a multisig document.
    static func cosign(_ info: RawTxInfo, prikey: Data) throws -> RawTxInfo {
        guard isMultisig(info) else { throw Failure.notMultisig }
        let fid = try FchAddress(publicKey: Secp256k1.publicKey(fromPrivateKey: prikey)).fid
        if info.fidSigMap?[fid] != nil { throw Failure.alreadySigned(fid) }
        return try MultisigCosign.sign(info, inputCashes: cashes(of: info), privkey: prikey)
    }

    /// Merges the signers' documents and assembles the transaction.
    static func assemble(_ documents: [RawTxInfo]) throws -> Signed {
        let merged = try MultisigCosign.merge(documents)
        let raw = try MultisigCosign.assemble(merged, inputCashes: cashes(of: merged))
        let tx = try TxParser.parse(raw)
        return Signed(hex: Hex.encode(raw), txid: tx.txidDisplay, transaction: tx, info: merged)
    }

    // MARK: - what a transaction leaves behind

    /// The cashes a transaction creates for FIDs in `owned`. A cash paid
    /// to a known multisig group carries the group's redeem script, so it
    /// can be spent from here later.
    static func bornCashes(
        of tx: Transaction, owned: Set<String>, multisigs: [Multisig] = [], now: Date = Date()
    ) -> [Cash] {
        let txid = tx.txidDisplay
        var out: [Cash] = []
        for (index, output) in tx.outputs.enumerated() {
            guard let owner = address(of: output.scriptPubKey.bytes), owned.contains(owner) else { continue }
            let group = multisigs.first { $0.id == owner }
            out.append(Cash(
                owner: owner,
                value: Int64(clamping: output.value),
                type: group == nil ? nil : P2sh.Kind.multisig.rawValue,
                birthTxId: txid,
                birthIndex: index,
                redeemScript: group?.redeemScript,
                birthTime: Int64(now.timeIntervalSince1970),
                valid: true,
                localState: .unknown
            ))
        }
        return out
    }

    /// Every output's address and value, for showing a decoded transaction.
    static func outputs(of tx: Transaction) -> [(address: String?, value: Int64, opReturn: String?)] {
        tx.outputs.map { output in
            let script = output.scriptPubKey.bytes
            return (address(of: script), Int64(clamping: output.value), opReturnText(of: script))
        }
    }

    /// The FID a standard output script pays: P2PKH or P2SH.
    static func address(of script: Data) -> String? {
        let bytes = [UInt8](script)
        if bytes.count == 25, bytes[0] == 0x76, bytes[1] == 0xa9, bytes[2] == 0x14,
           bytes[23] == 0x88, bytes[24] == 0xac {
            return try? FchAddress(hash160: Data(bytes[3 ..< 23])).fid
        }
        if bytes.count == 23, bytes[0] == 0xa9, bytes[1] == 0x14, bytes[22] == 0x87 {
            return try? FchAddress(versionByte: FchAddress.p2shVersionByte, hash160: Data(bytes[2 ..< 22])).fid
        }
        return nil
    }

    private static func opReturnText(of script: Data) -> String? {
        let bytes = [UInt8](script)
        guard bytes.first == 0x6a, bytes.count >= 2 else { return nil }
        var offset = 1
        let length: Int
        switch bytes[1] {
        case 0x4c where bytes.count >= 3:
            length = Int(bytes[2]); offset = 3
        case 0x4d where bytes.count >= 4:
            length = Int(bytes[2]) | Int(bytes[3]) << 8; offset = 4
        default:
            length = Int(bytes[1]); offset = 2
        }
        guard offset + length <= bytes.count else { return nil }
        let payload = Data(bytes[offset ..< offset + length])
        return String(data: payload, encoding: .utf8) ?? Hex.encode(payload)
    }
}

/// Reads a serialized transaction — the inverse of `Transaction.serialized`.
enum TxParser {

    static func parse(hex: String) throws -> Transaction {
        let cleaned = hex.filter { !$0.isWhitespace }
        guard !cleaned.isEmpty, let data = Hex.decodeOrNil(cleaned) else { throw OfflineTx.Failure.badHex }
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> Transaction {
        var reader = Reader(bytes: [UInt8](data))
        let version = try reader.u32()
        let inputCount = try reader.varInt()
        guard inputCount > 0, inputCount <= 10_000 else { throw OfflineTx.Failure.badHex }
        var inputs: [TxInput] = []
        for _ in 0 ..< inputCount {
            let hash = try reader.take(32)
            let index = try reader.u32()
            let script = try reader.take(Int(try reader.varInt()))
            let sequence = try reader.u32()
            inputs.append(TxInput(
                outpoint: try OutPoint(prevTxHash: Data(hash), outIndex: index),
                scriptSig: Script(Data(script)), sequence: sequence
            ))
        }
        let outputCount = try reader.varInt()
        guard outputCount <= 10_000 else { throw OfflineTx.Failure.badHex }
        var outputs: [TxOutput] = []
        for _ in 0 ..< outputCount {
            let value = try reader.u64()
            let script = try reader.take(Int(try reader.varInt()))
            outputs.append(TxOutput(value: value, scriptPubKey: Script(Data(script))))
        }
        let locktime = try reader.u32()
        guard reader.atEnd else { throw OfflineTx.Failure.badHex }
        return Transaction(version: version, inputs: inputs, outputs: outputs, locktime: locktime)
    }

    private struct Reader {
        let bytes: [UInt8]
        var offset = 0

        var atEnd: Bool { offset == bytes.count }

        mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
            guard count >= 0, bytes.count - offset >= count else { throw OfflineTx.Failure.badHex }
            defer { offset += count }
            return bytes[offset ..< offset + count]
        }

        mutating func u32() throws -> UInt32 {
            try take(4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        }

        mutating func u64() throws -> UInt64 {
            try take(8).reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        }

        mutating func varInt() throws -> UInt64 {
            let first = try take(1).first!
            switch first {
            case 0xfd: return try take(2).reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            case 0xfe: return UInt64(try u32())
            case 0xff: return try u64()
            default: return UInt64(first)
            }
        }
    }
}
