import SwiftUI
import FCCore
import FCDomain
import FCUI

/// Multisig: the m-of-n groups this vault takes part in. Android's
/// `MultisignActivity`.
struct MultisigView: View {
    let session: SafeSession
    @Binding var path: [Route]

    @State private var detail: Multisig?
    @State private var sheet: Sheet?
    @State private var notice: Notice?

    private enum Sheet: String, Identifiable {
        case create, importGroups, export
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.multisigs.isEmpty {
                EmptyHint(title: "No multisig yet", systemImage: "person.3",
                          detail: "Tap + to create a multisig FID from its members' public keys.")
                Spacer(minLength: 0)
            } else {
                List {
                    ForEach(session.multisigs, id: \.id) { group in
                        Button { detail = group } label: {
                            FidLine(fid: group.id ?? "", label: group.displayLabel,
                                    note: String(localized: "\(String(group.m ?? 0)) of \(String(group.n ?? 0)) sign"))
                        }
                        .buttonStyle(.plain)
                    }
                    NoticeLine(notice: notice)
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Multisig")
        .bottomBar(more: {
            Menu {
                Button("Create multisig TX") { path.append(.createMultisigTx) }
                Button("Sign multisig TX") { path.append(.signTx("")) }
                Button("Build multisig TX") { path.append(.buildMultisigTx) }
                Divider()
                Button("Import multisigs") { sheet = .importGroups }
                Button("Export multisigs") { sheet = .export }
                    .disabled(session.multisigs.isEmpty)
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("multisig.more")
        }) {
            Button { sheet = .create } label: { Label("Create multisig FID", systemImage: "plus") }
                .accessibilityIdentifier("multisig.add")
        }
        .sheet(item: Binding(get: { detail.map(GroupBox.init) }, set: { detail = $0?.group })) { box in
            MultisigDetailSheet(session: session, fid: box.id)
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .create: CreateMultisigSheet(session: session)
            case .importGroups: ImportMultisigSheet(session: session)
            case .export:
                ExportTextSheet(title: "Export multisigs",
                                note: "A multisig's script and members are public once it is used on chain, so this export is not encrypted.",
                                label: String(localized: "\(String(session.multisigs.count)) multisigs"),
                                text: Backup.exportMultisigs(session.multisigs), fileName: "multisigs.json",
                                items: Backup.multisigItems(session.multisigs))
            }
        }
    }
}

private struct GroupBox: Identifiable {
    let group: Multisig
    var id: String { group.id ?? "" }
}

/// A group: who is in it, and the script that makes it what it is.
struct MultisigDetailSheet: View {
    let session: SafeSession
    let fid: String
    @Environment(\.dismiss) private var dismiss

    @State private var label = ""
    @State private var showQr = false
    @State private var showExport = false
    @State private var notice: Notice?

    private var group: Multisig? { session.multisig(fid: fid) }

    var body: some View {
        ScrollView {
            if let group {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        FidAvatarView(fid: fid, size: 72)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(String(group.m ?? 0)) of \(String(group.n ?? 0)) sign").font(.headline)
                            CopyableText(fid, font: .system(.callout, design: .monospaced))
                        }
                    }
                    HStack(alignment: .bottom) {
                        PlainField(label: String(localized: "Label"), text: $label)
                        Button("Save") {
                            var updated = group
                            updated.label = label.trimmingCharacters(in: .whitespaces)
                            // An empty label is a choice too: write it through.
                            do {
                                try session.removeMultisigs([fid])
                                try session.saveMultisig(updated)
                                notice = .info(String(localized: "Label saved"))
                            } catch {
                                notice = .error(error)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(label == (group.label ?? ""))
                    }
                    NoticeLine(notice: notice)
                    Text("Members").font(.headline)
                    ForEach(Array((group.fids ?? []).enumerated()), id: \.offset) { index, member in
                        FidLine(fid: member, label: session.label(for: member),
                                note: session.key(fid: member)?.hasPrivkey == true ? String(localized: "My key") : nil,
                                avatar: 32)
                        if let pubkey = group.pubkeys?[safe: index] {
                            CopyableText.elidingMiddle(pubkey, head: 14, tail: 12, font: .system(.caption, design: .monospaced), color: .secondary)
                        }
                    }
                    ToolResultTable(rows: [(String(localized: "Redeem script"), group.redeemScript ?? "")])
                }
                .padding(16)
            }
        }
        .sheetFrame(width: 520, height: 640)
        .bottomBar {
            Button {
                try? session.removeMultisigs([fid])
                dismiss()
            } label: { Label("Delete", systemImage: "trash") }
                .tint(.red)
            Button { showExport = true } label: { Label("Export", systemImage: "square.and.arrow.up") }
            Button { showQr = true } label: { Label("QR code", systemImage: "qrcode") }
        }
        .onAppear { label = group?.label ?? "" }
        .sheet(isPresented: $showQr) {
            QrDisplaySheet(title: "FID", content: fid) { showQr = false }
        }
        .sheet(isPresented: $showExport) {
            ExportTextSheet(title: "Export multisigs",
                            note: "Give this to the other members: importing it gives them the same multisig.",
                            label: group?.displayLabel ?? "",
                            text: group.map { Backup.exportMultisigs([$0]) } ?? "", fileName: "multisig.json",
                            items: group.map { Backup.multisigItems([$0]) } ?? [])
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// A plain export: a note, the text, and the ways to carry it off.
struct ExportTextSheet: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    let label: String
    let text: String
    let fileName: String
    /// The groups one by one, for item-by-item QR codes.
    var items: [ExportItem] = []

    @State private var showQr = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.title3.bold())
                Text(note).font(.callout).foregroundStyle(.secondary)
                OutputBox(label: label, text: text, fileName: fileName, maxHeight: 360,
                          onQr: items.isEmpty ? nil : { showQr = true })
            }
            .padding(16)
        }
        .sheet(isPresented: $showQr) {
            BackupQrSheet(title: String(localized: "Exported multisigs"), items: items, fileBase: "multisigs")
        }
        .sheetFrame(width: 520, height: 600)
        .bottomBar()
    }
}

/// Make a multisig FID from its members' public keys — Android's
/// `CreateMultisigIdActivity`. The order of the members matters: the same
/// keys in another order are another FID.
struct CreateMultisigSheet: View {
    let session: SafeSession
    @Environment(\.dismiss) private var dismiss

    @State private var pubkeys: [String] = []
    @State private var input = ""
    @State private var required = 2
    @State private var label = ""
    @State private var picking = false
    @State private var notice: Notice?

    private var preview: Multisig? {
        guard pubkeys.count >= 2 else { return nil }
        return try? Multisig(pubkeys: pubkeys, m: min(required, pubkeys.count))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Create multisig FID").font(.title3.bold())
                InputBox(label: String(localized: "Member's public key"),
                         prompt: String(localized: "Input the pubkey"), text: $input, maxLines: 3) {
                    IconButton("person.crop.circle", "Choose a FID") { picking = true }
                    IconButton("plus.circle.fill", "Add") { addTyped() }
                }
                ForEach(Array(pubkeys.enumerated()), id: \.offset) { index, pubkey in
                    HStack {
                        Text("\(String(index + 1)).").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        let fid = Self.fid(of: pubkey)
                        FidLine(fid: fid, label: session.label(for: fid), avatar: 32)
                        IconButton("minus.circle", "Remove") { pubkeys.remove(at: index) }
                            .foregroundStyle(.red)
                    }
                }
                if pubkeys.count >= 2 {
                    Stepper(value: $required, in: 1 ... pubkeys.count) {
                        Text("Required signer number: \(String(min(required, pubkeys.count))) of \(String(pubkeys.count))")
                    }
                    .accessibilityIdentifier("multisig.required")
                } else {
                    Text("Add at least two members. A member must be known by public key, not just by FID.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                PlainField(label: String(localized: "Label (optional)"), text: $label)
                if let preview, let fid = preview.id {
                    ToolResultTable(rows: [(String(localized: "Multisig FID"), fid)])
                }
                NoticeLine(notice: notice)
            }
            .padding(16)
        }
        .sheetFrame(width: 520, height: 640)
        .bottomBar {
            Button { save() } label: { Label("Save", systemImage: "checkmark") }
                .disabled(preview == nil)
                .accessibilityIdentifier("multisig.save")
        }
        .sheet(isPresented: $picking) {
            FidPickerSheet(session: session, includeMultisigs: false, needsPubkey: true) { fid in
                if let hex = session.pubkeyHex(for: fid) { add(hex) }
            }
        }
    }

    private static func fid(of pubkeyHex: String) -> String {
        guard let data = Hex.decodeOrNil(pubkeyHex), let fid = try? FchAddress(publicKey: data).fid else { return "" }
        return fid
    }

    private func addTyped() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let hex = try? PubkeyFormats.pubkey33(from: text) else {
            notice = .error(String(localized: "Not a valid public key"))
            return
        }
        add(hex)
        input = ""
    }

    private func add(_ hex: String) {
        notice = nil
        let key = hex.lowercased()
        guard !pubkeys.contains(key) else {
            notice = .error(String(localized: "That member is already in the list"))
            return
        }
        guard pubkeys.count < 16 else {
            notice = .error(String(localized: "A multisig has at most 16 members"))
            return
        }
        pubkeys.append(key)
        required = min(max(required, 1), pubkeys.count)
    }

    private func save() {
        guard var group = preview else { return }
        group.label = label.trimmingCharacters(in: .whitespaces)
        do {
            try session.saveMultisig(group)
            dismiss()
        } catch {
            notice = .error(error)
        }
    }
}

/// Import groups another member exported, or one from its redeem script.
struct ImportMultisigSheet: View {
    let session: SafeSession
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var notice: Notice?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import multisigs").font(.title3.bold())
            Text("Paste what another member exported, or a multisig's redeem script in hex.")
                .font(.callout)
                .foregroundStyle(.secondary)
            InputBox(label: String(localized: "Multisig JSON or redeem script"), text: $text, maxLines: 10,
                     appendScans: true)
            BackupScanProgress(text: text)
            NoticeLine(notice: notice)
        }
        .padding(16)
        .sheetFrame(width: 520)
        .bottomBar {
            Button {
                do {
                    let groups = try Backup.importMultisigs(text)
                    for group in groups { try session.saveMultisig(group) }
                    if let short = JsonObjects.shortfall(text, imported: groups.count) {
                        text = ""
                        notice = Notice(text: short, isError: true)
                    } else {
                        dismiss()
                    }
                } catch {
                    notice = .error(error)
                }
            } label: { Label("Import", systemImage: "square.and.arrow.down") }
                .disabled(text.isEmpty)
                .accessibilityIdentifier("multisig.import")
        }
    }
}
