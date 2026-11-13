import SwiftUI
import FCCore
import FCDomain
import FCUI

/// The FID list: other people's FIDs, kept to pay them or to form a
/// multisig with them. Android's `FidListActivity`.
struct FidListView: View {
    let session: SafeSession

    @State private var adding = false
    @State private var editing: FidEntry?
    @State private var notice: Notice?

    var body: some View {
        VStack(spacing: 0) {
            if session.fids.isEmpty {
                EmptyHint(title: "No FIDs yet", systemImage: "person.2",
                          detail: "Tap + to add someone's FID or public key.")
                Spacer(minLength: 0)
            } else {
                List {
                    ForEach(session.fids) { entry in
                        Button { editing = entry } label: {
                            FidLine(fid: entry.fid, label: entry.label,
                                    note: entry.pubkey == nil ? nil : String(localized: "Public key known"))
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                do { try session.removeFids([entry.fid]) } catch { notice = .error(error) }
                            }
                        }
                    }
                    NoticeLine(notice: notice)
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("FID List")
        .bottomBar {
            Button { adding = true } label: { Label("Add", systemImage: "plus") }
                .accessibilityIdentifier("fids.add")
        }
        .sheet(isPresented: $adding) { FidEditorSheet(session: session, entry: nil) }
        .sheet(item: $editing) { entry in FidEditorSheet(session: session, entry: entry) }
    }
}

/// Add a FID by the FID itself or by its public key, or relabel one.
struct FidEditorSheet: View {
    let session: SafeSession
    let entry: FidEntry?
    @Environment(\.dismiss) private var dismiss

    @State private var input = ""
    @State private var label = ""
    @State private var showQr = false
    @State private var notice: Notice?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(entry == nil ? "Add FID" : "FID").font(.title3.bold())
            if let entry {
                HStack(spacing: 12) {
                    FidAvatarView(fid: entry.fid, size: 64)
                    CopyableText(entry.fid, font: .system(.callout, design: .monospaced))
                }
                if let pubkey = entry.pubkey {
                    ToolResultTable(rows: [(String(localized: "Public key"), Hex.encode(pubkey))])
                }
            } else {
                InputBox(label: String(localized: "FID or public key"),
                         prompt: String(localized: "Input the pubkey or address"), text: $input, maxLines: 4)
                Text("A public key lets this FID be a member of a multisig you create.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            PlainField(label: String(localized: "Label"), text: $label)
            NoticeLine(notice: notice)
        }
        .padding(16)
        .sheetFrame(width: 480)
        .bottomBar {
            if let entry {
                Button { showQr = true } label: { Label("QR code", systemImage: "qrcode") }
                Button {
                    try? session.removeFids([entry.fid])
                    dismiss()
                } label: { Label("Delete", systemImage: "trash") }
                    .tint(.red)
            }
            Button { save() } label: { Label("Save", systemImage: "checkmark") }
                .disabled(entry == nil && input.isEmpty)
                .accessibilityIdentifier("fid.save")
        }
        .onAppear { label = entry?.label ?? "" }
        .sheet(isPresented: $showQr) {
            QrDisplaySheet(title: "FID", content: entry?.fid ?? "") { showQr = false }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let name = label.trimmingCharacters(in: .whitespaces)
        do {
            if let entry {
                try session.saveFid(FidEntry(fid: entry.fid, label: name, pubkey: entry.pubkey, savedAt: entry.savedAt))
            } else {
                let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
                switch KeyInput.detect(text) {
                case .pubkey:
                    let pubkey = try Hex.decode(try PubkeyFormats.pubkey33(from: text))
                    try session.saveFid(FidEntry(fid: try FchAddress(publicKey: pubkey).fid, label: name, pubkey: pubkey, savedAt: Date()))
                case .fid:
                    try session.saveFid(FidEntry(fid: text, label: name, pubkey: nil, savedAt: Date()))
                case .prikey:
                    notice = .error(String(localized: "That is a private key. Import it in My Keys, not here."))
                    return
                default:
                    notice = .error(String(localized: "Not a valid FID or public key"))
                    return
                }
            }
            dismiss()
        } catch {
            notice = .error(error)
        }
    }
}
