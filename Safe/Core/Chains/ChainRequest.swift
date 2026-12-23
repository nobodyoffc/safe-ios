import Foundation
import FCCore
import FCDomain

/// A request to sign on a chain other than FCH, as MyCoins writes it:
/// `RawTxInfo` JSON with `"chain"` (BCH, BTC, DOGE) and, for BTC classic
/// and DOGE inputs, `"prevTxs"` {txid: hex}; or, for ETH, USDT and USDC,
/// `{"chain":"ETH","sender":"0x…","unsignedTx":"02…"}`. The checks, the
/// fee and the TX built are Safe for Android's (`TxHandler`), so the TX
/// signed here is the one MyCoins checks before broadcasting.
struct ChainRequest {

    struct Slot {
        var birthTxId: String?
        var birthIndex: Int?
        var value: Int64?
        var owner: String?
        var redeemScript: String?
        var lockTime: Int64?
    }

    var chainName: String?
    var sender: String?
    var inputs: [Slot] = []
    var outputs: [Slot] = []
    var changeTo: String?
    var feeRate: Double?
    var opReturn: String?
    var prevTxs: [String: String]?
    var unsignedTx: String?
    var multisig = false

    /// Why Safe won't sign a UTXO request (Android's `TxHandler.ChainProblem`).
    enum Problem: Error, CustomStringConvertible, Equatable {
        case unknownChain(String)
        case noInput, multisig, scriptInput, scriptOutput
        case badInput(String), badOutputAddress(String), dustOutput, badChangeAddress(String)
        case feeTooLow, feeTooHigh(String), notEnough
        case prevTxMissing, prevTxMismatch
        case badSender(String), mixedSenders, noKey(String)

        /// The Android enum name, for the self-check against Android's results.
        var code: String {
            switch self {
            case .unknownChain: return "UNKNOWN_CHAIN"
            case .noInput: return "NO_INPUT"
            case .multisig: return "MULTISIG"
            case .scriptInput: return "SCRIPT_INPUT"
            case .scriptOutput: return "SCRIPT_OUTPUT"
            case .badInput: return "BAD_INPUT"
            case .badOutputAddress: return "BAD_OUTPUT_ADDRESS"
            case .dustOutput: return "DUST_OUTPUT"
            case .badChangeAddress: return "BAD_CHANGE_ADDRESS"
            case .feeTooLow: return "FEE_TOO_LOW"
            case .feeTooHigh: return "FEE_TOO_HIGH"
            case .notEnough: return "NOT_ENOUGH"
            case .prevTxMissing: return "PREV_TX_MISSING"
            case .prevTxMismatch: return "PREV_TX_MISMATCH"
            case .badSender: return "BAD_SENDER"
            case .mixedSenders: return "MIXED_SENDERS"
            case .noKey: return "NO_KEY"
            }
        }

        var description: String {
            let reason: String
            switch self {
            case .unknownChain(let name):
                return String(localized: "Safe doesn't sign for this chain (\(name))")
            case .noInput: reason = String(localized: "the request has no inputs")
            case .multisig: reason = String(localized: "multisig is supported on FCH only")
            case .scriptInput: reason = String(localized: "time-locked and script inputs are supported on FCH only")
            case .scriptOutput: reason = String(localized: "time-locked and script outputs are supported on FCH only")
            case .badInput(let c): reason = String(localized: "an input is malformed or not from a \(c) address")
            case .badOutputAddress(let c): reason = String(localized: "an output address is not a valid \(c) address")
            case .dustOutput: reason = String(localized: "an output is too small to be relayed (dust)")
            case .badChangeAddress(let c): reason = String(localized: "the change address is not a valid \(c) address")
            case .feeTooLow: reason = String(localized: "the fee rate is below the network minimum")
            case .feeTooHigh(let c): reason = String(localized: "the fee rate is above Safe's limit for \(c)")
            case .notEnough: reason = String(localized: "the inputs don't cover the outputs")
            case .prevTxMissing: reason = String(localized: "an input comes without its previous transaction (classic 1… BTC and DOGE coins need it)")
            case .prevTxMismatch: reason = String(localized: "a previous transaction doesn't match its input (txid, index, amount or address)")
            case .badSender(let c): reason = String(localized: "the sender is not a valid \(c) address")
            case .mixedSenders: reason = String(localized: "all inputs must belong to the sender")
            case .noKey(let address): reason = String(localized: "no private key in Safe for \(address)")
            }
            return String(localized: "Can't sign: \(reason)")
        }
    }

    // MARK: reading

    /// The chain a document names, when it names one other than FCH:
    /// such a document skips the FCH path (`OfflineTx`). Nil for FCH or
    /// for text that is not a JSON object.
    static func otherChain(in json: String) -> String? {
        guard let fields = JsonObjects.fields(json.trimmingCharacters(in: .whitespacesAndNewlines)),
              let chain = fields["chain"] as? String else { return nil }
        return TxChain.of(chain) == .fch ? nil : chain
    }

    static func parse(_ json: String) throws -> ChainRequest {
        guard let f = JsonObjects.fields(json.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw OfflineTx.Failure.notATx
        }
        var r = ChainRequest()
        r.chainName = f["chain"] as? String
        r.sender = f["sender"] as? String
        r.changeTo = f["changeTo"] as? String
        r.feeRate = (f["feeRate"] as? NSNumber)?.doubleValue
        r.opReturn = f["opReturn"] as? String
        r.unsignedTx = f["unsignedTx"] as? String
        r.inputs = slots(f["inputs"])
        r.outputs = slots(f["outputs"])
        if let prev = f["prevTxs"] as? [String: Any] {
            r.prevTxs = prev.compactMapValues { $0 as? String }
        }
        r.multisig = !(f["senderMultisig"] is NSNull || f["senderMultisig"] == nil)
            || !(f["multisign"] is NSNull || f["multisign"] == nil)
        return r
    }

    private static func slots(_ any: Any?) -> [Slot] {
        guard let list = any as? [[String: Any]] else { return [] }
        return list.map { m in
            var value = (m["value"] as? NSNumber)?.int64Value
            if value == nil, let amount = m["amount"] as? NSNumber {
                value = NSDecimalNumber(decimal: amount.decimalValue * 100_000_000)
                    .rounding(accordingToBehavior: NSDecimalNumberHandler(
                        roundingMode: .plain, scale: 0, raiseOnExactness: false,
                        raiseOnOverflow: false, raiseOnUnderflow: false, raiseOnDivideByZero: false))
                    .int64Value
            }
            return Slot(
                birthTxId: m["birthTxId"] as? String,
                birthIndex: (m["birthIndex"] as? NSNumber)?.intValue,
                value: value,
                owner: m["owner"] as? String,
                redeemScript: m["redeemScript"] as? String,
                lockTime: (m["lockTime"] as? NSNumber)?.int64Value
            )
        }
    }

    var isEth: Bool { chainName?.caseInsensitiveCompare(EthTx.chain) == .orderedSame }

    var chain: TxChain? { TxChain.of(chainName) }

    /// The sender: `sender`, else the first input's owner.
    var senderAddress: String? {
        if let sender, !sender.isEmpty { return sender }
        return inputs.first?.owner
    }

    // MARK: checking (UTXO chains)

    /// Nil when Safe can build and sign it, else why not.
    func problem() -> Problem? {
        guard let chain, chain != .fch else {
            return chain == nil ? .unknownChain(chainName ?? "") : nil
        }
        let name = chain.rawValue
        guard !inputs.isEmpty else { return .noInput }
        if multisig { return .multisig }
        var totalIn: Int64 = 0
        for input in inputs {
            if !(input.redeemScript ?? "").isEmpty || input.lockTime != nil { return .scriptInput }
            guard let value = input.value, value > 0, let index = input.birthIndex, index >= 0,
                  let txid = input.birthTxId, txid.count == 64, Hex.decodeOrNil(txid) != nil else {
                return .badInput(name)
            }
            if chain == .btc || chain == .doge {
                guard chain.anyKeyHash160(input.owner) != nil else { return .badInput(name) }
                if chain.isLegacyInput(input.owner), let p = prevTxProblem(input) { return p }
            } else if input.owner != nil, !chain.isKeyAddress(input.owner) {
                return .badInput(name)
            }
            totalIn += value
        }
        if chain == .btc || chain == .doge, !(opReturn ?? "").isEmpty { return .scriptOutput }

        var totalOut: Int64 = 0
        for output in outputs {
            if !(output.redeemScript ?? "").isEmpty || output.lockTime != nil { return .scriptOutput }
            if chain.outputScript(output.owner) == nil { return .badOutputAddress(name) }
            guard let value = output.value, value >= chain.minOutput else { return .dustOutput }
            totalOut += value
        }

        guard let change = changeAddress, chain.isKeyAddress(change) else { return .badChangeAddress(name) }

        if let feeRate, feeRate > 0 {
            if feeRate < chain.minFeeRate - 1e-12 { return .feeTooLow }
            if chain.maxFeeRate > 0, feeRate > chain.maxFeeRate + 1e-12 { return .feeTooHigh(name) }
        }
        if totalOut >= totalIn { return .notEnough }
        return nil
    }

    var changeAddress: String? { changeTo ?? sender ?? inputs.first?.owner }

    /// A legacy-signed input's previous TX must hash to its txid and pay,
    /// at its index, exactly its value to its address.
    private func prevTxProblem(_ input: Slot) -> Problem? {
        guard let txid = input.birthTxId,
              let hex = prevTxs?.first(where: { $0.key.caseInsensitiveCompare(txid) == .orderedSame })?.value else {
            return .prevTxMissing
        }
        guard let prev = try? UtxoTx.parse(hex: hex), prev.txid.caseInsensitiveCompare(txid) == .orderedSame,
              let index = input.birthIndex, index < prev.outputs.count else { return .prevTxMismatch }
        let out = prev.outputs[index]
        guard Int64(clamping: out.value) == input.value, let want = chain?.outputScript(input.owner),
              want == out.script else { return .prevTxMismatch }
        return nil
    }

    // MARK: fee and TX

    /// The fee Android's `TxHandler.calcFee` works out: the rate rounded
    /// to whole sat/byte, change counted only if it can pay for its own
    /// output and stay at `minOutput` or more.
    func fee() -> Int64 { priced().fee }

    /// The fee, and whether it includes a change output.
    private func priced() -> (fee: Int64, hasChange: Bool) {
        guard let chain else { return (0, false) }
        let rate = (feeRate ?? 0) > 0 ? feeRate! : TxFee.defaultFeeRate
        let perByte = Int64((rate / 1000 * 100_000_000).rounded())
        let opReturnBytes = Data((opReturn ?? "").utf8)
        let opReturnLen = opReturnBytes.isEmpty ? 0 : Self.opReturnLen(opReturnBytes.count)

        let totalOutSize = outputs.reduce(Int64(0)) { $0 + chain.outputSize($1.owner) }
        let totalOut = outputs.reduce(Int64(0)) { $0 + ($1.value ?? 0) }
        let totalInSize = inputs.reduce(Int64(0)) { $0 + chain.inputSize($1.owner) }
        let totalIn = inputs.reduce(Int64(0)) { $0 + ($1.value ?? 0) }

        var change = changeTo
        if change == nil || change!.isEmpty { change = sender }
        let changeSize = chain.outputSize(change)

        let sizeWithout = chain.baseSize + totalInSize + totalOutSize + Int64(opReturnLen)
        let feeWithout = perByte * sizeWithout
        if totalIn - totalOut - feeWithout >= chain.minOutput {
            let feeWith = perByte * (sizeWithout + changeSize)
            if totalIn - totalOut - feeWith >= chain.minOutput { return (feeWith, true) }
        }
        return (feeWithout, false)
    }

    private static func opReturnLen(_ length: Int) -> Int {
        let dataLen = length < 76 ? length + 1 : length < 256 ? length + 2 : length + 3
        return (dataLen + 1) + VarInt.encode(UInt64(dataLen + 1)).count + 8
    }

    /// The unsigned TX: inputs in order, the requested outputs, change to
    /// `changeTo` if `priced()` counted it, then OP_RETURN.
    func buildUnsigned() throws -> UtxoTx {
        if let p = problem() { throw p }
        guard let chain else { throw Problem.unknownChain(chainName ?? "") }
        var tx = UtxoTx()
        tx.version = 2
        var totalIn: Int64 = 0
        for input in inputs {
            guard let txid = input.birthTxId, let hash = Hex.decodeOrNil(txid) else { throw Problem.badInput(chain.rawValue) }
            tx.inputs.append(.init(prevHash: Data(hash.reversed()), index: UInt32(input.birthIndex ?? 0),
                                   scriptSig: Data(), sequence: 0xffff_ffff))
            totalIn += input.value ?? 0
        }
        var totalOut: Int64 = 0
        for output in outputs {
            guard let script = chain.outputScript(output.owner) else { throw Problem.badOutputAddress(chain.rawValue) }
            tx.outputs.append(.init(value: UInt64(output.value ?? 0), script: script))
            totalOut += output.value ?? 0
        }
        let (fee, hasChange) = priced()
        guard totalOut + fee <= totalIn else { throw Problem.notEnough }
        // Not a second look at the amount: a change that cannot pay for its
        // own output would leave the TX below its fee rate.
        if hasChange {
            let change = totalIn - totalOut - fee
            guard let script = chain.outputScript(changeAddress) else { throw Problem.badChangeAddress(chain.rawValue) }
            tx.outputs.append(.init(value: UInt64(change), script: script))
        }
        let data = Data((opReturn ?? "").utf8)
        if !data.isEmpty {
            tx.outputs.append(.init(value: 0, script: ScriptBuilder.opReturnOutput(data: data).bytes))
        }
        return tx
    }

    // MARK: signing

    /// The key hash every input must belong to: the sender's.
    func senderHash160() throws -> Data {
        guard let chain, let hash = chain.keyHash160(senderAddress) else {
            throw Problem.badSender(chain?.rawValue ?? chainName ?? "")
        }
        for input in inputs where input.owner != nil {
            guard chain.anyKeyHash160(input.owner) == hash else { throw Problem.mixedSenders }
        }
        return hash
    }

    /// Signs the unsigned TX with `prikey`, whose key must be the sender's.
    /// The result, without its signatures, must be the unsigned TX, and
    /// every input must be signed.
    func sign(prikey: Data) throws -> Data {
        guard let chain else { throw Problem.unknownChain(chainName ?? "") }
        let unsigned = try buildUnsigned()
        let pubkey = try Secp256k1.publicKey(fromPrivateKey: prikey)
        guard Hash.hash160(pubkey) == (try senderHash160()) else {
            throw OfflineTx.Failure.senderMismatch(key: chain.address(hash160: Hash.hash160(pubkey)),
                                                  sender: senderAddress ?? "")
        }
        let unsignedBytes = unsigned.serialize(withWitness: false)
        let signed: Data
        switch chain {
        case .bch:
            guard let fcTx = try? TxParser.parse(unsignedBytes) else { throw UtxoTx.Failure.malformed("unsigned TX") }
            var tx = fcTx
            for (i, input) in inputs.enumerated() {
                tx = try TxHandler.signP2pkhInput(tx: tx, inputIndex: i, privateKey: prikey,
                                                  prevValueSats: UInt64(input.value ?? 0))
            }
            signed = tx.serialized
        case .btc, .doge:
            signed = try UtxoTx.signEcdsa(
                unsigned: unsignedBytes,
                amounts: inputs.map { $0.value ?? 0 },
                legacy: inputs.map { chain.isLegacyInput($0.owner) },
                prikey: prikey
            )
        case .fch:
            throw Problem.unknownChain(chain.rawValue)
        }
        let check = try UtxoTx.parse(signed)
        guard check.withoutSignatures == unsignedBytes, check.allInputsSigned else {
            throw UtxoTx.Failure.malformed("the signed TX is not the TX shown")
        }
        return signed
    }
}
