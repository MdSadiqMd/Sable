import SwiftUI

/// A bank or wallet's logo in a circle, from Resources/Assets.xcassets/Banks (named after the parser's bank
/// names: "Bank of Baroda" -> bank-of-baroda). Banks without a bundled logo show their initials instead.
struct BankLogo: View {
    let bank: String
    var size: CGFloat = 40

    var body: some View {
        if let logo = UIImage(named: "Banks/" + bank.lowercased().replacingOccurrences(of: " ", with: "-")) {
            Image(uiImage: logo)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .clipShape(.circle)
        } else if bank == "Cash" {
            Image(systemName: "banknote.fill")
                .font(.system(size: size * 0.4, weight: .medium))
                .foregroundStyle(Theme.success)
                .frame(width: size, height: size)
                .background(Color.white.opacity(0.07), in: .circle)
        } else {
            Avatar(name: bank, size: size)
        }
    }
}
