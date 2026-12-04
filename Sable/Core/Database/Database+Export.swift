import Foundation

extension Database {
    func exportCSV() throws -> URL {
        func cell(_ s: String?) -> String {
            guard let s, !s.isEmpty else { return "" }
            return s.contains(where: { ",\"\n".contains($0) }) ? "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" : s
        }
        let categories = Dictionary(uniqueKeysWithValues: categories().map { ($0.id, $0.name) })
        var csv = "Date,Name,Amount,Direction,Category,Account,Channel,Reference,UPI ID,Kind,Debt,Note\n"
        for t in txns(TxnFilter(limit: Int.max)).reversed() {
            let fields = [
                t.at.formatted(.iso8601), t.name, Money.decimal(t.amount), t.isCredit ? "in" : "out",
                t.categoryId.flatMap { categories[$0] }, t.account, t.channel, t.ref, t.vpa, t.kind.rawValue,
                t.debt ? "yes" : "", t.note,
            ]
            csv += fields.map(cell).joined(separator: ",") + "\n"
        }
        let url = URL.temporaryDirectory.appending(path: "Sable-transactions.csv")
        try csv.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
