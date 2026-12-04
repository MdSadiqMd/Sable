import Foundation

/// The two apps' statements, read into rows: PhonePe's CSV and the text of Google Pay's PDF (as PDFKit hands it
/// over, one field per line). Pure text in, rows out, so the parsers are checked on real files on a Mac.
enum Statements {
    struct Line: Equatable {
        let at: Date
        let amount: Int64
        let isCredit: Bool
        let name: String
        let ref: String
        /// Last digits of the bank account the app used, when the statement says.
        let last4: String?
    }

    private static let ist = TimeZone(identifier: "Asia/Kolkata")!

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = ist
        f.dateFormat = format
        return f
    }
    private static let phonePeTime = formatter("yyyy-MM-dd HH:mm")
    private static let googlePayTime = formatter("dd MMM, yyyy hh:mm a")

    /// "Paid to RAHUL", "Received from X", "Paid - Mobile Recharge", "Bill paid - DTH" -> the payee.
    static func payee(_ details: String) -> String {
        var s = details.trimmingCharacters(in: .whitespaces)
        for prefix in ["Paid to ", "Received from ", "Paid - ", "Bill paid - "] where s.hasPrefix(prefix) {
            s = String(s.dropFirst(prefix.count))
            break
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    // MARK: PhonePe CSV

    /// Header "Date,Time,Transaction Details,Transaction ID,UTR,Transaction Type,Credit/debit instrument,Amount";
    /// a footer of terms follows the rows, so only Debit/Credit rows count.
    static func phonePe(_ text: String) -> [Line] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(
            String.init)
        guard let start = lines.firstIndex(where: { $0.hasPrefix("Date,Time") }) else { return [] }
        let columns = csvFields(lines[start])
        func field(_ row: [String], _ name: String) -> String {
            columns.firstIndex(of: name).flatMap { $0 < row.count ? row[$0] : nil }?.trimmingCharacters(in: .whitespaces) ?? ""
        }
        var out: [Line] = []
        for raw in lines[(start + 1)...] {
            let row = csvFields(raw)
            let type = field(row, "Transaction Type")
            guard type == "Debit" || type == "Credit",
                let at = phonePeTime.date(from: "\(field(row, "Date")) \(field(row, "Time"))"),
                let amount = Money.paise(field(row, "Amount"))
            else { continue }
            let ref = field(row, "UTR").isEmpty ? field(row, "Transaction ID") : field(row, "UTR")
            let instrument = field(row, "Credit/debit instrument")
            let digits = String(instrument.reversed().prefix(while: \.isNumber).reversed())
            out.append(
                Line(
                    at: at, amount: amount, isCredit: type == "Credit", name: payee(field(row, "Transaction Details")), ref: ref,
                    last4: digits.count >= 3 ? String(digits.suffix(4)) : nil))
        }
        return out
    }

    /// One CSV line into fields; quotes wrap fields that hold commas.
    static func csvFields(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var quoted = false
        var iterator = line.makeIterator()
        while let c = iterator.next() {
            switch (c, quoted) {
            case ("\"", _): quoted.toggle()
            case (",", false):
                fields.append(current)
                current = ""
            default: current.append(c)
            }
        }
        fields.append(current)
        return fields
    }

    // MARK: Google Pay PDF text

    /// PDFKit lists each record as six lines: date, time, "Paid to X" / "Received from X", "UPI Transaction ID: n",
    /// "Paid by/to <Bank> 1234", amount. Page headers between records are skipped by looking for the date line.
    static func googlePay(_ text: String) -> [Line] {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        var out: [Line] = []
        var i = 0
        while i + 5 < lines.count {
            let day = lines[i]
            guard day.count == 12, day.dropFirst(2).hasPrefix(" "), day.hasSuffix("20\(day.suffix(2))"),
                let at = googlePayTime.date(from: "\(day) \(lines[i + 1])")
            else {
                i += 1
                continue
            }
            let details = lines[i + 2]
            let isCredit = details.hasPrefix("Received from ")
            let ref = lines[i + 3].replacingOccurrences(of: "UPI Transaction ID:", with: "").trimmingCharacters(in: .whitespaces)
            let bankLine = lines[i + 4]
            let digits = String(bankLine.reversed().prefix(while: \.isNumber).reversed())
            let amountText = lines[i + 5].replacingOccurrences(of: "₹", with: "")
            if (details.hasPrefix("Paid to ") || isCredit), !ref.isEmpty, let amount = Money.paise(amountText) {
                out.append(
                    Line(
                        at: at, amount: amount, isCredit: isCredit, name: payee(details), ref: ref,
                        last4: digits.count >= 3 ? String(digits.suffix(4)) : nil))
                i += 6
            } else {
                i += 1
            }
        }
        return out
    }
}
