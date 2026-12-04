import Foundation

/// A one-off filing of payees that statements and SMS left uncategorised, plus the standing rules in fileObvious:
/// 1. anything to Ibraheem is a loan repayment; anything from him is for personal use;
/// 2. names that read like restaurants (and other known merchants) get their category;
/// 3. people paid only ₹20–300 a time, who aren't contacts or merchants, are auto and cab fares: Commute.
/// Later payments to the same payees follow the payee's category like any other.
enum Classify {
    private static let doneKey = "classify.pass1"

    static func runOnce() {
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        let db = Database.shared
        db.transaction {
            // Housekeeping first: payments to your own accounts are transfers; the salon category joins Personal use.
            db.markOwnAccountTransfers()
            db.run(
                "UPDATE categories SET name = 'Personal use', icon = 'person.crop.circle' WHERE name = 'Personal care' AND NOT EXISTS (SELECT 1 FROM categories WHERE name = 'Personal use')"
            )
            let loan = Database.loanCategory
            let personal = db.categoryId(path: "Personal use", icon: "person.crop.circle", color: 0xA78BFA)
            for key in db.payeesNamed(like: "IBRAHEEM") {
                db.setPayeeCategory(key, loan)
                db.setCategory(personal, forCreditsOf: key)
            }
        }
        UserDefaults.standard.set(true, forKey: doneKey)
        fileObvious()
    }

    /// The filing that needs no judgement, run on every open and after every import, so nothing obvious waits:
    /// names that read like known merchants get their category; people paid only ₹20–300 a time, with nothing
    /// ever coming back, are auto and cab fares (Commute), however often you ride with them. A contact found later
    /// takes precedence over a Commute filing (see markContact). Idempotent and cheap: uncategorised payees only.
    static func fileObvious() {
        let db = Database.shared
        db.transaction {
            for payee in db.uncategorisedPayees() {
                if let category = Merchants.category(name: payee.name, vpa: payee.vpa, channel: "UPI", isCredit: false) {
                    db.filePayee(payee.key, under: category)
                }
            }
            for key in db.fareLikePayees(low: 2000, high: 30000) { db.filePayee(key, under: 4) }
        }
    }
}
