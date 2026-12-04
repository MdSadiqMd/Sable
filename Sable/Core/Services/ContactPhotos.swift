import Contacts
import UIKit

/// Contact photos for the people you pay, matched by the mobile number in their UPI ID (the same match
/// ContactNames uses for names). Loaded once in the background, and only for numbers in your payments, so
/// memory stays at a few small thumbnails.
@Observable
final class ContactPhotos {
    static let shared = ContactPhotos()
    private(set) var byMobile: [String: UIImage] = [:]
    private(set) var byName: [String: UIImage] = [:]
    private var loaded = false

    /// `key` is a UPI ID, payee key or phone number; `name` is the payee's name, for contacts matched by name.
    func image(for key: String?, name: String? = nil) -> UIImage? {
        if let key, !byMobile.isEmpty, let mobile = ContactNames.mobile(in: key), let photo = byMobile[mobile] { return photo }
        guard let name, !byName.isEmpty, let nameKey = SMSParser.payeeKey(vpa: nil, name: name) else { return nil }
        return byName[nameKey]
    }

    /// Safe to call often; does the work once per launch (or again with `force` after access is granted).
    func load(force: Bool = false) {
        guard force || !loaded, ContactNames.allowed else { return }
        loaded = true
        let wanted = Set(Database.shared.payeeVPAs().compactMap(ContactNames.mobile(in:)))
        let wantedNames = Set(Database.shared.payeeNames().compactMap { SMSParser.payeeKey(vpa: nil, name: $0) })
        guard !wanted.isEmpty || !wantedNames.isEmpty else { return }
        Task {
            let (mobiles, names) = await Self.thumbnails(mobiles: wanted, names: wantedNames)
            byMobile = mobiles.compactMapValues(UIImage.init(data:))
            byName = names.compactMapValues(UIImage.init(data:))
        }
    }

    /// One pass over Contacts off the main thread, keeping only thumbnails for numbers and names in your payments.
    @concurrent
    nonisolated private static func thumbnails(mobiles wanted: Set<String>, names wantedNames: Set<String>) async -> (
        [String: Data], [String: Data]
    ) {
        var byMobile: [String: Data] = [:]
        var byName: [String: Data] = [:]
        let keys =
            [CNContactPhoneNumbersKey, CNContactGivenNameKey, CNContactFamilyNameKey, CNContactThumbnailImageDataKey] as [CNKeyDescriptor]
        try? CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
            guard let data = contact.thumbnailImageData else { return }
            for phone in contact.phoneNumbers {
                let last10 = String(phone.value.stringValue.filter(\.isNumber).suffix(10))
                if wanted.contains(last10) { byMobile[last10] = data }
            }
            let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            if let key = SMSParser.payeeKey(vpa: nil, name: name), wantedNames.contains(key) { byName[key] = data }
        }
        return (byMobile, byName)
    }
}
