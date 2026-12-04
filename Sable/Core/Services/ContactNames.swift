import Contacts

/// Recognises the people you pay: UPI IDs like 9876543210@ybl get the name of the iPhone contact with that number.
/// PhonePe and Google Pay read the same Contacts, so names match what those apps show.
enum ContactNames {
    static var allowed: Bool {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        return status == .authorized || status == .limited
    }

    static func requestAccess() async -> Bool {
        (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
    }

    /// Finds payees who are in your contacts, by the mobile number in their UPI ID or by their full name, names
    /// them after the contact and files them under Contacts. Never overwrites a name or category you set.
    /// Returns how many payees matched.
    @discardableResult
    static func matchAll() -> Int {
        guard allowed else { return 0 }
        let db = Database.shared
        let payees = db.payeesToMatch()
        guard !payees.isEmpty else { return 0 }

        var byMobile: [String: String] = [:]
        var fullNames: Set<String> = []
        let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactPhoneNumbersKey] as [CNKeyDescriptor]
        try? CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
            let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            guard !name.isEmpty else { return }
            for phone in contact.phoneNumbers { byMobile[String(phone.value.stringValue.filter(\.isNumber).suffix(10))] = name }
            // One-word names ("Ravi") match too many shops to trust; first and last name together are specific.
            if let key = SMSParser.payeeKey(vpa: nil, name: name), key.contains(" ") { fullNames.insert(key) }
        }

        var matched = 0
        for payee in payees {
            // Statements sometimes print a UPI ID without its "@" ("9876543210ptyes"), so the key is checked too.
            let contactName = ((payee.vpa ?? payee.name).flatMap(mobile(in:)) ?? mobile(in: payee.key)).flatMap { byMobile[$0] }
            let sameName = payee.name.flatMap { SMSParser.payeeKey(vpa: nil, name: $0) }.map(fullNames.contains) ?? false
            guard contactName != nil || sameName else { continue }
            if let contactName, !payee.named { db.addPayeeNameIfMissing(payee.key, contactName) }
            db.markContact(payee.key)
            matched += 1
        }
        return matched
    }

    /// "919876543210@ybl" or "9876543210-2@axl" -> "9876543210". Indian mobiles start with 6-9.
    static func mobile(in vpa: String) -> String? {
        mobileRule.group(String(vpa.prefix { $0 != "@" }), 0).map { String($0.suffix(10)) }
    }

    private static let mobileRule = Rx(#"^(?:\+?91)?[6-9][0-9]{9}(?![0-9])"#)
}
