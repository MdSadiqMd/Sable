import Foundation
import LocalAuthentication
import Security

/// Asks for the phone's passcode (its screen-lock code) and nothing else: no Face ID, not even as a first try.
/// iOS has no "passcode only" LocalAuthentication policy, so this uses the documented route: a tiny Keychain
/// item guarded by `.devicePasscode`; reading it makes iOS show its own passcode sheet. The item holds no data.
enum DevicePasscode {
    nonisolated private static var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.sadiq.sable.passcode",
            kSecAttrAccount as String: "gate",
        ]
    }

    /// True once the passcode is entered; also true on a phone with no passcode, which has no lock to keep.
    static func confirm(reason: String) async -> Bool {
        guard LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return true }
        #if targetEnvironment(simulator)
            // The Simulator has no Secure Enclave and doesn't enforce Keychain access control, so the gate below
            // would open without asking. It falls back to the system check there (testing only) so nothing
            // unlocks unasked; on an iPhone the passcode gate below is the only path.
            return (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true
        #else
            return await check(reason: reason)
        #endif
    }

    // Keychain reads block until the user answers the sheet, so this runs off the main thread.
    @concurrent
    nonisolated private static func check(reason: String) async -> Bool {
        if let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .devicePasscode, nil) {
            // Adding doesn't prompt; an existing gate returns errSecDuplicateItem, which is fine.
            var add = item
            add[kSecValueData as String] = Data([1])
            add[kSecAttrAccessControl as String] = access
            SecItemAdd(add as CFDictionary, nil)
        }
        let context = LAContext()
        context.localizedReason = reason
        var read = item
        read[kSecReturnData as String] = true
        read[kSecUseAuthenticationContext as String] = context
        return SecItemCopyMatching(read as CFDictionary, nil) == errSecSuccess
    }
}
