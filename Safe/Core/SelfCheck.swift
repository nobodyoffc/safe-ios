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
