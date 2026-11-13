import SwiftUI
import FCUI

/// Every screen that is pushed: the nine tiles, the header's scan, and the
/// screens those lead to.
enum Route: Hashable {
    case fidList, tools, convert, multisig, tx, cash, totp, secrets, myKeys
    case scan, guidelines
    case createTx, createMultisigTx, buildMultisigTx, pendingTxs
    /// With the document to sign, or empty to paste one.
    case signTx(String)

    @MainActor @ViewBuilder
    func destination(session: SafeSession, path: Binding<[Route]>) -> some View {
        switch self {
        case .fidList: FidListView(session: session)
        case .tools: ToolsView(session: session)
        case .convert: ConvertView(session: session)
        case .multisig: MultisigView(session: session, path: path)
        case .tx: TxHubView(session: session)
        case .cash: CashView(session: session)
        case .totp: TotpView(session: session)
        case .secrets: SecretsView(session: session)
        case .myKeys: MyKeysView(session: session)
        case .scan: ScanView()
        case .guidelines: GuidelinesView()
        case .createTx: CreateTxView(session: session, multisig: false, path: path)
        case .createMultisigTx: CreateTxView(session: session, multisig: true, path: path)
        case .buildMultisigTx: BuildMultisigTxView(session: session)
        case .pendingTxs: PendingTxsView(session: session)
        case .signTx(let json): SignTxView(session: session, initial: json)
        }
    }
}

/// The QR workbench: scan with the camera or from a picture, edit, and
/// make codes. Android's `QrCodeActivity`.
struct ScanView: View {
    @State private var content = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                QrWorkbenchView(content: $content)
                Text("Long content is split into \(String(QrCoder.defaultCapacity))-byte QR codes; scanning appends each code, so a text split across several codes comes back whole.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("QR Code")
        .bottomBar()
    }
}

/// Android's Security Guidelines article.
struct GuidelinesView: View {
    static let items: [LocalizedStringKey] = [
        "Keep the device offline at all times, meaning it should not be connected to any other devices via cables, mobile networks, Wi-Fi, Bluetooth, NFC, or any other means.",
        "Ensure that private keys and passphrases are never leaked or lost. A passphrase can always generate a private key, but a private key cannot be used to derive a passphrase.",
        "When displaying private keys or passphrases on the screen, make sure the surroundings are secure, with no one watching or any cameras recording.",
        "It is recommended to use an offline QR code scanning device for physical backup of private keys and passphrases, with at least two separate backups stored in different locations and regularly checked.",
        "If this device is lost or suspected to be compromised, immediately transfer assets to a secure address using a backup private key.",
        "When generating a private key from a passphrase, the passphrase should be as long and complex as possible, containing multiple types of characters. Do not use famous quotes or poems. Remember, you are up against hackers worldwide with immense computing power and advanced skills.",
        "When generating a private key from a passphrase, choose Argon2id: it is slow and memory-hard, so every guess costs an attacker time and memory. SHA-256 is fast and offers no protection against brute-force attacks; use it only for compatibility with existing SHA-256-derived keys. Never test an asset-storing passphrase online.",
        "You can generate a private key on a secure and trusted external device and import it into the system via scanning or manual entry. The security of this step depends on the source of the private key and your operational precautions.",
        "Mnemonics add complexity to private key security strategies; therefore, this system does not support mnemonic phrases. You can import a private key exported from a third-party device instead.",
        "Once again: Private keys and passphrases must never be leaked or lost, and the device must remain offline. This is the core purpose of this system.",
        "This application does not connect to the internet or collect any user or application data; therefore, it is not responsible for any data leaks. Users must ensure the security of their devices.",
    ]

    var body: some View {
        PaneScroll {
            ForEach(Array(Self.items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(String(index + 1)).")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 28, alignment: .trailing)
                    Text(item)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .navigationTitle("Security Guidelines")
        .bottomBar()
    }
}
