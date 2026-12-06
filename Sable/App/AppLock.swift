import LocalAuthentication
import SwiftUI

/// Face ID / passcode lock. Locks when the app goes to the background; the app switcher shows a blank cover.
@Observable
final class AppLock {
    var enabled = UserDefaults.standard.bool(forKey: "lockEnabled") {
        didSet { UserDefaults.standard.set(enabled, forKey: "lockEnabled") }
    }
    private(set) var locked = UserDefaults.standard.bool(forKey: "lockEnabled")

    /// Face ID asks once per return to the app; after a cancel, the Unlock button is the way in
    /// (re-asking on every activation would loop, since the prompt itself deactivates the app).
    var prompted = false

    func lock() {
        guard enabled else { return }
        locked = true
        prompted = false
    }

    func unlock() async {
        let context = LAContext()
        // Device passcode is the fallback, so a failed Face ID never locks you out of your own data.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { locked = false; return }
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock Sable")) == true {
            withAnimation(Theme.quick) { locked = false }
        }
    }

    /// Asks before turning the lock on, so you can't lock yourself out with a broken Face ID setup.
    func setEnabled(_ on: Bool) async {
        guard on else { enabled = false; return }
        let context = LAContext()
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Turn on the lock")) == true {
            enabled = true
        }
    }
}
