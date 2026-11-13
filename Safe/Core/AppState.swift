import Foundation
import Observation
import SwiftUI
import FCDomain

/// What the app is showing: the password screen, or an open vault.
///
/// Also owns the two locks. Android's rule — away from the app for fifteen
/// seconds and it asks for the password again — and the Mac's idle timer,
/// which a phone left unlocked on a desk needs just as much.
@MainActor
@Observable
final class AppState {

    /// The open vault, or nil while locked.
    private(set) var session: SafeSession?
    var lastError: String?
    /// Why the vault locked itself. Not an error.
    var lockNotice: String?
    /// Bumped on lock, so sheets and pushed screens of the old session go.
    private(set) var generation = 0

    /// How long the app may sit in the background before it locks.
    static let backgroundTimeout: TimeInterval = 15

    static let autoLockChoices = [60, 300, 900, 1800, 0]
    private static let autoLockKey = "autoLockSeconds"

    /// Seconds without a touch before the vault locks; 0 is never.
    var autoLockSeconds: Int {
        didSet {
            UserDefaults.standard.set(autoLockSeconds, forKey: Self.autoLockKey)
            armAutoLock()
        }
    }

    @ObservationIgnored private var autoLock = AutoLock()
    @ObservationIgnored private var autoLockTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundedAt: Date?

    init() {
        let saved = UserDefaults.standard.object(forKey: Self.autoLockKey) as? Int
        autoLockSeconds = saved ?? 300
    }

    // MARK: - unlock

    /// Opens the vault `password` belongs to.
    func unlock(password: Data) async {
        lastError = nil
        lockNotice = nil
        let found = await Task.detached(priority: .userInitiated) {
            VaultStore.unlock(password: password)
        }.value
        guard let found else {
            lastError = String(localized: "Incorrect password")
            return
        }
        open(entry: found.entry, dek: found.dek, password: password)
    }

    /// Makes a new vault for `password` and opens it.
    func create(password: Data) async {
        lastError = nil
        lockNotice = nil
        let result = await Task.detached(priority: .userInitiated) {
            Result { try VaultStore.create(password: password) }
        }.value
        switch result {
        case .success(let made):
            open(entry: made.entry, dek: made.dek, password: password)
        case .failure(let error):
            lastError = String(describing: error)
        }
    }

    private func open(entry: VaultEntry, dek: Data, password: Data) {
        do {
            session = try SafeSession(entry: entry, dek: dek, password: password)
            armAutoLock()
        } catch {
            lastError = String(describing: error)
        }
    }

    /// Changes the open vault's password.
    func changePassword(old: Data, new: Data) async throws {
        guard let session else { return }
        let vaultId = session.vaultId
        try await Task.detached(priority: .userInitiated) {
            try VaultStore.changePassword(vaultId: vaultId, old: old, new: new)
        }.value
        session.passwordChanged(to: new)
    }

    // MARK: - lock

    func lock(notice: String? = nil) {
        guard session != nil else { return }
        session = nil
        generation += 1
        lockNotice = notice
        lastError = nil
        autoLockTask?.cancel()
        autoLockTask = nil
    }

    /// "Remove me": the open vault, its password and everything in it.
    func removeCurrentVault() throws {
        guard let session else { return }
        let id = session.vaultId
        lock()
        try VaultStore.remove(vaultId: id)
    }

    // MARK: - idle

    func noteUserActivity() {
        guard autoLock.isArmed else { return }
        autoLock.noteActivity()
    }

    private func armAutoLock() {
        autoLockTask?.cancel()
        autoLockTask = nil
        autoLock.setTimeout(seconds: autoLockSeconds > 0 ? autoLockSeconds : nil)
        guard session != nil, autoLock.isArmed else { return }
        autoLockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, let remaining = self.autoLock.remaining() else { return }
                if remaining <= .zero {
                    let minutes = max(1, self.autoLockSeconds / 60)
                    self.lock(notice: String(localized: "Locked after \(String(minutes)) min without activity."))
                    return
                }
                try? await Task.sleep(for: min(remaining, .seconds(5)))
            }
        }
    }

    // MARK: - background

    func scenePhaseChanged(to phase: ScenePhase) {
        switch phase {
        case .background:
            if backgroundedAt == nil { backgroundedAt = Date() }
        case .active:
            if let since = backgroundedAt, session != nil,
               Date().timeIntervalSince(since) >= Self.backgroundTimeout {
                lock(notice: String(localized: "Locked while Safe was in the background."))
            }
            backgroundedAt = nil
        default:
            break
        }
    }
}
