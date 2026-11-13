import SwiftUI
import UIKit

@main
struct SafeApp: App {

    @State private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Read before anything changes it: the settings menu compares the
        // saved choice against this to know a restart is still owed.
        _ = AppLanguage.atLaunch
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .background(ActivityWatch { [appState] in appState.noteUserActivity() })
                .background(KeyboardDismissOnTap())
                .onChange(of: scenePhase) { _, phase in
                    appState.scenePhaseChanged(to: phase)
                }
        }
    }
}

/// The password screen or the open vault, under a cover whenever the app
/// is not in front.
///
/// The cover is what Android's `FLAG_SECURE` is for: the picture iOS takes
/// for the app switcher would otherwise show whatever key or secret was on
/// screen when the user left.
struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-selfCheck") {
            SelfCheckView()
        } else {
            content
        }
        #else
        content
        #endif
    }

    private var content: some View {
        ZStack {
            if let session = appState.session {
                HomeView(session: session)
                    .id(appState.generation)
            } else {
                PasswordView()
            }
            if scenePhase != .active {
                PrivacyCover()
            }
        }
    }
}

private struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 56))
                    .foregroundStyle(Color.accentColor)
                Text("Safe").font(.largeTitle.bold())
            }
        }
    }
}
