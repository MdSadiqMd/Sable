import SwiftUI

@main
struct SableApp: App {
    @State private var store = Store()
    @State private var lock = AppLock()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                // The cover hides the screen in the app switcher only when the lock is on; otherwise the app is just the app.
                .overlay {
                    if lock.locked || (scenePhase != .active && lock.enabled) { LockCover(lock: lock, active: scenePhase == .active) }
                }
                .environment(store)
                .environment(lock)
                .preferredColorScheme(.dark)
                .tint(Theme.primary)
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        // After an update, messages an older parser couldn't read get another go.
                        Ingest.reparseOutdated()
                        // SMS logged by the Shortcuts action while the app was in the background.
                        store.reload()
                        Reminders.sync()
                        if !Inbox.importDropped(store) {
                            Classify.runOnce()
                            Classify.fileObvious()
                            store.reload()
                        }
                    case .background:
                        lock.lock()
                        store.lockPrivate()
                        Database.shared.checkpoint()
                    default:
                        break
                    }
                }
        }
    }
}
