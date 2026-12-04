import Foundation

/// A labels file: `{"labels": {"PAYEE KEY": "Food", "ZUDIO": "Shopping", …}}`, category paths with " › "
/// between levels. Files a payee under the category unless you already chose one, and takes it out of Review.
enum PayeeLabels {
    static func read(_ url: URL) -> [String: String]? {
        guard let data = try? Data(contentsOf: url),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let labels = object["labels"] as? [String: String]
        else { return nil }
        return labels
    }

    @discardableResult
    static func apply(_ labels: [String: String]) -> Int {
        let db = Database.shared
        return db.transaction {
            var filed = 0
            for (key, path) in labels {
                let category = db.categoryId(path: path, icon: "square.grid.2x2", color: 0xA3A3A3)
                db.filePayee(key.uppercased(), under: category)
                filed += 1
            }
            return filed
        }
    }
}
