import Foundation
import FCCore
import FCDomain

/// What Safe shows before signing a request for BCH, BTC, DOGE, ETH, USDT
/// or USDC, and the signing itself. Everything shown is read from the
/// bytes that are signed: the unsigned TX Safe builds (UTXO chains) or the
/// unsigned EIP-1559 TX it was given (ETH). The key is found from the
/// sender: on UTXO chains its public key hash is the FID's, on ETH each
/// key's ETH address is worked out and compared.
struct ChainReview {

    enum Body {
        case utxo(ChainRequest, TxChain, UtxoTx)
        case eth(EthTx)
    }

    struct Payment: Hashable {
        var address: String
        var amount: String
    }

    let body: Body
    let key: KeyInfo
    /// "BCH · Bitcoin Cash".
    let banner: String
    /// The sender, as the chain writes it.
    let senderAddress: String
    /// What the TX pays, highlighted; on UTXO chains every requested
    /// output, even one that pays the sender.
    var payments: [Payment] = []
    /// Change back to the sender: address and amount.
    var change: [Payment] = []
    /// OP_RETURN data.
    var dataLines: [String] = []
    /// Spent coins: outpoint (and, for a classic BTC coin, its address) and amount.
    var spending: [Payment] = []
    /// The rest, as label and value: sum and fee, or nonce, gas and fees.
    var details: [(String, String)] = []

    struct Signed {
        var hex: String
        var txid: String
    }

    func sign(prikey: Data) throws -> Signed {
        switch body {
        case .utxo(let request, _, _):
            let signed = try request.sign(prikey: prikey)
            return Signed(hex: Hex.encode(signed), txid: try UtxoTx.parse(signed).txid)
        case .eth(let tx):
            let signed = try tx.sign(prikey: prikey)
            guard try EthTx.unsignedOf(signed) == tx.unsigned else { throw EthTx.Problem.malformed }
            return Signed(hex: Hex.encode(signed), txid: EthTx.txHash(signed))
        }
    }
}

@MainActor
enum ChainSigning {

    /// The review of a request whose `chain` is not FCH. Throws why Safe
    /// can't sign it.
    static func review(json: String, session: SafeSession) throws -> ChainReview {
        let request = try ChainRequest.parse(json)
        if request.isEth { return try reviewEth(request, session: session) }
        guard let chain = request.chain, chain != .fch else {
            throw ChainRequest.Problem.unknownChain(request.chainName ?? "")
        }
        if let problem = request.problem() { throw problem }
        let hash = try request.senderHash160()
        let sender = chain.address(hash160: hash)
        let fid = try FchAddress(hash160: hash).fid
        guard let key = session.key(fid: fid), key.hasPrivkey else { throw ChainRequest.Problem.noKey(sender) }

        let unsigned = try request.buildUnsigned()
        var review = ChainReview(
            body: .utxo(request, chain, unsigned), key: key,
            banner: "\(chain.rawValue) · \(chain.displayName)", senderAddress: sender
        )
        // Safe writes the requested outputs first, then the change: those
        // are payments even when they pay the sender; an output after them
        // is change only if it goes back to the sender.
        let paymentCount = request.outputs.count
        for (i, output) in unsigned.outputs.enumerated() {
            let amount = "\(Fch.text(Int64(output.value))) \(chain.unit)"
            guard let address = chain.address(of: output.script) else {
                review.dataLines.append(opReturnText(output.script) ?? Hex.encode(output.script))
                continue
            }
            if i >= paymentCount, chain.anyKeyHash160(address) == hash {
                review.change.append(.init(address: address, amount: amount))
            } else {
                review.payments.append(.init(address: address, amount: amount))
            }
        }
        var spendingSum: Int64 = 0
        for input in request.inputs {
            let value = input.value ?? 0
            spendingSum += value
            var outpoint = "\(input.birthTxId ?? ""):\(String(input.birthIndex ?? 0))"
            if chain == .btc, chain.isLegacyInput(input.owner) { outpoint += "\n" + (input.owner ?? "") }
            review.spending.append(.init(address: outpoint, amount: "\(Fch.text(value)) \(chain.unit)"))
        }
        let payingSum = unsigned.outputs.reduce(Int64(0)) { $0 + Int64($1.value) }
        let fee = spendingSum - payingSum
        var feeText = "\(Fch.text(fee)) \(chain.unit) (\(String(fee)) sat"
        if let rate = request.feeRate {
            feeText += ", \(perByte(rate)) \(chain.feeRateUnit)"
        }
        feeText += ")"
        review.details = [
            (String(localized: "Sum"), "\(Fch.text(spendingSum)) \(chain.unit)"),
            (String(localized: "Fee"), feeText),
        ]
        return review
    }

    private static func reviewEth(_ request: ChainRequest, session: SafeSession) throws -> ChainReview {
        let tx: EthTx
        do {
            tx = try EthTx(unsignedHex: request.unsignedTx ?? "")
        } catch {
            throw EthTx.Problem.malformed
        }
        if let problem = tx.check() { throw problem }
        guard let sender = EthTx.parseAddress(request.sender) else { throw ChainRequest.Problem.badSender(EthTx.chain) }
        guard let key = session.signingKeys.first(where: { key in
            key.pubkey.flatMap { EthTx.address(pubkey33: $0) } == sender
        }) else {
            throw ChainRequest.Problem.noKey(EthTx.checksum(sender))
        }
        var review = ChainReview(body: .eth(tx), key: key, banner: "ETH · Ethereum", senderAddress: EthTx.checksum(sender))
        review.payments = [.init(address: EthTx.checksum(tx.recipient), amount: tx.amountText)]
        if let token = tx.token {
            review.details.append((String(localized: "Token contract"), "\(token.symbol) \(EthTx.checksum(token.contract))"))
        }
        review.details += [
            (String(localized: "Nonce"), BigBytes.decimal(tx.nonce)),
            (String(localized: "Gas limit"), BigBytes.decimal(tx.gasLimit)),
            (String(localized: "Max fee per gas"), "\(EthTx.gwei(tx.maxFeePerGas)) gwei"),
            (String(localized: "Priority fee per gas"), "\(EthTx.gwei(tx.maxPriorityFeePerGas)) gwei"),
            (String(localized: "Max network fee"), "\(EthTx.ether(tx.maxFee)) ETH"),
        ]
        return review
    }

    /// Coin per KB as satoshi per byte: 0.00001 → "1".
    static func perByte(_ coinPerKb: Double) -> String {
        let value = (Decimal(string: String(coinPerKb)) ?? Decimal(coinPerKb)) * 100_000
        return NSDecimalNumber(decimal: value).stringValue
    }

    /// The text an `OP_RETURN <push>` carries, as UTF-8.
    static func opReturnText(_ script: Data) -> String? {
        let s = [UInt8](script)
        guard s.count >= 2, s[0] == 0x6a else { return nil }
        let start: Int, length: Int
        switch s[1] {
        case 0 ... 75: start = 2; length = Int(s[1])
        case 0x4c where s.count >= 3: start = 3; length = Int(s[2])
        case 0x4d where s.count >= 4: start = 4; length = Int(s[2]) | Int(s[3]) << 8
        default: return nil
        }
        guard start + length == s.count else { return nil }
        return String(data: Data(s[start...]), encoding: .utf8)
    }
}
