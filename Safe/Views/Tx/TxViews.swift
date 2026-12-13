import SwiftUI
import FCCore
import FCDomain
import FCUI

/// TX: what Safe can do with a transaction. Android opens Create TX from
/// this tile and reaches the rest through its menus; a phone screen has
/// room to list them.
struct TxHubView: View {
    let session: SafeSession

    var body: some View {
        PaneScroll {
            NavigationLink(value: Route.createTx) {
                HubRow(title: "Create TX", detail: "Choose cashes and who to pay, then sign or export.", systemImage: "square.and.pencil")
            }
            .accessibilityIdentifier("tx.create")
            NavigationLink(value: Route.signTx("")) {
                HubRow(title: "Sign TX", detail: "Sign a transaction an online wallet prepared.", systemImage: "signature")
            }
            .accessibilityIdentifier("tx.sign")
            NavigationLink(value: Route.createMultisigTx) {
                HubRow(title: "Create multisig TX", detail: "Spend from a multisig FID; each member then signs.", systemImage: "person.3")
            }
            .accessibilityIdentifier("tx.createMultisig")
            NavigationLink(value: Route.buildMultisigTx) {
                HubRow(title: "Build multisig TX", detail: "Combine the members' signatures into one transaction.", systemImage: "square.stack.3d.up")
            }
            .accessibilityIdentifier("tx.build")
            NavigationLink(value: Route.pendingTxs) {
                HubRow(title: "Pending TX", detail: "Signed transactions waiting for you to confirm they reached the chain.", systemImage: "clock.arrow.circlepath")
            }
            .accessibilityIdentifier("tx.pending")
        }
        .buttonStyle(.plain)
        .navigationTitle("TX")
        .bottomBar()
    }
}

// MARK: - the summary every TX screen shows

/// What a document will do, in the words a signer checks: who pays, who
/// is paid, what is left and what it costs.
struct TxSummaryCard: View {
    let session: SafeSession
    let info: RawTxInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch Result(catching: { try OfflineTx.summarize(info) }) {
            case .success(let summary):
                line("Sender", fid: info.sender)
                Text("Spending \(Fch.text(summary.totalIn)) FCH from \(String(info.inputs?.count ?? 0)) cashes")
                    .font(.callout)
                Divider()
                ForEach(Array((info.outputs ?? []).enumerated()), id: \.offset) { _, output in
                    payment(output)
                }
                if summary.change > 0 {
                    HStack {
                        Text("Change").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Fch.text(summary.change)) FCH").font(.callout.monospacedDigit())
                    }
                }
                HStack {
                    Text("Fee").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Fch.text(summary.fee)) FCH").font(.callout.monospacedDigit())
                }
                if !summary.built.opReturn.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("OP_RETURN").font(.caption).foregroundStyle(.secondary)
                        Text(String(data: summary.built.opReturn, encoding: .utf8) ?? Hex.encode(summary.built.opReturn))
                            .font(.system(.footnote, design: .monospaced))
                            .lineLimit(6)
                    }
                }
            case .failure(let error):
                Label(String(describing: error), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("tx.summary")
    }

    private func line(_ title: LocalizedStringKey, fid: String?) -> some View {
        HStack {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Spacer()
            Text(name(fid)).font(.system(.callout, design: .monospaced)).lineLimit(1)
        }
    }

    private func payment(_ output: RawTxInfo.Slot) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Pay \(name(output.owner))").font(.callout).lineLimit(1)
                if let lockTime = output.lockTime, lockTime > 0 {
                    Text("Locked until \(String(lockTime))").font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            Text("\(Fch.text(output.value ?? 0)) FCH").font(.callout.monospacedDigit().weight(.medium))
        }
    }

    private func name(_ fid: String?) -> String {
        guard let fid, !fid.isEmpty else { return String(localized: "(unknown)") }
        let short = fid.elidingMiddle(head: 8, tail: 6)
        if let label = session.label(for: fid) { return "\(label) (\(short))" }
        return short
    }
}

// MARK: - create

/// Compose a transaction from cashes and payments. With `multisig`, the
/// sender is one of the vault's multisig groups and the result is a
/// document for its members to sign.
struct CreateTxView: View {
    let session: SafeSession
    let multisig: Bool
    @Binding var path: [Route]

    @State private var sender = ""
    @State private var inputs: [Cash] = []
    @State private var outputs: [RawTxInfo.Slot] = []
    @State private var feeRate = "0.00001"
    @State private var opReturn = ""
    @State private var json = ""
    @State private var sheet: Sheet?
    @State private var notice: Notice?

    private enum Sheet: String, Identifiable {
        case cash, input, output, sender, importTx
        var id: String { rawValue }
    }

    private var group: Multisig? { multisig ? session.multisig(fid: sender) : nil }

    private var info: RawTxInfo {
        let from = sender.isEmpty ? inputs.first?.owner : sender
        let slots = inputs.map { cash -> RawTxInfo.Slot in
            var slot = RawTxInfo.Slot.input(from: cash)
            if (slot.redeemScript ?? "").isEmpty, let group { slot.redeemScript = group.redeemScript }
            return slot
        }
        let rate = Double(feeRate.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil }
        return RawTxInfo(
            sender: from, feeRate: rate ?? TxFee.defaultFeeRate,
            inputs: slots, outputs: outputs,
            opReturn: opReturn.isEmpty ? nil : opReturn,
            changeTo: from, senderMultisig: group
        )
    }

    var body: some View {
        PaneScroll {
            senderBlock
            sectionHeader("Inputs", add: nil) {
                Menu {
                    Button("From My Cash…") { sheet = .cash }
                    Button("Type manually") { sheet = .input }
                } label: {
                    Label("Add input", systemImage: "plus.circle.fill").labelStyle(.iconOnly).font(.title3)
                }
                .accessibilityIdentifier("tx.addInput")
            }
            ForEach(inputs, id: \.cashId) { cash in
                HStack {
                    CashLine(cash: cash, ownerLabel: session.label(for: cash.owner))
                    IconButton("minus.circle", "Remove") { inputs.removeAll { $0.cashId == cash.cashId } }
                        .foregroundStyle(.red)
                }
            }
            sectionHeader("Outputs", add: nil) {
                Button { sheet = .output } label: {
                    Label("Add output", systemImage: "plus.circle.fill").labelStyle(.iconOnly).font(.title3)
                }
                .accessibilityIdentifier("tx.addOutput")
            }
            ForEach(Array(outputs.enumerated()), id: \.offset) { index, output in
                HStack {
                    FidLine(fid: output.owner ?? "", label: session.label(for: output.owner ?? ""),
                            note: (output.lockTime ?? 0) > 0 ? String(localized: "Locked until \(String(output.lockTime ?? 0))") : nil,
                            avatar: 32)
                    Text("\(Fch.text(output.value ?? 0)) FCH").font(.callout.monospacedDigit())
                    IconButton("minus.circle", "Remove") { outputs.remove(at: index) }
                        .foregroundStyle(.red)
                }
            }
            if outputs.isEmpty, !inputs.isEmpty {
                Text("No outputs: everything but the fee goes back to the sender as one cash.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            PlainField(label: String(localized: "Fee rate (FCH/KB)"), text: $feeRate, keyboard: .decimalPad)
            InputBox(label: String(localized: "OP_RETURN / carving (optional)"),
                     prompt: String(localized: "Arbitrary text to embed on-chain"), text: $opReturn, maxLines: 5, monospaced: false)
            if !inputs.isEmpty {
                TxSummaryCard(session: session, info: info)
            }
            NoticeLine(notice: notice)
            OutputBox(label: String(localized: "Unsigned tx JSON"), text: json, fileName: "unsigned-tx.json")
        }
        .navigationTitle(multisig ? "Create multisig TX" : "Create TX")
        .bottomBar {
            Button { clear() } label: { Label("Clear", systemImage: "xmark.circle") }
            Button { sheet = .importTx } label: { Label("Import", systemImage: "square.and.arrow.down") }
                .accessibilityIdentifier("tx.import")
            Button { export() } label: { Label("Unsigned tx JSON", systemImage: "doc.text") }
                .disabled(inputs.isEmpty)
                .accessibilityIdentifier("tx.json")
            Button { sign() } label: { Label("Sign", systemImage: "signature") }
                .disabled(inputs.isEmpty)
                .accessibilityIdentifier("tx.toSign")
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .cash:
                CashPickerSheet(session: session, owner: sender.isEmpty ? nil : sender,
                                excluding: Set(inputs.compactMap(\.cashId))) { add($0) }
            case .input:
                AddCashSheet(session: session, fixedOwner: sender.isEmpty ? nil : sender) { add([$0]) }
            case .output:
                AddOutputSheet(session: session) { outputs.append($0); json = "" }
            case .sender:
                KeyPickerSheet(session: session, signingOnly: false, title: "Choose the sender") { sender = $0.fid }
            case .importTx:
                ImportTxSheet { importTx($0) }
            }
        }
        .onChange(of: sender) { _, new in
            // Cashes of another owner cannot be spent by this sender.
            if !new.isEmpty { inputs.removeAll { $0.owner != new } }
            json = ""
        }
    }

    @ViewBuilder
    private var senderBlock: some View {
        if multisig {
            VStack(alignment: .leading, spacing: 6) {
                Text("Sender multisig").font(.caption).foregroundStyle(.secondary)
                if session.multisigs.isEmpty {
                    Text("No multisig yet. Create or import one in Multisig first.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Menu {
                        ForEach(session.multisigs, id: \.id) { group in
                            // The menu shows a second Text as the
                            // item's subtitle: the FID under the label.
                            Button {
                                sender = group.id ?? ""
                            } label: {
                                Text("\(group.displayLabel) · \(String(group.m ?? 0))/\(String(group.n ?? 0))")
                                Text(verbatim: group.id ?? "")
                            }
                        }
                    } label: {
                        HStack {
                            if let group {
                                FidLine(fid: sender, label: group.displayLabel,
                                        note: "\(String(group.m ?? 0)) / \(String(group.n ?? 0))")
                            } else {
                                Text("Choose a multisig").foregroundStyle(Color.accentColor)
                                Spacer()
                            }
                            Image(systemName: "chevron.up.chevron.down").foregroundStyle(.secondary)
                        }
                        .padding(10)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .accessibilityIdentifier("tx.group")
                }
            }
        } else {
            InputBox(label: String(localized: "Sender FID (auto-filled from the first input's owner)"), text: $sender, maxLines: 2) {
                IconButton("person.crop.circle", "Choose the sender") { sheet = .sender }
            }
        }
    }

    private func sectionHeader<Trailing: View>(
        _ title: LocalizedStringKey, add: String?, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            trailing()
        }
        .padding(.top, 4)
    }

    private func add(_ cashes: [Cash]) {
        for cash in cashes where !inputs.contains(where: { $0.cashId == cash.cashId }) {
            inputs.append(cash)
        }
        if sender.isEmpty, !multisig, let first = inputs.first { sender = first.owner }
        json = ""
    }

    /// Android's Import: a request for another chain goes straight to
    /// Sign TX and its review; an FCH TX fills this form to check, change
    /// and sign.
    private func importTx(_ text: String) {
        if ChainRequest.otherChain(in: text) != nil {
            path.append(.signTx(text))
            return
        }
        do {
            let imported = try OfflineTx.parse(text)
            clear()
            inputs = (imported.inputs ?? []).compactMap { slot in
                guard let owner = slot.owner, let txid = slot.birthTxId, let index = slot.birthIndex else { return nil }
                return Cash(
                    owner: owner, value: slot.value ?? 0,
                    birthTxId: txid, birthIndex: index,
                    redeemScript: slot.redeemScript, lockTime: slot.lockTime,
                    cd: slot.cd, valid: true, localState: .unknown
                )
            }
            outputs = imported.outputs ?? []
            if let rate = imported.feeRate, rate > 0 { feeRate = Fch.text(Int64((rate * 100_000_000).rounded())) }
            opReturn = imported.opReturn ?? ""
            sender = imported.sender ?? inputs.first?.owner ?? ""
            if inputs.count != (imported.inputs ?? []).count {
                notice = .error(String(localized: "Some inputs lack their owner, TX ID or index and were left out."))
            } else {
                notice = .info(String(localized: "Imported. Check it, then sign."))
            }
        } catch {
            notice = .error(error)
        }
    }

    private func clear() {
        sender = ""
        inputs = []
        outputs = []
        opReturn = ""
        feeRate = "0.00001"
        json = ""
        notice = nil
    }

    private func checked() -> RawTxInfo? {
        notice = nil
        if multisig, group == nil {
            notice = .error(String(localized: "Pick a multisig group first"))
            return nil
        }
        let document = info
        do {
            _ = try OfflineTx.summarize(document)
            return document
        } catch {
            notice = .error(error)
            return nil
        }
    }

    private func export() {
        guard let document = checked() else { return }
        do { json = try OfflineTx.exportJson(document) } catch { notice = .error(error) }
    }

    private func sign() {
        guard let document = checked(), let text = try? OfflineTx.exportJson(document) else { return }
        path.append(.signTx(text))
    }
}

/// Paste or scan a TX to import, in one code or several: Android's
/// `ImportTxInfoActivity`.
struct ImportTxSheet: View {
    let onImport: (String) -> Void
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PaneScroll {
                InputBox(label: String(localized: "Unsigned tx JSON"),
                         prompt: String(localized: "Paste or scan the TX from MyCoins or another wallet"),
                         text: $text, maxLines: 10, appendJsonParts: true)
                if JsonObjects.isUnfinishedJson(text) {
                    Label("Part added. Scan the next code.", systemImage: "qrcode.viewfinder")
                        .font(.callout)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .navigationTitle("Import TX")
            .navigationBarTitleDisplayMode(.inline)
            .bottomBar {
                Button { dismiss() } label: { Label("Cancel", systemImage: "xmark") }
                Button {
                    let json = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    dismiss()
                    onImport(json)
                } label: { Label("Import", systemImage: "checkmark") }
                    .disabled(JsonObjects.fields(text.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
                    .accessibilityIdentifier("import.tx.run")
            }
        }
    }
}

/// One payment: who, how much, and optionally not before when.
struct AddOutputSheet: View {
    let session: SafeSession
    let onAdd: (RawTxInfo.Slot) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var fid = ""
    @State private var amount = ""
    @State private var lockTime = ""
    @State private var picking = false
    @State private var notice: Notice?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Add output").font(.title3.bold())
                InputBox(label: String(localized: "Recipient FID"), text: $fid, maxLines: 2) {
                    IconButton("person.crop.circle", "Choose a FID") { picking = true }
                }
                PlainField(label: String(localized: "Amount (FCH)"), text: $amount, keyboard: .decimalPad)
                PlainField(label: String(localized: "Lock until (optional): block height or Unix time"), text: $lockTime, keyboard: .numberPad)
                Text("A locked payment cannot be spent before that height or time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                NoticeLine(notice: notice)
            }
            .padding(16)
        }
        .sheetFrame(width: 480, height: 480)
        .bottomBar {
            Button { add() } label: { Label("Add", systemImage: "checkmark") }
                .accessibilityIdentifier("output.save")
        }
        .sheet(isPresented: $picking) {
            FidPickerSheet(session: session) { fid = $0 }
        }
    }

    private func add() {
        let to = fid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (try? FchAddress(fid: to, expectedVersionByte: nil)) != nil else {
            notice = .error(String(localized: "Recipient is not a valid FID"))
            return
        }
        guard let sats = Fch.sats(from: amount), sats >= TxFee.dustSatoshi else {
            notice = .error(String(localized: "Amount must be at least \(Fch.text(TxFee.dustSatoshi)) FCH"))
            return
        }
        let lockText = lockTime.trimmingCharacters(in: .whitespaces)
        if lockText.isEmpty {
            onAdd(.output(to: to, amount: sats))
        } else {
            guard let lock = Int64(lockText), lock > 0, lock <= Int64(UInt32.max) else {
                notice = .error(String(localized: "Lock time must be a block height or a Unix time"))
                return
            }
            do {
                onAdd(try .lockedOutput(to: to, amount: sats, lockTime: lock, multisig: session.multisig(fid: to)))
            } catch {
                notice = .error(error)
                return
            }
        }
        dismiss()
    }
}

// MARK: - sign

/// Sign a transaction document. A single-sig document comes out as the
/// transaction in hex, ready to broadcast; a multisig one comes out as the
/// document with this member's signatures added, and as the transaction
/// once enough members have signed.
struct SignTxView: View {
    let session: SafeSession
    let initial: String

    @State private var json = ""
    @State private var info: RawTxInfo?
    @State private var parseError: String?
    @State private var keyFid: String?
    @State private var picking = false
    @State private var gate = false
    @State private var signed: OfflineTx.Signed?
    @State private var cosigned = ""
    @State private var notice: Notice?
    /// A BCH, BTC, DOGE, ETH, USDT or USDC request, signed by the sender's key.
    @State private var chainReview: ChainReview?
    @State private var chainSigned: ChainReview.Signed?

    private var status: MultisigCosign.Status? { info.flatMap { try? MultisigCosign.status($0) } }

    private var canSign: Bool {
        if chainReview != nil { return chainSigned == nil }
        return info != nil && key?.hasPrivkey == true && signed == nil
    }

    private var key: KeyInfo? { keyFid.flatMap { session.key(fid: $0) } }

    var body: some View {
        PaneScroll {
            InputBox(label: String(localized: "Unsigned tx JSON"),
                     prompt: String(localized: "Paste or scan the transaction to sign"), text: $json, maxLines: 8,
                     appendJsonParts: true)
            if JsonObjects.isUnfinishedJson(json) {
                Label("Part added. Scan the next code.", systemImage: "qrcode.viewfinder")
                    .font(.callout)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("tx.nextPart")
            } else if let parseError {
                Text(parseError).font(.callout).foregroundStyle(.red)
            }
            if let chainReview {
                ChainReviewCard(session: session, review: chainReview)
            }
            if let info {
                TxSummaryCard(session: session, info: info)
                if let status { membersBlock(status) }
                signerBlock
            }
            NoticeLine(notice: notice)
            OutputBox(label: String(localized: "Signed multisig tx (forward to the next signer, or build)"),
                      text: cosigned, fileName: "multisig-tx.json")
            if let signed {
                OutputBox(label: String(localized: "Signed tx (hex — broadcast this)"), text: signed.hex, fileName: "signed-tx.txt")
                ToolResultTable(rows: [("TxID", signed.txid)])
            }
            if let chainSigned {
                OutputBox(label: String(localized: "Signed tx (hex — broadcast this)"), text: chainSigned.hex, fileName: "signed-tx.txt")
                ToolResultTable(rows: [("TxID", chainSigned.txid)])
            }
        }
        .navigationTitle("Sign TX")
        .bottomBar {
            Button {
                json = ""; cosigned = ""; signed = nil; notice = nil; chainSigned = nil
            } label: { Label("Clear", systemImage: "xmark.circle") }
            if let signed {
                Button { savePending(signed) } label: { Label("Save to Pending TX", systemImage: "tray.and.arrow.down") }
                    .accessibilityIdentifier("tx.savePending")
            }
            if status?.isComplete == true, signed == nil {
                Button { build() } label: { Label("Build", systemImage: "square.stack.3d.up") }
                    .accessibilityIdentifier("tx.buildNow")
            }
            Button { gate = true } label: { Label("Sign", systemImage: "signature") }
                .disabled(!canSign)
                .accessibilityIdentifier("tx.signNow")
        }
        .onAppear { if json.isEmpty, !initial.isEmpty { json = initial } }
        .onChange(of: json) { _, new in parse(new) }
        .sheet(isPresented: $picking) {
            KeyPickerSheet(session: session, title: "Choose the signing key") { keyFid = $0.fid }
        }
        .sheet(isPresented: $gate) {
            PasswordGateSheet(session: session, reason: "Enter your password to sign this transaction.") { sign() }
        }
    }

    private func membersBlock(_ status: MultisigCosign.Status) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Multisig \(String(status.group.m))-of-\(String(status.group.n)) · \(String(status.signed.count)) signed")
                .font(.headline)
            ForEach(status.group.fids, id: \.self) { fid in
                HStack {
                    Image(systemName: status.signed.contains(fid) ? "checkmark.seal.fill" : "circle.dashed")
                        .foregroundStyle(status.signed.contains(fid) ? Color.green : Color.secondary)
                    Text(session.label(for: fid) ?? fid.elidingMiddle(head: 8, tail: 6))
                        .font(.callout)
                    if session.key(fid: fid)?.hasPrivkey == true {
                        Text("mine").font(.caption).foregroundStyle(Color.accentColor)
                    }
                    Spacer()
                }
            }
        }
    }

    private var signerBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Signing key").font(.caption).foregroundStyle(.secondary)
            Button { picking = true } label: {
                HStack {
                    if let key {
                        FidLine(fid: key.fid, label: key.label)
                    } else {
                        Text("Choose the signing key").foregroundStyle(Color.accentColor)
                        Spacer()
                    }
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(.secondary)
                }
                .padding(10)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tx.pickKey")
        }
    }

    private func parse(_ text: String) {
        signed = nil
        cosigned = ""
        notice = nil
        chainReview = nil
        chainSigned = nil
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            info = nil
            parseError = nil
            return
        }
        // Another chain's request never reaches the FCH path, which would
        // read it as an FCH spend.
        if ChainRequest.otherChain(in: text) != nil {
            info = nil
            do {
                chainReview = try ChainSigning.review(json: text, session: session)
                parseError = nil
            } catch {
                parseError = String(describing: error)
            }
            return
        }
        do {
            let parsed = try OfflineTx.parse(text)
            info = parsed
            parseError = nil
            // The obvious signer: the sender's own key, or the first
            // member of the group held here that has not signed yet.
            if let status = try? MultisigCosign.status(parsed) {
                keyFid = status.unsigned.first { session.key(fid: $0)?.hasPrivkey == true }
            } else if let sender = parsed.sender, session.key(fid: sender)?.hasPrivkey == true {
                keyFid = sender
            }
        } catch {
            info = nil
            parseError = String(describing: error)
        }
    }

    private func sign() {
        notice = nil
        if let chainReview {
            do {
                var prikey = try session.prikey(of: chainReview.key)
                defer { prikey.resetBytes(in: 0 ..< prikey.count) }
                chainSigned = try chainReview.sign(prikey: prikey)
                notice = .info(String(localized: "Signed. You can broadcast it."))
            } catch {
                notice = .error(error)
            }
            return
        }
        guard let info, let key else { return }
        do {
            var prikey = try session.prikey(of: key)
            defer { prikey.resetBytes(in: 0 ..< prikey.count) }
            if OfflineTx.isMultisig(info) {
                let updated = try OfflineTx.cosign(info, prikey: prikey)
                self.info = updated
                cosigned = try OfflineTx.exportJson(updated)
                let left = (try? MultisigCosign.status(updated))?.remaining ?? 0
                notice = .info(left == 0
                    ? String(localized: "Signed. Enough members have signed: build the transaction.")
                    : String(localized: "Signed. \(String(left)) more signatures are needed."))
                keyFid = nil
            } else {
                signed = try OfflineTx.sign(info, prikey: prikey)
            }
        } catch {
            notice = .error(error)
        }
    }

    private func build() {
        guard let info else { return }
        do {
            signed = try OfflineTx.assemble([info])
        } catch {
            notice = .error(error)
        }
    }

    private func savePending(_ signed: OfflineTx.Signed) {
        do {
            try session.savePending(PendingTx.make(signed, multisig: OfflineTx.isMultisig(signed.info)))
            notice = .info(String(localized: "Saved to Pending TX (txid \(String(signed.txid.prefix(8)))…)"))
        } catch {
            notice = .error(error)
        }
    }
}

extension PendingTx {
    static func make(_ signed: OfflineTx.Signed, multisig: Bool) throws -> PendingTx {
        PendingTx(
            id: signed.txid, createdAt: Date(), multisig: multisig,
            rawJson: try signed.info.exportJson(), signedHex: signed.hex,
            sender: signed.info.sender ?? "",
            inputCount: signed.transaction.inputs.count,
            outputCount: signed.transaction.outputs.count,
            totalOut: signed.transaction.outputs.reduce(Int64(0)) { $0 + Int64(clamping: $1.value) }
        )
    }
}

// MARK: - build

/// Combine documents the members signed separately into one transaction.
struct BuildMultisigTxView: View {
    let session: SafeSession

    @State private var documents = ["", ""]
    @State private var signed: OfflineTx.Signed?
    @State private var notice: Notice?

    var body: some View {
        PaneScroll {
            Text("Paste each signer's signed JSON below, then press Build. Each must be for the same transaction and the same multisig.")
                .font(.callout)
                .foregroundStyle(.secondary)
            ForEach(documents.indices, id: \.self) { index in
                InputBox(label: String(localized: "Signed JSON #\(String(index + 1))"), text: $documents[index], maxLines: 5) {
                    if documents.count > 1 {
                        IconButton("minus.circle", "Remove") { documents.remove(at: index) }
                            .foregroundStyle(.red)
                    }
                }
            }
            Button { documents.append("") } label: { Label("Add signer", systemImage: "plus.circle") }
            NoticeLine(notice: notice)
            if let signed {
                OutputBox(label: String(localized: "Signed tx (hex — broadcast this)"), text: signed.hex, fileName: "signed-tx.txt")
                ToolResultTable(rows: [("TxID", signed.txid)])
                TxSummaryCard(session: session, info: signed.info)
            }
        }
        .navigationTitle("Build multisig TX")
        .bottomBar {
            Button {
                documents = ["", ""]; signed = nil; notice = nil
            } label: { Label("Clear", systemImage: "xmark.circle") }
            if let signed {
                Button {
                    do {
                        try session.savePending(PendingTx.make(signed, multisig: true))
                        notice = .info(String(localized: "Saved to Pending TX (txid \(String(signed.txid.prefix(8)))…)"))
                    } catch {
                        notice = .error(error)
                    }
                } label: { Label("Save to Pending TX", systemImage: "tray.and.arrow.down") }
            }
            Button { build() } label: { Label("Build", systemImage: "square.stack.3d.up") }
                .disabled(documents.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                .accessibilityIdentifier("tx.build.run")
        }
    }

    private func build() {
        notice = nil
        signed = nil
        do {
            let parsed = try documents
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .map(OfflineTx.parse)
            signed = try OfflineTx.assemble(parsed)
        } catch {
            notice = .error(error)
        }
    }
}

// MARK: - pending

/// Signed transactions, kept until the user says what became of them.
struct PendingTxsView: View {
    let session: SafeSession
    @State private var detail: PendingTx?

    var body: some View {
        VStack(spacing: 0) {
            if session.pendingTxs.isEmpty {
                EmptyHint(title: "No pending transactions", systemImage: "clock.arrow.circlepath",
                          detail: "A transaction you sign and save here waits until you confirm it reached the chain.")
                Spacer(minLength: 0)
            } else {
                List(session.pendingTxs) { tx in
                    Button { detail = tx } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(tx.id.elidingMiddle(head: 10, tail: 8)).font(.system(.callout, design: .monospaced))
                                Spacer()
                                Text("\(Fch.text(tx.totalOut)) FCH").font(.callout.monospacedDigit())
                            }
                            Text("\(session.label(for: tx.sender) ?? tx.sender.elidingMiddle(head: 6, tail: 4)) · \(tx.createdAt.formatted(date: .abbreviated, time: .shortened))\(tx.multisig ? " · multisig" : "")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Pending TX")
        .bottomBar()
        .sheet(item: $detail) { tx in PendingTxSheet(session: session, tx: tx) }
    }
}

struct PendingTxSheet: View {
    let session: SafeSession
    let tx: PendingTx
    @Environment(\.dismiss) private var dismiss

    @State private var confirm: Confirm?
    @State private var notice: Notice?

    private enum Confirm: Identifiable {
        case apply(spent: [String], born: [Cash])
        case discard

        var id: Int {
            switch self {
            case .apply: return 0
            case .discard: return 1
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Pending TX").font(.title3.bold())
                ToolResultTable(rows: [("TxID", tx.id)])
                if let info = try? OfflineTx.parse(tx.rawJson) {
                    TxSummaryCard(session: session, info: info)
                }
                OutputBox(label: String(localized: "Signed tx (hex — broadcast this)"), text: tx.signedHex, fileName: "signed-tx.txt")
                NoticeLine(notice: notice)
            }
            .padding(16)
        }
        .sheetFrame(width: 520, height: 640)
        .bottomBar {
            Button { confirm = .discard } label: { Text("Discard").frame(minHeight: 30) }
                .tint(.red)
            Button { preview() } label: { Text("Apply").frame(minHeight: 30) }
                .accessibilityIdentifier("pending.apply")
        }
        .alert(
            confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
            presenting: confirm
        ) { which in
            switch which {
            case .apply(let spent, let born):
                Button("Apply") { apply(spent: spent, born: born) }
                Button("Cancel", role: .cancel) {}
            case .discard:
                Button("Discard", role: .destructive) {
                    try? session.removePending(tx.id)
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
        } message: { which in
            switch which {
            case .apply(let spent, let born):
                Text("This updates your cash list as the chain would: \(String(spent.count)) cashes spent are removed and \(String(born.count)) cashes paying your FIDs are added. Only proceed after confirming the transaction was broadcast and included on-chain.")
            case .discard:
                Text("This removes the pending record only: your cash list is not changed. Use this if the transaction was not broadcast or failed to confirm.")
            }
        }
    }

    private var confirmTitle: String {
        switch confirm {
        case .discard: return String(localized: "Discard pending tx?")
        default: return String(localized: "Apply to cash list?")
        }
    }

    private func preview() {
        do {
            let info = try OfflineTx.parse(tx.rawJson)
            let transaction = try TxParser.parse(hex: tx.signedHex)
            let known = Set(session.cashes.compactMap(\.cashId))
            let spent = (info.inputs ?? []).compactMap { slot -> String? in
                guard let txid = slot.birthTxId,
                      let id = try? Cash.makeId(birthTxId: txid, birthIndex: slot.birthIndex ?? 0) else { return nil }
                return known.contains(id) ? id : nil
            }
            let born = OfflineTx.bornCashes(of: transaction, owned: session.ownedFids, multisigs: session.multisigs)
            confirm = .apply(spent: spent, born: born)
        } catch {
            notice = .error(error)
        }
    }

    private func apply(spent: [String], born: [Cash]) {
        do {
            try session.applyPending(tx.id, removing: spent, adding: born)
            dismiss()
        } catch {
            notice = .error(error)
        }
    }
}
