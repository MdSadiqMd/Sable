import ContactsUI
import UIKit

/// Apple's contact picker. It runs outside the app, so it needs no Contacts permission and Sable only ever
/// sees the people you pick.
final class ContactPicker: NSObject, CNContactPickerDelegate {
    static let shared = ContactPicker()
    private var completion: (([SplitPerson]) -> Void)?

    func pick(_ completion: @escaping ([SplitPerson]) -> Void) {
        self.completion = completion
        let picker = CNContactPickerViewController()
        picker.delegate = self
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        Self.topController()?.present(picker, animated: true)
    }

    // Implementing the plural callback is what turns on multiple selection.
    func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts: [CNContact]) {
        completion?(contacts.map(Self.person))
        completion = nil
    }

    func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
        completion = nil
    }

    private static func person(_ contact: CNContact) -> SplitPerson {
        let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
        let phone = contact.phoneNumbers.first.map { String($0.value.stringValue.filter(\.isNumber).suffix(10)) }
        return SplitPerson(name: name.isEmpty ? (phone ?? "Someone") : name, phone: phone)
    }

    private static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first {
            $0.activationState == .foregroundActive
        }
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
