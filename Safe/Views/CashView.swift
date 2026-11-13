import SwiftUI
import FCCore
import FCDomain
import FCUI

/// Cash: the unspent outputs this vault has been told about. Safe never
/// asks a server, so a cash arrives by hand, from an online wallet's
/// export, or from a transaction signed here. Android's `CashActivity`.
struct CashView: View {
    let session: SafeSession

    @State private var owner: String?
    @State private var selecting = false
    @State private var selection: Set<String> = []
    @State private var sheet: Sheet?
    @State private var detail: Cash?
    @State private var confirmDelete = false
    @State private var notice: Notice?

    private enum Sheet: String, Identifiable {
        case add, importJson, importTx
        var id: String { rawValue }
    }

    private var owners: [String] {
        var seen = Set<String>()
        return session.cashes.map(\.owner).filter { seen.insert($0).inserted }
    }

    private var shown: [Cash] {
        guard let owner else { return session.cashes }
        return session.cashes.filter { $0.owner == owner }
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.cashes.isEmpty {
                EmptyHint(title: "No cash yet", systemImage: "banknote",
                          detail: "Tap + to add a cash by hand, or import the list an online wallet exported.")
                Spacer(minLength: 0)
            } else {
                if owners.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            chip(String(localized: "All"), nil)
                            ForEach(owners, id: \.self) { fid in
                                chip(session.label(for: fid) ?? fid.elidingMiddle(head: 5, tail: 4), fid)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }
                List {
                    Section {
                        ForEach(shown, id: \.cashId) { cash in row(cash) }
                    } header: {
                        Text("\(String(shown.count)) cashes · \(Fch.text(shown.reduce(0) { $0 + $1.value })) FCH")
                    } footer: {
                        NoticeLine(notice: notice)
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Cash")
        .bottomBar {
            if selecting {
                Button { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                    .disabled(selection.isEmpty)
                    .tint(.red)
            }
            Button {
                selecting.toggle()
                selection = []
            } label: {
                Label("Select", systemImage: selecting ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .disabled(session.cashes.isEmpty)
            Menu {
                Button("Add cash (UTXO)") { sheet = .add }
                Button("Import cash") { sheet = .importJson }
                Button("Import from a signed TX") { sheet = .importTx }
            } label: {
                Label("Add", systemImage: "plus")
            }
            .accessibilityIdentifier("cash.add")
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .add: AddCashSheet(session: session) { cash in save([cash]) }
            case .importJson: ImportCashSheet { cashes in save(cashes) }
            case .importTx: ImportCashFromTxSheet(session: session) { cashes in save(cashes) }
            }
        }
        .sheet(item: Binding(get: { detail.map(CashBox.init) }, set: { detail = $0?.cash })) { box in
            CashDetailSheet(session: session, cash: box.cash)
        }
        .confirmationDialog("Delete \(String(selection.count)) cashes?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                do {
                    try session.removeCashes(Array(selection))
                    selection = []
                    selecting = false
                } catch {
                    notice = .error(error)
                }
            }
        }
    }

    private func save(_ cashes: [Cash]) {
        do {
            let saved = try session.saveCashes(cashes)
            notice = .info(String(localized: "Saved \(String(saved)) cashes"))
        } catch {
            notice = .error(error)
        }
    }

    private func chip(_ title: String, _ fid: String?) -> some View {
        Button { owner = fid } label: {
            Text(title)
                .font(.subheadline)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(owner == fid ? Color.white : Color.primary)
                .background(owner == fid ? Color.accentColor : Color(uiColor: .tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func row(_ cash: Cash) -> some View {
        let id = cash.cashId ?? ""
        return Button {
            if selecting {
                if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
            } else {
                detail = cash
            }
        } label: {
            HStack(spacing: 10) {
                if selecting {
                    Image(systemName: selection.contains(id) ? "checkmark.square.fill" : "square")
                        .foregroundStyle(selection.contains(id) ? Color.accentColor : Color.secondary)
                        .imageScale(.large)
                }
                CashLine(cash: cash, ownerLabel: session.label(for: cash.owner))
            }
        }
        .buttonStyle(.plain)
    }
}

private struct CashBox: Identifiable {
    let cash: Cash
    var id: String { cash.cashId ?? "\(cash.birthTxId):\(cash.birthIndex)" }
}

/// A cash in a list: its owner, its amount, where it was born.
struct CashLine: View {
    let cash: Cash
    var ownerLabel: String?

    var body: some View {
        HStack(spacing: 10) {
            FidAvatarView(fid: cash.owner, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Fch.text(cash.value)) FCH").font(.body.weight(.medium))
                Text("\(ownerLabel ?? cash.owner.elidingMiddle(head: 6, tail: 4)) · \(cash.birthTxId.elidingMiddle(head: 6, tail: 4)):\(String(cash.birthIndex))")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if (cash.lockTime ?? 0) > 0 {
                Image(systemName: "clock").foregroundStyle(.orange)
            }
        }
        .contentShape(Rectangle())
    }
}

struct CashDetailSheet: View {
    let session: SafeSession
    let cash: Cash
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(Fch.text(cash.value)) FCH").font(.title2.bold())
                ToolResultTable(rows: rows)
            }
            .padding(16)
        }
        .sheetFrame(width: 520, height: 520)
        .bottomBar {
            Button {
                if let id = cash.cashId { try? session.removeCashes([id]) }
                dismiss()
            } label: { Label("Delete", systemImage: "trash") }
                .tint(.red)
        }
    }

    private var rows: [(String, String)] {
        var rows: [(String, String)] = [
            (String(localized: "Owner"), cash.owner),
            (String(localized: "Tx ID"), cash.birthTxId),
            (String(localized: "Output index"), String(cash.birthIndex)),
            (String(localized: "Amount (satoshi)"), String(cash.value)),
        ]
        if let id = cash.cashId { rows.append((String(localized: "Cash ID"), id)) }
        if let lockTime = cash.lockTime, lockTime > 0 { rows.append((String(localized: "Lock time"), String(lockTime))) }
        if let script = cash.redeemScript, !script.isEmpty { rows.append((String(localized: "Redeem script"), script)) }
        return rows
    }
}

/// A cash typed in by hand — Android's `CreateCashDialog`. Also what
/// Create TX uses for an input that is not in the list.
struct AddCashSheet: View {
    let session: SafeSession
    var fixedOwner: String?
    let onAdd: (Cash) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var txid = ""
    @State private var index = "0"
    @State private var amount = ""
    @State private var owner = ""
    @State private var picking = false
    @State private var notice: Notice?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Add cash (UTXO)").font(.title3.bold())
                InputBox(label: String(localized: "Tx ID (64 hex)"), text: $txid, maxLines: 3)
                PlainField(label: String(localized: "Output index"), text: $index, keyboard: .numberPad)
                PlainField(label: String(localized: "Amount (FCH)"), text: $amount, keyboard: .decimalPad)
                if fixedOwner == nil {
                    InputBox(label: String(localized: "Owner FID"), text: $owner, maxLines: 2) {
                        IconButton("person.crop.circle", "Choose a FID") { picking = true }
                    }
                }
                NoticeLine(notice: notice)
            }
            .padding(16)
        }
        .sheetFrame(width: 480, height: 520)
        .bottomBar {
            Button { add() } label: { Label("Add", systemImage: "checkmark") }
                .accessibilityIdentifier("cash.save")
        }
        .sheet(isPresented: $picking) {
            FidPickerSheet(session: session) { owner = $0 }
        }
    }

    private func add() {
        let id = txid.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard id.count == 64, Hex.decodeOrNil(id) != nil else {
            notice = .error(String(localized: "txId must be 64 hex chars (32 bytes)"))
            return
        }
        guard let vout = Int(index.trimmingCharacters(in: .whitespaces)), vout >= 0 else {
            notice = .error(String(localized: "Index must be a non-negative integer"))
            return
        }
        guard let sats = Fch.sats(from: amount), sats > 0 else {
            notice = .error(String(localized: "Amount must be a number of FCH above zero"))
            return
        }
        let fid = fixedOwner ?? owner.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (try? FchAddress(fid: fid, expectedVersionByte: nil)) != nil else {
            notice = .error(String(localized: "Owner is not a valid FID"))
            return
        }
        let group = session.multisig(fid: fid)
        onAdd(Cash(
            owner: fid, value: sats,
            type: group == nil ? nil : P2sh.Kind.multisig.rawValue,
            birthTxId: id, birthIndex: vout,
            redeemScript: group?.redeemScript,
            birthTime: Int64(Date().timeIntervalSince1970),
            valid: true, localState: .unknown
        ))
        dismiss()
    }
}

/// Paste the cash list an online wallet exported: one Cash JSON, several,
/// or an array of them. Android's `ImportCashActivity`.
struct ImportCashSheet: View {
    let onImport: ([Cash]) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var notice: Notice?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import cash").font(.title3.bold())
            Text("Paste a Cash JSON or an array of Cash records.")
                .font(.callout)
                .foregroundStyle(.secondary)
            InputBox(label: String(localized: "Cash JSON"), text: $text, maxLines: 10)
            NoticeLine(notice: notice)
        }
        .padding(16)
        .sheetFrame(width: 520)
        .bottomBar {
            Button {
                let cashes = Self.parse(text)
                guard !cashes.isEmpty else {
                    notice = .error(String(localized: "No valid Cash records found"))
                    return
                }
                onImport(cashes)
                dismiss()
            } label: { Label("Import", systemImage: "square.and.arrow.down") }
                .disabled(text.isEmpty)
        }
    }

    /// Every object that names an outpoint, an owner and a value. A record
    /// from a server may be wrapped in a reply; objects are found wherever
    /// they sit.
    nonisolated static func parse(_ text: String) -> [Cash] {
        var out: [Cash] = []
        func take(_ value: Any) {
            if let list = value as? [Any] {
                list.forEach(take)
            } else if let fields = value as? [String: Any] {
                if fields["birthTxId"] is String, fields["owner"] is String,
                   let data = try? JSONSerialization.data(withJSONObject: fields),
                   var cash = try? JSONDecoder().decode(Cash.self, from: data) {
                    cash.localState = .unknown
                    cash.pendingSpend = false
                    out.append(cash)
                } else {
                    fields.values.forEach(take)
                }
            }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let data = trimmed.data(using: .utf8), let whole = try? JSONSerialization.jsonObject(with: data) {
            take(whole)
        } else {
            for object in JsonObjects.split(trimmed) {
                if let fields = JsonObjects.fields(object) { take(fields) }
            }
        }
        return out
    }
}

/// The cashes a signed transaction pays to FIDs of this vault.
struct ImportCashFromTxSheet: View {
    let session: SafeSession
    let onImport: ([Cash]) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var hex = ""
    @State private var notice: Notice?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import from a signed TX").font(.title3.bold())
            Text("Paste the signed transaction in hex. Its outputs that pay your keys or multisigs are added to the cash list. Do this only once the transaction is on chain.")
                .font(.callout)
                .foregroundStyle(.secondary)
            InputBox(label: String(localized: "Signed tx hex"), text: $hex, maxLines: 8)
            NoticeLine(notice: notice)
        }
        .padding(16)
        .sheetFrame(width: 520)
        .bottomBar {
            Button {
                do {
                    let tx = try TxParser.parse(hex: hex)
                    let born = OfflineTx.bornCashes(of: tx, owned: session.ownedFids, multisigs: session.multisigs)
                    guard !born.isEmpty else {
                        notice = .error(String(localized: "No output of this transaction pays a FID of this vault"))
                        return
                    }
                    onImport(born)
                    dismiss()
                } catch {
                    notice = .error(error)
                }
            } label: { Label("Import", systemImage: "square.and.arrow.down") }
                .disabled(hex.isEmpty)
        }
    }
}

/// Choose cashes to spend — Create TX's "From My Cash".
struct CashPickerSheet: View {
    let session: SafeSession
    /// Only this owner's cashes, when set.
    var owner: String?
    var excluding: Set<String> = []
    let onPick: ([Cash]) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var selection: Set<String> = []

    private var candidates: [Cash] {
        session.cashes.filter { cash in
            (owner == nil || cash.owner == owner) && !excluding.contains(cash.cashId ?? "")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Choose cashes").font(.title3.bold()).padding(16)
            Divider()
            if candidates.isEmpty {
                EmptyHint(title: "No cash to choose", systemImage: "banknote",
                          detail: "Add cashes in Cash first, or type the input by hand.")
            } else {
                List(candidates, id: \.cashId) { cash in
                    let id = cash.cashId ?? ""
                    Button {
                        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: selection.contains(id) ? "checkmark.square.fill" : "square")
                                .foregroundStyle(selection.contains(id) ? Color.accentColor : Color.secondary)
                                .imageScale(.large)
                            CashLine(cash: cash, ownerLabel: session.label(for: cash.owner))
                        }
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
            }
        }
        .sheetFrame(width: 520, height: 600)
        .bottomBar {
            Button {
                onPick(candidates.filter { selection.contains($0.cashId ?? "") })
                dismiss()
            } label: { Label("Add", systemImage: "checkmark") }
                .disabled(selection.isEmpty)
        }
    }
}
