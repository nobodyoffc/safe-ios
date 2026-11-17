import SwiftUI
import FCUI

/// One tile of the home grid.
struct HomeTile: Identifiable, Hashable {
    let id: String
    /// English name; the Chinese one is in `Localizable.strings`.
    let title: String
    let symbol: String
    let route: Route

    /// Safe for Android's tiles, in its order (`activity_home.xml`).
    static let all: [HomeTile] = [
        HomeTile(id: "fidList", title: "FID List", symbol: "person.2", route: .fidList),
        HomeTile(id: "tools", title: "Tools", symbol: "wrench.and.screwdriver", route: .tools),
        HomeTile(id: "convert", title: "Convert", symbol: "arrow.left.arrow.right", route: .convert),
        HomeTile(id: "multisig", title: "Multisig", symbol: "person.3", route: .multisig),
        HomeTile(id: "tx", title: "TX", symbol: "handshake", route: .tx),
        HomeTile(id: "cash", title: "Cash", symbol: "banknote", route: .cash),
        HomeTile(id: "totp", title: "TOTP", symbol: "timer", route: .totp),
        HomeTile(id: "secrets", title: "Secrets", symbol: "lock.doc", route: .secrets),
        HomeTile(id: "myKeys", title: "My Keys", symbol: "key", route: .myKeys),
    ]
}

/// The home screen, laid out as Safe for Android's: the name with scan and
/// settings beside it, the slogan, then the grid.
struct HomeView: View {
    let session: SafeSession
    @Environment(AppState.self) private var appState

    @State private var path: [Route] = []
    @State private var showAbout = false
    @State private var sheet: HomeSheet?
    @State private var confirm: Confirm?
    @State private var notice: Notice?
    @State private var languageNote = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 16), count: 3)

    private enum HomeSheet: String, Identifiable {
        case changePassword, backupKeys, backupSecrets, importKeys, importSecrets
        var id: String { rawValue }
    }

    private enum Confirm: String, Identifiable {
        case clearFirst, clearSecond, removeFirst, removeSecond
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack(path: $path) {
            // The grid sits at the bottom, under the thumb; the header
            // and slogan stay at the top, and a short screen scrolls.
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 24) {
                        header
                        Text("Protect your passwords, keys, secrets and privacy with cryptography")
                            .font(.title3)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        NoticeLine(notice: notice)
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(HomeTile.all) { tile in
                                NavigationLink(value: tile.route) { TileLabel(tile: tile) }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("tile.\(tile.id)")
                            }
                        }
                    }
                    .padding()
                    .frame(maxWidth: 700)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                route.destination(session: session, path: $path)
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .alert("Safe", isPresented: $showAbout) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Safe v\(Self.version) By No1_NrC7\n\nOnly offline data is truly safe. Please keep your device offline. Turn off WIFI, mobile data, Bluetooth, etc.")
        }
        .alert("Language", isPresented: $languageNote) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Safe shows the new language the next time it starts. Swipe Safe away in the app switcher, then open it again.")
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .changePassword: ChangePasswordSheet(session: session)
            case .backupKeys: ExportKeysSheet(session: session, keys: session.signingKeys)
            case .backupSecrets: ExportSecretsSheet(session: session, secrets: session.secrets)
            case .importKeys: ImportKeysSheet(session: session)
            case .importSecrets: ImportSecretsSheet(session: session)
            }
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(
            get: { confirm != nil }, set: { if !$0 { confirm = nil } }
        ), titleVisibility: .visible, presenting: confirm) { which in
            Button("Yes", role: .destructive) { confirmed(which) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private var header: some View {
        HStack(spacing: 18) {
            Button { showAbout = true } label: {
                Text("Safe")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.about")
            Spacer()
            NavigationLink(value: Route.scan) {
                Image(systemName: "qrcode.viewfinder")
            }
            .accessibilityIdentifier("home.scan")
            .accessibilityLabel("Scan QR code")
            settingsMenu
            Button { appState.lock() } label: {
                Image(systemName: "lock")
            }
            .accessibilityIdentifier("home.lock")
            .accessibilityLabel("Lock")
        }
        .font(.title2)
    }

    /// Android's settings popup, one row per entry and in its order, with
    /// the two settings iOS adds: auto-lock and language.
    private var settingsMenu: some View {
        Menu {
            Button("Change password", systemImage: "key.horizontal") { sheet = .changePassword }
            Button("Backup all keys", systemImage: "square.and.arrow.up") { sheet = .backupKeys }
            Button("Backup all secrets", systemImage: "square.and.arrow.up.on.square") { sheet = .backupSecrets }
            Button("Import keys", systemImage: "square.and.arrow.down") { sheet = .importKeys }
            Button("Import secrets", systemImage: "square.and.arrow.down.on.square") { sheet = .importSecrets }
            Button("Security Guidelines", systemImage: "checkmark.shield") { path.append(.guidelines) }
            Divider()
            Picker(selection: Binding(
                get: { appState.autoLockSeconds }, set: { appState.autoLockSeconds = $0 }
            )) {
                ForEach(AppState.autoLockChoices, id: \.self) { seconds in
                    Text(Self.autoLockLabel(seconds)).tag(seconds)
                }
            } label: {
                Label("Auto-lock", systemImage: "timer")
            }
            .pickerStyle(.menu)
            Picker(selection: Binding(
                get: { AppLanguage.chosen },
                set: { AppLanguage.chosen = $0; languageNote = $0 != AppLanguage.atLaunch }
            )) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.label).tag(language)
                }
            } label: {
                Label("Language", systemImage: "globe")
            }
            .pickerStyle(.menu)
            Divider()
            Button("Clear all data", systemImage: "trash", role: .destructive) { confirm = .clearFirst }
            Button("Remove me", systemImage: "person.crop.circle.badge.xmark", role: .destructive) { confirm = .removeFirst }
        } label: {
            Image(systemName: "gearshape")
        }
        .accessibilityIdentifier("home.settings")
        .accessibilityLabel("Settings")
    }

    private static func autoLockLabel(_ seconds: Int) -> String {
        seconds == 0
            ? String(localized: "Never")
            : String(localized: "After \(String(seconds / 60)) min")
    }

    private var confirmTitle: Text {
        switch confirm {
        case .clearFirst, .removeFirst, nil:
            return Text("You are about to clear all the data of this vault. Are you sure?")
        case .clearSecond, .removeSecond:
            return Text("Cleared data cannot be recovered. Are you sure to clear all data?")
        }
    }

    /// Two confirmations, as on Android. The second dialog is raised after
    /// the first has gone: one presented from inside another's button is
    /// dropped.
    private func confirmed(_ which: Confirm) {
        switch which {
        case .clearFirst:
            Task { @MainActor in confirm = .clearSecond }
        case .removeFirst:
            Task { @MainActor in confirm = .removeSecond }
        case .clearSecond:
            do {
                try session.clearAll()
                notice = .info(String(localized: "All data cleared successfully"))
            } catch {
                notice = .error(error)
            }
        case .removeSecond:
            do {
                try appState.removeCurrentVault()
            } catch {
                notice = .error(error)
            }
        }
    }
}

private struct TileLabel: View {
    let tile: HomeTile

    /// An SF Symbol, or an image of the asset catalog where SF Symbols
    /// has none (the handshake).
    @ViewBuilder private var tileImage: some View {
        if UIImage(systemName: tile.symbol) != nil {
            Image(systemName: tile.symbol)
        } else {
            Image(tile.symbol)
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 40)
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            tileImage
                .font(.system(size: 30))
                .foregroundStyle(Color.accentColor)
                .frame(height: 40)
            Text(LocalizedStringKey(tile.title))
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}
