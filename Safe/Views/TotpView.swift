import SwiftUI
import FCCore
import FCDomain
import FCUI

/// TOTP: the six-digit codes of every secret of type TOTP, counting down
/// together. Android's `TotpActivity`.
struct TotpView: View {
    let session: SafeSession

    @State private var seeds: [String: Data] = [:]
    @State private var selecting = false
    @State private var selection: Set<String> = []
    @State private var importing = false
    @State private var exporting = false
    @State private var confirmDelete = false
    @State private var copied: String?
    /// Cards whose code is shown. Every code starts hidden, as on Android.
    @State private var revealed: Set<String> = []
    @State private var notice: Notice?

    private var totps: [SafeSecret] { session.secrets.filter(\.isTotp) }

    var body: some View {
        VStack(spacing: 0) {
            if totps.isEmpty {
                EmptyHint(title: "No TOTP codes.", systemImage: "timer",
                          detail: "Tap + to scan an authenticator QR code, or paste an otpauth:// URI.")
                Spacer(minLength: 0)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let now = Int64(context.date.timeIntervalSince1970)
                    let remaining = Totp.secondsRemaining(unixTime: now)
                    List {
                        Section {
                            ForEach(totps) { secret in
                                card(secret, now: now)
                            }
                        } header: {
                            HStack {
                                Text("\(String(totps.count)) codes")
                                Spacer()
                                ProgressView(value: Double(remaining), total: Totp.timeStep)
                                    .frame(width: 80)
                                Text("\(String(remaining))s")
                                    .monospacedDigit()
                                    .frame(width: 32, alignment: .trailing)
                            }
                        } footer: {
                            NoticeLine(notice: notice)
                        }
                    }
                    .listStyle(.plain)
                }
            }
        }
        .navigationTitle("TOTP")
        .bottomBar {
            if selecting {
                Button { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                    .disabled(selection.isEmpty)
                    .tint(.red)
                Button { exporting = true } label: { Label("Export", systemImage: "square.and.arrow.up") }
                    .disabled(selection.isEmpty)
            }
            Button {
                selecting.toggle()
                selection = []
            } label: {
                Label("Select", systemImage: selecting ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .disabled(totps.isEmpty)
            Button { importing = true } label: { Label("Import TOTP", systemImage: "plus") }
                .accessibilityIdentifier("totp.add")
        }
        .onAppear(perform: loadSeeds)
        .onChange(of: session.secrets) { _, _ in loadSeeds() }
        .sheet(isPresented: $importing) { TotpImportSheet(session: session) }
        .sheet(isPresented: $exporting) {
            TotpExportSheet(entries: totps.filter { selection.contains($0.id) }.compactMap { secret in
                guard let seed = try? session.content(of: secret) else { return nil }
                return TotpCodec.Entry(label: secret.title, seed: seed)
            })
        }
        .confirmationDialog("Delete \(String(selection.count)) TOTP codes?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                do {
                    try session.removeSecrets(Array(selection))
                    selection = []
                    selecting = false
                } catch {
                    notice = .error(error)
                }
            }
        }
    }

    private func card(_ secret: SafeSecret, now: Int64) -> some View {
        let code = seeds[secret.id].map { Totp.generate(secret: $0, unixTime: now) }
        let shown = revealed.contains(secret.id)
        return HStack(spacing: 12) {
            // Tapping the code copies it, shown or not, as on Android.
            Button {
                if selecting {
                    if selection.contains(secret.id) { selection.remove(secret.id) } else { selection.insert(secret.id) }
                } else if let code {
                    copyToClipboard(code)
                    copied = secret.id
                    Task {
                        try? await Task.sleep(for: .seconds(1.2))
                        if copied == secret.id { copied = nil }
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    if selecting {
                        Image(systemName: selection.contains(secret.id) ? "checkmark.square.fill" : "square")
                            .foregroundStyle(selection.contains(secret.id) ? Color.accentColor : Color.secondary)
                            .imageScale(.large)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(secret.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Text(code == nil ? "— — —" : shown ? Self.spaced(code!) : "••• •••")
                            .font(.system(size: 34, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: copied == secret.id ? "checkmark.circle.fill" : "doc.on.doc")
                        .foregroundStyle(copied == secret.id ? Color.green : Color.secondary)
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .accessibilityIdentifier("totp.\(secret.title)")
            if !selecting {
                Button {
                    if shown { revealed.remove(secret.id) } else { revealed.insert(secret.id) }
                } label: {
                    Image(systemName: shown ? "eye" : "eye.slash")
                        .imageScale(.large)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.secondary)
                .accessibilityLabel(shown ? "Hide" : "Show")
                .accessibilityIdentifier("totp.eye.\(secret.title)")
            }
        }
    }

    private static func spaced(_ code: String) -> String {
        guard code.count == 6 else { return code }
        return code.prefix(3) + " " + code.suffix(3)
    }

    /// Decrypts each seed once, not once a second.
    private func loadSeeds() {
        var loaded: [String: Data] = [:]
        for secret in totps {
            if let known = seeds[secret.id] {
                loaded[secret.id] = known
            } else if let text = try? session.content(of: secret), let seed = try? TotpCodec.decode(text) {
                loaded[secret.id] = seed
            }
        }
        seeds = loaded
    }
}

/// Add codes from what an authenticator setup page shows: its QR code, the
/// `otpauth://` URI behind it, a `{secret, label}` JSON, or the bare seed.
struct TotpImportSheet: View {
    let session: SafeSession
    @Environment(\.dismiss) private var dismiss

    @State private var source = ""
    @State private var title = ""
    @State private var notice: Notice?

    private var parsed: Result<[TotpCodec.Entry], Error> {
        Result { try TotpCodec.parse(source) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import TOTP").font(.title3.bold())
            Text("Paste an otpauth:// URI, a {secret, label} JSON, or a bare Base32 seed.")
                .font(.callout)
                .foregroundStyle(.secondary)
            InputBox(label: String(localized: "TOTP source"), text: $source, maxLines: 6)
            PlainField(label: String(localized: "Title (overrides parsed label)"), text: $title)
            if !source.isEmpty {
                switch parsed {
                case .success(let entries):
                    Text("\(String(entries.count)) codes found").font(.callout).foregroundStyle(.secondary)
                case .failure(let error):
                    Text(String(describing: error)).font(.callout).foregroundStyle(.red)
                }
            }
            NoticeLine(notice: notice)
        }
        .padding(16)
        .sheetFrame(width: 520)
        .bottomBar {
            Button { save() } label: { Label("Save", systemImage: "checkmark") }
                .disabled((try? parsed.get()) == nil)
                .accessibilityIdentifier("totp.save")
        }
    }

    private func save() {
        guard let entries = try? parsed.get() else { return }
        let override = title.trimmingCharacters(in: .whitespaces)
        do {
            for entry in entries {
                let name = !override.isEmpty && entries.count == 1 ? override
                    : entry.label.isEmpty ? (override.isEmpty ? "TOTP" : override) : entry.label
                try session.saveSecret(title: name, type: SecretKind.totp.rawValue, memo: "", content: entry.seed)
            }
            dismiss()
        } catch {
            notice = .error(error)
        }
    }
}

/// Seeds leave in the clear, in the two forms other authenticators read:
/// wrapping them in a password would only stop them being imported.
struct TotpExportSheet: View {
    let entries: [TotpCodec.Entry]

    private enum Format: String, CaseIterable {
        case otpauth = "otpauth://"
        case json = "JSON"
    }

    @State private var format: Format = .otpauth

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Export TOTP").font(.title3.bold())
                Label("These seeds are not encrypted: whoever has them can make your codes.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                ChoiceChips("Format", selection: $format)
                OutputBox(
                    label: String(localized: "\(String(entries.count)) codes"),
                    text: format == .otpauth
                        ? entries.map(TotpCodec.otpauth).joined(separator: "\n")
                        : TotpCodec.json(entries),
                    fileName: format == .otpauth ? "totp.txt" : "totp.json"
                )
            }
            .padding(16)
        }
        .sheetFrame(width: 520, height: 560)
        .bottomBar()
    }
}
