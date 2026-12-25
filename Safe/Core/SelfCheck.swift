#if DEBUG
import SwiftUI
import FCCore
import FCDomain

/// Round trips through the app's own formats, run by a UI test
/// (`-selfCheck` on the command line) since the project has no unit-test
/// target: what Safe exports, the shared readers must read back, and what
/// it signs must be a transaction that parses to the same txid.
enum SelfCheck {

    struct Line: Identifiable {
        let id = UUID()
        let name: String
        let problem: String?
    }

    static func run() -> [Line] {
        var lines: [Line] = []
        func check(_ name: String, _ body: () throws -> Void) {
            do {
                try body()
                lines.append(Line(name: name, problem: nil))
            } catch {
                lines.append(Line(name: name, problem: String(describing: error)))
            }
        }
        func expect(_ condition: Bool, _ what: String) throws {
            if !condition { throw Mismatch(what: what) }
        }
        func fid(_ prikey: Data) throws -> String {
            try FchAddress(publicKey: Secp256k1.publicKey(fromPrivateKey: prikey)).fid
        }

        let keys = (0 ..< 3).map { _ in randomBytes(32) }
        let appPassword = Data("app-password".utf8)

        for mode in ExportMode.allCases {
            check("keys export \(mode.rawValue) reads back") {
                let plain = try keys.enumerated().map { index, prikey in
                    Backup.PlainKey(fid: try fid(prikey), label: "k\(index)", savedAt: Date(), prikey: prikey)
                }
                let result = try Backup.exportKeys(plain, mode: mode, appPassword: appPassword)
                try expect((result.randomPassword != nil) == (mode == .randomPassword), "random password presence")
                if let password = result.randomPassword {
                    try expect(!result.text.contains(password), "the random password is not in the export")
                }
                guard let backup = KeyBackup.parse(result.text) else { throw Mismatch(what: "parse") }
                try expect(backup.entries.count == 3, "entry count")
                try expect(backup.needsPassword == (mode != .none), "needsPassword")
                let password = result.randomPassword.map { Data($0.utf8) } ?? appPassword
                for (index, entry) in backup.entries.enumerated() {
                    try expect(try backup.open(entry, password: password) == keys[index], "prikey \(index)")
                    try expect(entry.label == "k\(index)", "label \(index)")
                }
                if mode != .none {
                    try expect((try? backup.open(backup.entries[0], password: Data("wrong".utf8))) == nil, "wrong password refused")
                }
            }
            check("secrets export \(mode.rawValue) reads back") {
                let secrets = [
                    Backup.PlainSecret(id: "a1", title: "Mail", type: "password", memo: "work", content: "p@ss \"quoted\" 密码"),
                    Backup.PlainSecret(id: nil, title: "Note", type: "text", memo: "", content: "line1\nline2 {brace}"),
                ]
                let result = try Backup.exportSecrets(secrets, mode: mode, appPassword: appPassword)
                let scan = Backup.scanSecrets(result.text)
                try expect(scan.needsPassword == (mode != .none), "needsPassword")
                let password = result.randomPassword.map { Data($0.utf8) } ?? appPassword
                let opened = try Backup.openSecrets(scan, password: password)
                try expect(opened.count == 2, "count \(opened.count)")
                try expect(opened[0].content == secrets[0].content && opened[0].id == "a1", "first")
                try expect(opened[1].content == secrets[1].content && opened[1].memo.isEmpty, "second")
                try expect(!result.text.contains("keyName") || mode == .none, "no keyName in a password cipher")
            }
            check("keys QR per item \(mode.rawValue)") {
                let plain = try keys.enumerated().map { index, prikey in
                    Backup.PlainKey(fid: try fid(prikey), label: "钥匙\(index)", savedAt: Date(), prikey: prikey)
                }
                let result = try Backup.exportKeys(plain, mode: mode, appPassword: appPassword)
                let password = result.randomPassword.map { Data($0.utf8) } ?? appPassword
                for density in QrDensity.allCases {
                    let pages = BackupQrPage.pages(result.items, capacity: density.rawValue)
                    try checkPages(pages, result.items, density.rawValue)
                    func keysIn(_ chosen: [BackupQrPage]) throws -> [Data] {
                        guard let backup = KeyBackup.parse(chosen.map(\.text).joined()) else { return [] }
                        return try backup.entries.map { try backup.open($0, password: password) }
                    }
                    try expect(try keysIn(pages) == keys, "\(density): all codes, in order")
                    let lost = result.items.count - 2
                    try expect(try keysIn(pages.filter { $0.item != lost }) == [keys[0], keys[2]],
                               "\(density): a lost key's codes cost only that key")
                    let reversed = Dictionary(grouping: pages, by: \.item).sorted { $0.key > $1.key }.flatMap(\.value)
                    try expect(Set(try keysIn(reversed)) == Set(keys), "\(density): items in reverse order")
                }
            }
            check("secrets QR per item \(mode.rawValue)") {
                let long = String(repeating: "长密码𠀀😀", count: 220)
                let secrets = [
                    Backup.PlainSecret(id: "s1", title: "Short", type: "text", memo: "", content: "short one"),
                    Backup.PlainSecret(id: "s2", title: "长", type: "text", memo: "", content: long),
                    Backup.PlainSecret(id: "s3", title: "Last", type: "text", memo: "", content: "last one"),
                ]
                let result = try Backup.exportSecrets(secrets, mode: mode, appPassword: appPassword)
                try expect(result.unencrypted == (mode == .none), "unencrypted flag")
                let password = result.randomPassword.map { Data($0.utf8) } ?? appPassword
                func contents(_ chosen: [BackupQrPage]) -> [String] {
                    let text = chosen.map(\.text).joined()
                    let scan = Backup.scanSecrets(text)
                    return ((try? Backup.openSecrets(scan, password: password)) ?? []).map(\.content)
                }
                for density in QrDensity.allCases {
                    let pages = BackupQrPage.pages(result.items, capacity: density.rawValue)
                    try checkPages(pages, result.items, density.rawValue)
                    let text = pages.map(\.text).joined()
                    try expect(contents(pages) == secrets.map(\.content), "\(density): all codes")
                    try expect(JsonObjects.declaredItems(text) == 3, "\(density): declared items")
                    let longItem = result.items.count - 2
                    let longPages = pages.filter { $0.item == longItem }
                    try expect(longPages.count > 1, "\(density): the long secret spans codes")
                    var cuts = [0, longPages.count - 1]
                    if mode != .none, longPages.count > 2 { cuts.append(1) }
                    for cut in cuts {
                        let kept = pages.filter { !($0.item == longItem && $0.part == cut) }
                        try expect(contents(kept) == ["short one", "last one"],
                                   "\(density): losing part \(cut + 1) costs only the long secret")
                        // A lost middle part of a cipher can leave valid JSON, which
                        // counts as read until its integrity check fails at import.
                        guard cut != 1 else { continue }
                        let progress = JsonObjects.progress(kept.map(\.text).joined())
                        try expect(progress.items == 2 && progress.declared == 3, "\(density): progress after a lost part")
                    }
                    let upToFirstPart = pages.prefix { !($0.item == longItem && $0.part == 1) }
                    let progress = JsonObjects.progress(upToFirstPart.map(\.text).joined())
                    try expect(progress.partial && progress.items == 1, "\(density): waiting for the next part")
                }
            }
        }

        check("QR file names sort in scan order") {
            let items = (0 ..< 12).map { ExportItem(json: "{\"n\":\"" + String(repeating: "x", count: $0 == 3 ? 900 : 10) + "\"}",
                                                   label: "L\($0)", fileTag: "F\($0)") }
            let pages = BackupQrPage.pages(items, capacity: 400)
            let names = BackupQrPage.fileNames(pages, base: "keys")
            try expect(names == names.sorted(), "sorted")
            try expect(names.first == "keys_01_F0.png" && names.contains("keys_04_F3_p3.png"), "pattern: \(names.prefix(5))")
        }

        /// Size cap, a new code for every item, the header's count, and the
        /// codes joined giving back the export (header count aside).
        func checkPages(_ pages: [BackupQrPage], _ items: [ExportItem], _ capacity: Int) throws {
            try expect(pages.allSatisfy { $0.text.utf8.count <= capacity }, "\(capacity): size cap")
            try expect(Set(pages.map(\.item)) == Set(items.indices), "every item has codes")
            for (index, page) in pages.enumerated() where index > 0 && pages[index - 1].item != page.item {
                try expect(page.part == 0, "an item starts on a new code")
            }
            for (index, item) in items.enumerated() {
                let joined = pages.filter { $0.item == index }.map(\.text).joined()
                try expect(joined == (item.header?.json(qrCodes: pages.count) ?? item.json), "item \(index) rejoins")
            }
        }

        check("single-sig sign") {
            let owner = try fid(keys[0])
            let info = RawTxInfo(
                feeRate: TxFee.defaultFeeRate,
                inputs: [.init(owner: owner, value: 500_000_000, birthTxId: String(repeating: "ab", count: 32), birthIndex: 1)],
                outputs: [.output(to: try fid(keys[1]), amount: 100_000_000)],
                opReturn: "hello"
            )
            let document = try OfflineTx.parse(try OfflineTx.exportJson(info))
            let signed = try OfflineTx.sign(document, prikey: keys[0])
            let parsed = try TxParser.parse(hex: signed.hex)
            try expect(parsed.txidDisplay == signed.txid, "txid after a parse")
            try expect(Hex.encode(parsed.serialized) == signed.hex, "serialization round trip")
            try expect(parsed.outputs.count == 3, "payment, change and OP_RETURN")
            try expect(!parsed.inputs[0].scriptSig.bytes.isEmpty, "the input is signed")
            let born = OfflineTx.bornCashes(of: parsed, owned: [owner])
            try expect(born.count == 1 && born[0].owner == owner, "change comes home")
            try expect(born[0].value == 500_000_000 - 100_000_000 - (try OfflineTx.summarize(signed.info).fee), "change value")
            try expect((try? OfflineTx.sign(document, prikey: keys[1])) != nil, "a document without a sender takes any key")
            var named = document
            named.sender = owner
            try expect((try? OfflineTx.sign(named, prikey: keys[1])) == nil, "the wrong key is refused")
        }

        check("FCH change of 546 is kept, 545 goes to the fee") {
            let owner = try fid(keys[0])
            try expect(TxChain.fch.minOutput == 546, "the FCH minimum")
            // One input, one payment: 185 bytes at 1 sat/byte, 219 with change.
            for (change, outputs) in [(Int64(546), 2), (545, 1)] {
                let info = RawTxInfo(
                    feeRate: TxFee.defaultFeeRate,
                    inputs: [.init(owner: owner, value: 1_000_000, birthTxId: String(repeating: "ab", count: 32), birthIndex: 1)],
                    outputs: [.output(to: try fid(keys[1]), amount: 1_000_000 - 219 - change)]
                )
                let signed = try OfflineTx.sign(try OfflineTx.parse(try OfflineTx.exportJson(info)), prikey: keys[0])
                let parsed = try TxParser.parse(hex: signed.hex)
                try expect(parsed.outputs.count == outputs, "\(change): \(outputs) outputs")
            }
        }

        check("multisig 2-of-3 cosign and build") {
            let pubkeys = try keys.map { Hex.encode(try Secp256k1.publicKey(fromPrivateKey: $0)) }
            let group = try Multisig(pubkeys: pubkeys, m: 2)
            guard let groupFid = group.id else { throw Mismatch(what: "group fid") }
            try expect(groupFid.hasPrefix("3"), "a multisig FID starts with 3")
            let info = RawTxInfo(
                sender: groupFid, feeRate: TxFee.defaultFeeRate,
                inputs: [.init(owner: groupFid, value: 300_000_000, birthTxId: String(repeating: "cd", count: 32),
                               birthIndex: 0, redeemScript: group.redeemScript)],
                outputs: [.output(to: try fid(keys[0]), amount: 50_000_000)],
                changeTo: groupFid, senderMultisig: group
            )
            let json = try OfflineTx.exportJson(info)
            try expect(json.contains("senderMultisig"), "the export names the group for Safe on Android")
            // As Android writes it: the group beside the inputs, not on them.
            var bare = info
            bare.inputs = bare.inputs?.map { var slot = $0; slot.redeemScript = nil; return slot }
            var fields = JsonObjects.fields(try bare.exportJson()) ?? [:]
            fields["senderMultisig"] = ["redeemScript": group.redeemScript ?? ""]
            let androidJson = String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self)
            try expect(OfflineTx.isMultisig(try OfflineTx.parse(androidJson)), "an Android document is recognised")

            let document = try OfflineTx.parse(json)
            let first = try OfflineTx.cosign(document, prikey: keys[2])
            try expect((try? OfflineTx.cosign(first, prikey: keys[2])) == nil, "signing twice is refused")
            try expect((try? OfflineTx.assemble([first])) == nil, "one signature is not enough")
            let second = try OfflineTx.cosign(document, prikey: keys[0])
            let built = try OfflineTx.assemble([
                try OfflineTx.parse(try OfflineTx.exportJson(first)),
                try OfflineTx.parse(try OfflineTx.exportJson(second)),
            ])
            let born = OfflineTx.bornCashes(of: built.transaction, owned: [groupFid], multisigs: [group])
            try expect(born.count == 1 && born[0].redeemScript == group.redeemScript, "change returns to the group, spendable")
            let outsider = randomBytes(32)
            try expect((try? OfflineTx.cosign(document, prikey: outsider)) == nil, "a non-member is refused")
        }

        check("multisig export and import") {
            let pubkeys = try keys.map { Hex.encode(try Secp256k1.publicKey(fromPrivateKey: $0)) }
            var group = try Multisig(pubkeys: pubkeys, m: 2)
            group.label = "Family"
            let back = try Backup.importMultisigs(Backup.exportMultisigs([group]))
            try expect(back.count == 1 && back[0].id == group.id && back[0].label == "Family", "group")
            let fromScript = try Backup.importMultisigs(group.redeemScript ?? "")
            try expect(fromScript.first?.id == group.id, "from the redeem script")
        }

        check("TOTP") {
            // RFC 6238's SHA-1 vector: the seed "12345678901234567890" at T = 59.
            let seed = try TotpCodec.decode("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ")
            try expect(Totp.generate(secret: seed, unixTime: 59, digits: 8) == "94287082", "RFC 6238")
            let parsed = try TotpCodec.parse("otpauth://totp/Example:alice@example.com?secret=jbsw y3dp ehpk 3pxp&issuer=Example")
            try expect(parsed == [.init(label: "Example: alice@example.com", seed: "JBSWY3DPEHPK3PXP")], "otpauth \(parsed)")
            try expect(try TotpCodec.parse(TotpCodec.otpauth(parsed[0])) == parsed, "otpauth round trip")
            try expect(try TotpCodec.parse(TotpCodec.json(parsed)) == parsed, "JSON round trip")
            try expect((try? TotpCodec.parse("not base32 !")) == nil, "a bad seed is refused")
        }

        check("amounts") {
            try expect(Fch.sats(from: "1.5") == 150_000_000, "1.5")
            try expect(Fch.sats(from: "0.00000001") == 1, "one satoshi")
            try expect(Fch.sats(from: ".5") == 50_000_000, ".5")
            try expect(Fch.sats(from: "1.123456789") == nil, "nine decimals")
            try expect(Fch.sats(from: "-1") == nil && Fch.sats(from: "1e3") == nil && Fch.sats(from: ".") == nil, "not numbers")
            try expect(Fch.text(150_000_000) == "1.5" && Fch.text(1) == "0.00000001" && Fch.text(0) == "0", "text")
        }

        check("cash import") {
            let json = """
            [{"owner":"\(try fid(keys[0]))","value":1000,"birthTxId":"\(String(repeating: "11", count: 32))","birthIndex":2,"valid":true},
             {"note":"not a cash"}]
            """
            let cashes = ImportCashSheet.parse(json)
            try expect(cashes.count == 1 && cashes[0].value == 1000 && cashes[0].birthIndex == 2, "array")
        }

        // Other chains: every request Safe for Android signed or refused
        // must come out the same here, byte for byte.
        let vectorKey = Data(repeating: 0x11, count: 32)
        let vectors = (try? JSONSerialization.jsonObject(with: Data(ChainVectors.json.utf8))) as? [[String: Any]] ?? []
        check("chain vectors load") { try expect(vectors.count >= 30, "vector count \(vectors.count)") }
        for vector in vectors {
            let name = vector["name"] as? String ?? "?"
            check("chain \(name)") {
                let wantProblem = vector["problem"] as? String
                if let request = vector["json"] as? String {
                    try expect(ChainRequest.otherChain(in: request) != nil, "read as another chain")
                    let parsed = try ChainRequest.parse(request)
                    try expect(parsed.problem()?.code == wantProblem, "problem \(String(describing: parsed.problem()?.code))")
                    guard wantProblem == nil else { return }
                    try expect(parsed.fee() == (vector["fee"] as? NSNumber)?.int64Value, "fee \(parsed.fee())")
                    let unsigned = Hex.encode(try parsed.buildUnsigned().serialize(withWitness: false))
                    try expect(unsigned == vector["unsigned"] as? String, "unsigned TX")
                    let signed = Hex.encode(try parsed.sign(prikey: vectorKey))
                    try expect(signed == vector["signed"] as? String, "signed TX")
                } else if let unsignedHex = vector["unsignedTx"] as? String {
                    let tx: EthTx
                    do {
                        tx = try EthTx(unsignedHex: unsignedHex)
                    } catch {
                        try expect(wantProblem == "MALFORMED", "parse")
                        return
                    }
                    try expect(tx.check()?.code == wantProblem, "problem \(String(describing: tx.check()?.code))")
                    guard wantProblem == nil else { return }
                    let signed = try tx.sign(prikey: vectorKey)
                    try expect(Hex.encode(signed) == vector["signed"] as? String, "signed TX")
                    try expect(try EthTx.unsignedOf(signed) == tx.unsigned, "unsigned of signed")
                    try expect(tx.amountText == vector["amountText"] as? String, "amount \(tx.amountText)")
                    try expect(EthTx.ether(tx.maxFee) == vector["maxFee"] as? String, "max fee \(EthTx.ether(tx.maxFee))")
                    try expect(EthTx.txHash(signed) == vector["txHash"] as? String, "TX hash")
                }
            }
        }

        check("chain addresses") {
            let pubkey = try Secp256k1.publicKey(fromPrivateKey: vectorKey)
            let hash = Hash.hash160(pubkey)
            try expect(TxChain.bch.address(hash160: hash) == "bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks", "BCH")
            try expect(TxChain.btc.address(hash160: hash) == "bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5", "BTC")
            try expect(TxChain.doge.address(hash160: hash) == "DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh", "DOGE")
            try expect(TxChain.bch.keyHash160("qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks") == hash, "CashAddr without prefix")
            try expect(TxChain.bch.keyHash160("bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfkt") == nil, "CashAddr checksum")
            try expect(TxChain.btc.keyHash160("BC1QL3E9PGS3MMWUWRH95FECME0S0QTN2880LSVSD5") == hash, "bech32 upper case")
            try expect(TxChain.btc.keyHash160("bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd6") == nil, "bech32 checksum")
            try expect(BtcAddress.outputScript("bc1p5d7rjq7g6rdk2yhzks9smlaqtedr4dekq08ge8ztwac72sfr9rusxg3297") == nil, "taproot refused")
            try expect(TxChain.btc.anyKeyHash160("1Q1pE5vPGEEMqRcVRMbtBK842Y6Pzo6nK9") == hash, "classic 1…")
            try expect(EthTx.address(pubkey33: pubkey).map(EthTx.checksum) == "0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A", "ETH")
            try expect(EthTx.parseAddress("0x19e7e376e7c213b7e7e7e46cc70a5dd086daff2a") != nil, "ETH lower case")
            try expect(EthTx.parseAddress("0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2a") == nil, "ETH bad checksum")
        }

        check("request in several codes") {
            guard let request = vectors.first(where: { $0["name"] as? String == "doge-mycoins" })?["json"] as? String else {
                throw Mismatch(what: "no request")
            }
            // Cut in 300-byte codes, as MyCoins and Safe show them; a cut
            // may fall on a space, which joining must keep.
            let spaced = request.replacingOccurrences(of: "\"feeRate\"", with: " \"feeRate\"")
            var box = ""
            var rest = Substring(spaced)
            var codes = 0
            while !rest.isEmpty {
                let part = rest.prefix(300)
                rest = rest.dropFirst(part.count)
                box = JsonObjects.appendPart(box, String(part))
                codes += 1
                try expect(JsonObjects.isUnfinishedJson(box) == !rest.isEmpty, "unfinished until the last code")
            }
            try expect(codes > 1 && box == spaced, "joined")
            try expect(JsonObjects.appendPart(box, "{\"x\":1}") == "{\"x\":1}", "a finished request is replaced")
        }

        return lines
    }

    struct Mismatch: Error, CustomStringConvertible {
        let what: String
        var description: String { "mismatch: \(what)" }
    }
}

struct SelfCheckView: View {
    @State private var lines: [SelfCheck.Line]?

    var body: some View {
        List {
            if let lines {
                let failed = lines.filter { $0.problem != nil }.count
                Text(failed == 0 ? "SELF-CHECK PASSED" : "SELF-CHECK FAILED \(failed)")
                    .font(.headline)
                    .accessibilityIdentifier("selfcheck.verdict")
                ForEach(lines) { line in
                    VStack(alignment: .leading) {
                        Label(line.name, systemImage: line.problem == nil ? "checkmark.circle" : "xmark.octagon")
                            .foregroundStyle(line.problem == nil ? Color.green : Color.red)
                        if let problem = line.problem {
                            Text(problem).font(.caption).accessibilityIdentifier("selfcheck.problem")
                        }
                    }
                }
            } else {
                ProgressView()
            }
        }
        .task {
            lines = await Task.detached { SelfCheck.run() }.value
        }
    }
}
#endif
