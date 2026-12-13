import Foundation
import FCCore

/// Recursive Length Prefix (Ethereum yellow paper, appendix B), strict:
/// one item using the whole input, each length in its shortest form.
enum Rlp {
    indirect enum Item: Equatable {
        case bytes(Data)
        case list([Item])
    }

    enum Failure: Error { case malformed(String) }

    static func encode(_ item: Item) -> Data {
        switch item {
        case .bytes(let b):
            if b.count == 1, b[b.startIndex] < 0x80 { return b }
            return header(0x80, b.count) + b
        case .list(let items):
            let body = items.reduce(Data()) { $0 + encode($1) }
            return header(0xc0, body.count) + body
        }
    }

    private static func header(_ offset: UInt8, _ length: Int) -> Data {
        if length < 56 { return Data([offset + UInt8(length)]) }
        let len = BigBytes.minimal(UInt64(length))
        return Data([offset + 55 + UInt8(len.count)]) + len
    }

    static func decode(_ data: Data) throws -> Item {
        let bytes = [UInt8](data)
        var pos = 0
        let item = try read(bytes, &pos, bytes.count)
        guard pos == bytes.count else { throw Failure.malformed("extra bytes after the RLP item") }
        return item
    }

    private static func read(_ d: [UInt8], _ pos: inout Int, _ end: Int) throws -> Item {
        guard pos < end else { throw Failure.malformed("incomplete") }
        let b = d[pos]
        if b < 0x80 {
            pos += 1
            return .bytes(Data([b]))
        }
        let isList = b >= 0xc0
        let base: UInt8 = isList ? 0xc0 : 0x80
        pos += 1
        var length: Int
        if b - base < 56 {
            length = Int(b - base)
        } else {
            let n = Int(b - base - 55)
            guard n <= 4, pos + n <= end else { throw Failure.malformed("length too long") }
            guard d[pos] != 0 else { throw Failure.malformed("length has a leading zero") }
            var l = 0
            for _ in 0 ..< n {
                l = (l << 8) | Int(d[pos])
                pos += 1
            }
            guard l >= 56, l <= Int(Int32.max) else { throw Failure.malformed("length not minimal") }
            length = l
        }
        guard length >= 0, pos + length <= end else { throw Failure.malformed("incomplete") }
        let itemEnd = pos + length
        if !isList {
            let s = Data(d[pos ..< itemEnd])
            guard !(length == 1 && s[s.startIndex] < 0x80) else { throw Failure.malformed("byte not minimal") }
            pos = itemEnd
            return .bytes(s)
        }
        var items: [Item] = []
        while pos < itemEnd { items.append(try read(d, &pos, itemEnd)) }
        return .list(items)
    }
}

/// Unsigned big-endian integers as bytes, for the few sums ETH needs.
enum BigBytes {
    static func minimal(_ v: UInt64) -> Data {
        var out = Data()
        var x = v
        while x != 0 {
            out.insert(UInt8(x & 0xff), at: 0)
            x >>= 8
        }
        return out
    }

    /// Leading zero bytes removed.
    static func trimmed(_ d: Data) -> Data { Data(d.drop { $0 == 0 }) }

    static func isZero(_ d: Data) -> Bool { d.allSatisfy { $0 == 0 } }

    /// -1, 0 or 1.
    static func compare(_ a: Data, _ b: Data) -> Int {
        let x = [UInt8](trimmed(a)), y = [UInt8](trimmed(b))
        if x.count != y.count { return x.count < y.count ? -1 : 1 }
        for (p, q) in zip(x, y) where p != q { return p < q ? -1 : 1 }
        return 0
    }

    static func multiply(_ a: Data, _ b: Data) -> Data {
        let x = [UInt8](a.reversed()), y = [UInt8](b.reversed())
        var r = [UInt32](repeating: 0, count: x.count + y.count + 1)
        for (i, p) in x.enumerated() {
            var carry: UInt32 = 0
            for (j, q) in y.enumerated() {
                let t = r[i + j] + UInt32(p) * UInt32(q) + carry
                r[i + j] = t & 0xff
                carry = t >> 8
            }
            var k = i + y.count
            while carry > 0 {
                let t = r[k] + carry
                r[k] = t & 0xff
                carry = t >> 8
                k += 1
            }
        }
        return trimmed(Data(r.reversed().map { UInt8($0) }))
    }

    /// Decimal digits of `d`.
    static func decimal(_ d: Data) -> String {
        var n = [UInt8](trimmed(d))
        if n.isEmpty { return "0" }
        var digits: [Character] = []
        while !n.isEmpty {
            var rem = 0
            var next: [UInt8] = []
            for byte in n {
                let cur = rem * 256 + Int(byte)
                let q = cur / 10
                rem = cur % 10
                if !(next.isEmpty && q == 0) { next.append(UInt8(q)) }
            }
            digits.append(Character(String(rem)))
            n = next
        }
        return String(digits.reversed())
    }

    /// `d` divided by 10^decimals, without trailing zeros: "0.0123".
    static func units(_ d: Data, decimals: Int) -> String {
        var s = decimal(d)
        if decimals == 0 { return s }
        if s.count <= decimals { s = String(repeating: "0", count: decimals - s.count + 1) + s }
        let cut = s.index(s.endIndex, offsetBy: -decimals)
        var whole = String(s[..<cut])
        var fraction = String(s[cut...])
        while fraction.hasSuffix("0") { fraction.removeLast() }
        if whole.isEmpty { whole = "0" }
        return fraction.isEmpty ? whole : whole + "." + fraction
    }

    static func uint64(_ d: Data) -> UInt64? {
        let t = trimmed(d)
        guard t.count <= 8 else { return nil }
        return t.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
    }
}

/// An Ethereum mainnet EIP-1559 (type 2) TX as MyCoins sends it:
/// `0x02 || rlp([chainId, nonce, maxPriorityFeePerGas, maxFeePerGas,
/// gasLimit, to, value, data, accessList])`. Everything Safe shows is read
/// from these bytes, and Safe signs their keccak256. Two kinds only: an
/// ETH transfer (no data, value above 0), or USDT/USDC `transfer(address,
/// uint256)` (to the token contract, value 0). Safe for Android's `EthTx`.
struct EthTx {
    static let chain = "ETH"
    static let chainId: UInt64 = 1
    static let type: UInt8 = 0x02

    struct Token: Equatable {
        let symbol: String
        let contract: Data
        let decimals: Int

        static let all = [
            Token(symbol: "USDT", contract: Hex.decodeOrNil("dac17f958d2ee523a2206206994597c13d831ec7")!, decimals: 6),
            Token(symbol: "USDC", contract: Hex.decodeOrNil("a0b86991c6218b36c1d19d4a2e9eb0ce3606eb48")!, decimals: 6),
        ]
    }

    static let transferSelector = Data([0xa9, 0x05, 0x9c, 0xbb])
    static let minGas: UInt64 = 21_000
    static let maxGasEth: UInt64 = 100_000
    static let maxGasToken: UInt64 = 200_000
    /// 0.05 ETH in wei: the most a TX may cost in gas.
    static let maxFeeWei = BigBytes.minimal(50_000_000_000_000_000)

    enum Problem: Error, CustomStringConvertible {
        case malformed, wrongChain, accessList, noRecipient, zeroAmount, unknownCall, gasLimit, badFee, feeTooHigh

        var code: String {
            switch self {
            case .malformed: return "MALFORMED"
            case .wrongChain: return "WRONG_CHAIN"
            case .accessList: return "ACCESS_LIST"
            case .noRecipient: return "NO_RECIPIENT"
            case .zeroAmount: return "ZERO_AMOUNT"
            case .unknownCall: return "UNKNOWN_CALL"
            case .gasLimit: return "GAS_LIMIT"
            case .badFee: return "BAD_FEE"
            case .feeTooHigh: return "FEE_TOO_HIGH"
            }
        }

        var description: String {
            let reason: String
            switch self {
            case .malformed: reason = String(localized: "this isn't an Ethereum EIP-1559 transaction Safe can read")
            case .wrongChain: reason = String(localized: "the transaction is not for Ethereum mainnet (chain ID 1)")
            case .accessList: reason = String(localized: "the transaction has an access list")
            case .noRecipient: reason = String(localized: "the transaction has no valid recipient")
            case .zeroAmount: reason = String(localized: "the amount is 0")
            case .unknownCall: reason = String(localized: "it calls a contract: Safe signs only ETH transfers and USDT or USDC transfers")
            case .gasLimit: reason = String(localized: "the gas limit is outside what Safe signs")
            case .badFee: reason = String(localized: "the gas price is not valid")
            case .feeTooHigh: reason = String(localized: "the network fee can exceed 0.05 ETH, Safe's limit")
            }
            return String(localized: "Can't sign: \(reason)")
        }
    }

    let chainIdBytes: Data
    let nonce: Data
    let maxPriorityFeePerGas: Data
    let maxFeePerGas: Data
    let gasLimit: Data
    /// The address called: the payee of ETH, or the token contract.
    let to: Data
    let value: Data
    let data: Data
    let accessListEmpty: Bool
    let unsigned: Data
    private let items: [Rlp.Item]

    /// Parses the unsigned payload.
    init(unsignedHex: String) throws {
        let b = try Self.fromHex(unsignedHex)
        guard b.count >= 2, b[b.startIndex] == Self.type,
              case .list(let items) = try Rlp.decode(b.dropFirst()), items.count == 9 else { throw Problem.malformed }
        self.items = items
        chainIdBytes = try Self.uint(items[0])
        nonce = try Self.uint(items[1])
        maxPriorityFeePerGas = try Self.uint(items[2])
        maxFeePerGas = try Self.uint(items[3])
        gasLimit = try Self.uint(items[4])
        to = try Self.bytes(items[5])
        value = try Self.uint(items[6])
        data = try Self.bytes(items[7])
        guard case .list(let access) = items[8] else { throw Problem.malformed }
        accessListEmpty = access.isEmpty
        unsigned = b
    }

    /// Nil if Safe signs it.
    func check() -> Problem? {
        guard BigBytes.uint64(chainIdBytes) == Self.chainId else { return .wrongChain }
        guard accessListEmpty else { return .accessList }
        guard to.count == 20 else { return .noRecipient }
        let maxGas: UInt64
        if data.isEmpty {
            if BigBytes.isZero(value) { return .zeroAmount }
            if BigBytes.isZero(to) { return .noRecipient }
            maxGas = Self.maxGasEth
        } else {
            guard token != nil, BigBytes.isZero(value), data.count == 68,
                  data.prefix(4) == Self.transferSelector,
                  BigBytes.isZero(data.subdata(in: data.startIndex + 4 ..< data.startIndex + 16)) else { return .unknownCall }
            if BigBytes.isZero(recipient) { return .noRecipient }
            if BigBytes.isZero(amount) { return .zeroAmount }
            maxGas = Self.maxGasToken
        }
        guard let gas = BigBytes.uint64(gasLimit), gas >= Self.minGas, gas <= maxGas else { return .gasLimit }
        if BigBytes.isZero(maxFeePerGas) || BigBytes.compare(maxPriorityFeePerGas, maxFeePerGas) > 0 { return .badFee }
        if BigBytes.compare(maxFee, Self.maxFeeWei) > 0 { return .feeTooHigh }
        return nil
    }

    /// USDT or USDC for a token transfer.
    var token: Token? { data.isEmpty ? nil : Token.all.first { $0.contract == to } }

    /// Who gets paid: `to` for ETH, the transfer's address for a token.
    var recipient: Data { data.isEmpty ? to : data.subdata(in: data.startIndex + 16 ..< data.startIndex + 36) }

    /// Wei for ETH, the token's smallest unit for a token.
    var amount: Data { data.isEmpty ? value : data.subdata(in: data.startIndex + 36 ..< data.startIndex + 68) }

    /// "0.5 ETH", "12.34 USDT".
    var amountText: String {
        if let token { return BigBytes.units(amount, decimals: token.decimals) + " " + token.symbol }
        return BigBytes.units(value, decimals: 18) + " ETH"
    }

    /// gasLimit × maxFeePerGas, in wei.
    var maxFee: Data { BigBytes.multiply(gasLimit, maxFeePerGas) }

    static func ether(_ wei: Data) -> String { BigBytes.units(wei, decimals: 18) }
    static func gwei(_ wei: Data) -> String { BigBytes.units(wei, decimals: 9) }

    var signingHash: Data { Hash.keccak256(unsigned) }

    /// Signs keccak256 of the unsigned payload: `0x02 || rlp([...9 fields,
    /// yParity, r, s])`. The signature must verify against the key.
    func sign(prikey: Data) throws -> Data {
        let hash = signingHash
        let signed = try Secp256k1.signRecoverable(privateKey: prikey, hash: hash)
        let pubkey = try Secp256k1.publicKey(fromPrivateKey: prikey)
        guard signed.recoveryId == 0 || signed.recoveryId == 1,
              try Secp256k1.verifyCompact(publicKey: pubkey, hash: hash, signature: signed.signature) else {
            throw Problem.malformed
        }
        let r = signed.signature.prefix(32), s = signed.signature.suffix(32)
        let all = items + [
            .bytes(BigBytes.minimal(UInt64(signed.recoveryId))),
            .bytes(BigBytes.trimmed(Data(r))),
            .bytes(BigBytes.trimmed(Data(s))),
        ]
        return Data([Self.type]) + Rlp.encode(.list(all))
    }

    /// The unsigned payload of a signed type-2 TX (its first 9 fields).
    static func unsignedOf(_ signed: Data) throws -> Data {
        guard signed.count >= 2, signed[signed.startIndex] == type,
              case .list(let items) = try Rlp.decode(signed.dropFirst()), items.count == 12 else { throw Problem.malformed }
        return Data([type]) + Rlp.encode(.list(Array(items.prefix(9))))
    }

    /// The TX hash: keccak256 of the signed TX.
    static func txHash(_ signed: Data) -> String { "0x" + Hex.encode(Hash.keccak256(signed)) }

    /// The ETH address of a compressed public key, as 20 bytes.
    static func address(pubkey33: Data) -> Data? {
        guard let text = try? ChainAddresses.eth(pubkey33: pubkey33) else { return nil }
        return Hex.decodeOrNil(String(text.dropFirst(2)).lowercased())
    }

    static func checksum(_ address: Data) -> String { ChainAddresses.eip55("0x" + Hex.encode(address)) }

    /// 20 bytes of "0x…": all lower, all upper, or a correct EIP-55 checksum.
    static func parseAddress(_ text: String?) -> Data? {
        guard var a = text?.trimmingCharacters(in: .whitespaces) else { return nil }
        if a.hasPrefix("0x") || a.hasPrefix("0X") { a = String(a.dropFirst(2)) }
        guard a.count == 40, a.allSatisfy(\.isHexDigit), let bytes = Hex.decodeOrNil(a.lowercased()) else { return nil }
        if a != a.lowercased(), a != a.uppercased(), String(checksum(bytes).dropFirst(2)) != a { return nil }
        return bytes
    }

    private static func fromHex(_ hex: String) throws -> Data {
        var h = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.hasPrefix("0x") || h.hasPrefix("0X") { h = String(h.dropFirst(2)) }
        guard h.count % 2 == 0, !h.isEmpty, let d = Hex.decodeOrNil(h) else { throw Problem.malformed }
        return d
    }

    private static func bytes(_ item: Rlp.Item) throws -> Data {
        guard case .bytes(let b) = item else { throw Problem.malformed }
        return b
    }

    /// A canonical RLP integer: no leading zero byte, at most 32 bytes.
    private static func uint(_ item: Rlp.Item) throws -> Data {
        let b = try bytes(item)
        guard b.count <= 32, b.first != 0 else { throw Problem.malformed }
        return b
    }
}
