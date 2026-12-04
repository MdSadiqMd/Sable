import CoreImage.CIFilterBuiltins
import UIKit

/// UPI payment links and QR codes, the NPCI `upi://pay` format every UPI app understands. Free, offline, and no
/// payment gateway: the link only pre-fills the payer's app. Sable learns the payment happened from the bank SMS.
enum UPILink {
    /// Your UPI ID and name, shown on requests you send. Set once in Settings.
    static var myID: String { UserDefaults.standard.string(forKey: "upiID")?.trimmingCharacters(in: .whitespaces) ?? "" }
    static var myName: String { UserDefaults.standard.string(forKey: "upiName")?.trimmingCharacters(in: .whitespaces) ?? "" }

    private static let shape = Rx(#"^[A-Za-z0-9._-]{2,}@[A-Za-z][A-Za-z0-9]{1,}$"#)
    static func isValid(_ vpa: String) -> Bool { shape.matches(vpa) }

    /// upi://pay?pa=…&pn=…&am=…&cu=INR&tn=…  `am` fixes the amount so the payer can't mistype it.
    static func payURL(to vpa: String, name: String, amount: Int64?, note: String, scheme: String = "upi://pay") -> URL? {
        guard isValid(vpa), var components = URLComponents(string: scheme) else { return nil }
        components.queryItems = [
            URLQueryItem(name: "pa", value: vpa),
            URLQueryItem(name: "pn", value: name.isEmpty ? vpa : name),
            amount.map { URLQueryItem(name: "am", value: Money.decimal($0)) },
            URLQueryItem(name: "cu", value: "INR"),
            URLQueryItem(name: "tn", value: String(note.prefix(50))),
        ].compactMap { $0 }
        return components.url
    }

    /// Apps you can pay from on this iPhone. iOS gives `upi://` to whichever app claimed it, so Sable opens
    /// the app you pick through its own scheme instead.
    enum App: String, CaseIterable, Identifiable {
        case googlePay = "Google Pay"
        case phonePe = "PhonePe"
        case paytm = "Paytm"
        case any = "Other UPI app"

        var id: String { rawValue }
        var scheme: String {
            switch self {
            case .googlePay: "gpay://upi/pay"
            case .phonePe: "phonepe://pay"
            case .paytm: "paytmmp://pay"
            case .any: "upi://pay"
            }
        }
    }

    /// Opens the chosen app with the payment filled in. Returns false when the app isn't installed.
    @discardableResult
    static func pay(_ app: App, to vpa: String, name: String, amount: Int64, note: String) async -> Bool {
        guard let url = payURL(to: vpa, name: name, amount: amount, note: note, scheme: app.scheme) else { return false }
        return await UIApplication.shared.open(url)
    }

    /// A QR code for the link, black on white with a quiet zone so every UPI scanner reads it.
    static func qrCode(for url: URL, size: CGFloat = 600) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let padded = scaled.composited(over: CIImage(color: .white).cropped(to: scaled.extent.insetBy(dx: -size * 0.08, dy: -size * 0.08)))
        guard let cg = CIContext().createCGImage(padded, from: padded.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// The message sent with a request: amount, what it's for, the link, and a pointer to the QR.
    static func requestMessage(to person: String, amount: Int64, title: String, url: URL) -> String {
        let first = person.split(separator: " ").first.map(String.init) ?? person
        return """
            Hi \(first), your share for \(title) is \(Money.format(amount)).
            Pay on UPI: \(url.absoluteString)
            Or scan the QR code with any UPI app.
            """
    }
}
