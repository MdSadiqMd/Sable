import Foundation

/// Bank details you keep for an account. Stored sealed (see Vault), opened only on screen after Face ID.
struct BankDetails: Codable, Equatable {
    var holder = ""
    var number = ""
    var ifsc = ""
    var branch = ""
    var customerId = ""
    var upi = ""
    var note = ""

    var isEmpty: Bool { self == BankDetails() }
}

extension Database {
    func bankDetails(_ accountId: Int64) -> BankDetails? {
        guard let sealed = query("SELECT sealed FROM account_secrets WHERE account_id = ?", accountId, row: { $0.text(0) }).first,
            let key = Vault.key(), let plain = try? Vault.open(sealed, key: key)
        else { return nil }
        return try? JSONDecoder().decode(BankDetails.self, from: plain)
    }

    /// False when the details couldn't be sealed (no Keychain key); nothing is written in that case.
    @discardableResult
    func saveBankDetails(_ details: BankDetails, for accountId: Int64) -> Bool {
        if details.isEmpty { return run("DELETE FROM account_secrets WHERE account_id = ?", accountId) }
        guard let key = Vault.key(), let plain = try? JSONEncoder().encode(details), let sealed = try? Vault.seal(plain, key: key) else {
            return false
        }
        return run(
            "INSERT INTO account_secrets(account_id, sealed) VALUES(?, ?) ON CONFLICT(account_id) DO UPDATE SET sealed = excluded.sealed",
            accountId, sealed)
    }
}
