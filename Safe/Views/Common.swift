import SwiftUI
import UIKit
import FCCore
import FCDomain
import FCUI

// The pieces every Safe screen is built from: an input that can be pasted
// or scanned into, a result that can be copied or shown as a QR code, the
// pickers for a key or a FID, and the password gate.

/// A line under a form saying what just happened.
struct Notice: Equatable {
    var text: String
    var isError = false

    static func error(_ error: Error) -> Notice { Notice(text: String(describing: error), isError: true) }
    static func error(_ text: String) -> Notice { Notice(text: text, isError: true) }
    static func info(_ text: String) -> Notice { Notice(text: text) }
}

struct NoticeLine: View {
    let notice: Notice?

    var body: some View {
        if let notice {
            Text(notice.text)
                .font(.callout)
                .foregroundStyle(notice.isError ? Color.red : Color.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("notice")
        }
    }
}

/// A small tinted glyph button, for the row of helpers above a field.
struct IconButton: View {
    let systemName: String
    let label: LocalizedStringKey
    let action: () -> Void

    init(_ systemName: String, _ label: LocalizedStringKey, action: @escaping () -> Void) {
        self.systemName = systemName
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: 34, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(label))
    }
}

/// A labelled text box with Paste, Scan and Clear above it — Android's
/// `layout_text_input_with_scan`. `extra` adds buttons of the screen's
/// own, such as "pick from My Keys".
struct InputBox<Extra: View>: View {
    let label: String
    var prompt: String = ""
    @Binding var text: String
    var maxLines = 6
    var monospaced = true
    /// A backup's import box: a scan adds its codes to a backup already
    /// begun instead of replacing it, so its codes can come in several goes.
    var appendScans = false
    /// A request split over several codes (MyCoins' QR pages): while the
    /// box holds an unfinished JSON object, a scan is its next part.
    var appendJsonParts = false
    @ViewBuilder var extra: () -> Extra

    @State private var scanning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                extra()
                if !text.isEmpty {
                    IconButton("xmark.circle", "Clear") { text = "" }
                }
                IconButton("doc.on.clipboard", "Paste") {
                    if let pasted = UIPasteboard.general.string { text = pasted }
                }
                IconButton("qrcode.viewfinder", "Scan QR code") { scanning = true }
            }
            TextField(prompt, text: $text, axis: .vertical)
                .lineLimit(1 ... maxLines)
                .font(monospaced ? .system(.body, design: .monospaced) : .body)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .fieldInputStyle()
                .accessibilityIdentifier("input.\(label)")
        }
        .sheet(isPresented: $scanning) {
            QrScanSheet(
                onUse: { scanned in
                    text = appendJsonParts
                        ? JsonObjects.appendPart(text, scanned)
                        : appendScans
                        ? JsonObjects.appendScanned(text, scanned)
                        : scanned.trimmingCharacters(in: .whitespacesAndNewlines)
                    scanning = false
                },
                onCancel: { scanning = false }
            )
        }
    }
}

extension InputBox where Extra == EmptyView {
    init(label: String, prompt: String = "", text: Binding<String>, maxLines: Int = 6, monospaced: Bool = true,
         appendScans: Bool = false, appendJsonParts: Bool = false) {
        self.init(label: label, prompt: prompt, text: text, maxLines: maxLines, monospaced: monospaced,
                  appendScans: appendScans, appendJsonParts: appendJsonParts) { EmptyView() }
    }
}

/// A plain labelled one-line field, for names and numbers.
struct PlainField: View {
    let label: String
    var prompt: String = ""
    @Binding var text: String
    var keyboard: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .keyboardType(keyboard)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .fieldInputStyle()
                .accessibilityIdentifier("field.\(label)")
        }
    }
}

struct SecretField: View {
    let label: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            SecureField("", text: $text)
                .textContentType(.password)
                .fieldInputStyle()
                .accessibilityIdentifier("secure.\(label)")
        }
    }
}

/// A result: the text, with Copy, QR and Save beside its label.
struct OutputBox: View {
    let label: String
    let text: String
    /// Offers Save when set: the name the file is given.
    var fileName: String?
    var maxHeight: CGFloat = 220
    /// Replaces the QR button's plain split, for an export's item-by-item codes.
    var onQr: (() -> Void)? = nil

    var body: some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 0) {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if let fileName {
                        IconButton("square.and.arrow.down", "Save to a file") {
                            let data = Data(text.utf8)
                            Task { await FilePanel.save(data, named: fileName) }
                        }
                        .foregroundStyle(.secondary)
                    }
                    ToolValueActions(label: label, value: text, onQr: onQr)
                }
                ScrollView {
                    Text(text)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(maxHeight: maxHeight)
                .fixedSize(horizontal: false, vertical: true)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 6))
                .accessibilityIdentifier("output.\(label)")
            }
        }
    }
}

/// A screen's content: scrolling, padded, with the keyboard out of the way
/// when the user drags.
struct PaneScroll<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                content()
            }
            .padding(16)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

/// An empty list's stand-in.
struct EmptyHint: View {
    let title: LocalizedStringKey
    let systemImage: String
    var detail: LocalizedStringKey?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let detail { Text(detail) }
        }
        .frame(maxWidth: .infinity, minHeight: 240)
    }
}

// MARK: - FIDs

/// An avatar, a name and the FID under it: one party, wherever one is listed.
struct FidLine: View {
    let fid: String
    var label: String?
    var note: String?
    var avatar: CGFloat = 40

    var body: some View {
        HStack(spacing: 10) {
            FidAvatarView(fid: fid, size: avatar)
            VStack(alignment: .leading, spacing: 2) {
                if let label, !label.isEmpty {
                    Text(label).font(.body.weight(.medium)).lineLimit(1)
                }
                Text(fid.elidingMiddle(head: 10, tail: 8))
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// Choose one of the vault's own keys — Android's `ChooseKeyInfoActivity`.
struct KeyPickerSheet: View {
    let session: SafeSession
    var signingOnly = true
    var title: LocalizedStringKey = "Choose a key"
    let onPick: (KeyInfo) -> Void
    @Environment(\.dismiss) private var dismiss

    private var candidates: [KeyInfo] { signingOnly ? session.signingKeys : session.keys }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.title3.bold()).padding(16)
            Divider()
            if candidates.isEmpty {
                EmptyHint(title: "No keys yet", systemImage: "key", detail: "Add one in My Keys first.")
            } else {
                List(candidates) { key in
                    Button {
                        onPick(key)
                        dismiss()
                    } label: {
                        FidLine(fid: key.fid, label: key.label, note: key.hasPrivkey ? nil : String(localized: "Watch-only"))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pick.\(key.fid)")
                }
                .listStyle(.plain)
            }
        }
        .sheetFrame(width: 480, height: 520)
        .bottomBar()
    }
}

/// Choose any FID the vault knows: its keys, its FID list, its multisigs.
struct FidPickerSheet: View {
    let session: SafeSession
    var includeMultisigs = true
    /// Only entries whose public key is known: a multisig member needs one.
    var needsPubkey = false
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let keys = session.keys.filter { !needsPubkey || $0.pubkey != nil }
        let fids = session.fids.filter { !needsPubkey || $0.pubkey != nil }
        let groups = includeMultisigs && !needsPubkey ? session.multisigs : []
        VStack(alignment: .leading, spacing: 0) {
            Text("Choose a FID").font(.title3.bold()).padding(16)
            Divider()
            if keys.isEmpty && fids.isEmpty && groups.isEmpty {
                EmptyHint(title: "Nothing to choose from", systemImage: "person.2",
                          detail: "Add keys in My Keys or FIDs in the FID list first.")
            } else {
                List {
                    if !keys.isEmpty {
                        Section("My Keys") {
                            ForEach(keys) { key in row(key.fid, key.label) }
                        }
                    }
                    if !fids.isEmpty {
                        Section("FID List") {
                            ForEach(fids) { entry in row(entry.fid, entry.label) }
                        }
                    }
                    if !groups.isEmpty {
                        Section("Multisig") {
                            ForEach(groups, id: \.id) { group in row(group.id ?? "", group.label) }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .sheetFrame(width: 480, height: 560)
        .bottomBar()
    }

    private func row(_ fid: String, _ label: String?) -> some View {
        Button {
            onPick(fid)
            dismiss()
        } label: {
            FidLine(fid: fid, label: label)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - the password gate

/// Asks for the vault's password again before something that shows or
/// exports a private key — Android's `PasswordVerificationDialog`.
struct PasswordGateSheet: View {
    let session: SafeSession
    var reason: LocalizedStringKey = "Enter your password to continue."
    let onConfirmed: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var wrong = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Enter Password").font(.title3.bold())
            Text(reason).font(.callout).foregroundStyle(.secondary)
            SecureField("Password", text: $password)
                .textContentType(.password)
                .fieldInputStyle()
                .onSubmit(confirm)
                .accessibilityIdentifier("gate.password")
            if wrong {
                Text("Incorrect password").font(.callout).foregroundStyle(.red)
            }
        }
        .padding(16)
        .sheetFrame(width: 420)
        .bottomBar {
            Button(action: confirm) { Text("Confirm").frame(minHeight: 30) }
                .disabled(password.isEmpty)
                .accessibilityIdentifier("gate.confirm")
        }
        .presentationDetents([.medium])
    }

    private func confirm() {
        guard session.passwordMatches(Data(password.utf8)) else {
            wrong = true
            password = ""
            return
        }
        dismiss()
        onConfirmed()
    }
}

/// A row that leads somewhere, in a hub screen's list.
struct HubRow: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let systemImage: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}

func copyToClipboard(_ text: String) {
    UIPasteboard.general.string = text
}
