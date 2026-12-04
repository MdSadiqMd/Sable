import Foundation

/// First-time categories for well-known Indian merchants. Your own choice for a payee always wins,
/// and it's stored in the payee map, so this list only matters the first time you pay someone.
enum Merchants {
    // Category ids match the defaults seeded in Database+Schema.swift (101-103 are Bills subcategories).
    private static let rules: [(Int64, [String])] = [
        (
            1,
            [
                "swiggy", "zomato", "eatsure", "dominos", "mcdonald", "kfc", "pizza", "burger", "cafe", "restaurant",
                "hotel", "dhaba", "bakery", "biryani", "chai ", "tea", "starbucks", "haldiram", "food", "kitchen", "eatery",
                "bistro", "tiffin", "canteen", "mess ", "juice", "sweets", "mithai", "grill", "tandoor", "kebab", "dosa", "idli",
                "bhavan", "udupi", "darshini", "diner", "cuisine", "snacks", "chaat", "chat centre", "shawarma", "momos", "bakers",
                "cakes", "ice cream", "icecream", "ice gola", "coffee", "brew", "barbeque", "bbq", "fries", "subway", "rollsking",
                "parotta", "pastries", "bites", "refreshments", "softy", "cool drink", "soda", "chips", "deluxe", "popcorn",
                "culinary", "popo global", "noodle", "truffles", "qfc", "rfc", "egg rice", "fried rice",
            ]
        ),
        (
            2,
            [
                "blinkit", "zepto", "bigbasket", "bbnow", "instamart", "dmart", "jiomart", "grofers", "supermarket", "kirana", "fresh",
                "egg trading", "rice", "provision", "general store", "g-stores", "mart", "vegetables", "fruits", "dairy", "milk",
            ]
        ),
        (
            3,
            [
                "amazon", "flipkart", "myntra", "ajio", "meesho", "nykaa", "tatacliq", "decathlon", "ikea", "zudio", "trends", "hennes",
                "h&m", "miniso", "lulu", "mall ", "stores", "mobiles", "moblies", "electronics", "apple india", "croma", "reliance digital",
                "bonkers", "chandana brothers", "lifestyle", "pantaloons", "max fashion", "westside", "teevorx", "odio",
            ]
        ),
        (
            4,
            [
                "uber", "ola", "rapido", "namma yatri", "metro", "fastag", "petrol", "fuel", "hpcl", "bpcl", "iocl", "indianoil", "parking",
                "pump", "filling station", "petroleum", "wheeler entry", "car entry", "battery works", "tinkering", "mechanical", "tyres",
                "tyre", "auto works", "motors", "bmtc", "tsrtc", "apsrtc", "ksrtc", "toll", "cab", "cashmycar", "transportation",
            ]
        ),
        // Most specific first: "airtel xstream" is Internet & TV, plain "airtel" is a recharge.
        (103, ["broadband", "fibernet", "hathway", "tata play", "dish tv", "airtel xstream"]),
        (101, ["airtel", "jio", "bsnl", "vodafone", "recharge", "prepaid", "postpaid"]),
        (102, ["electricity", "bescom", "tata power", "adani", "msedcl", "tneb", "torrent power"]),
        (5, ["gas", "water", "bill"]),
        (
            7,
            [
                "netflix", "spotify", "hotstar", "youtube", "prime video", "apple com", "google play", "jiocinema", "sonyliv", "zee5",
                "kilo code", "kiro", "cursor", "openai", "anthropic", "github", "microsoft", "adobe", "notion", "figma", "vercel",
                "twitterinc", "chatgpt", "claude",
            ]
        ),
        (
            8,
            [
                "bookmyshow", "pvr", "inox", "district", "steam", "playstation", "cinemas", "movietime", "productions", "theatre",
                "multiplex",
            ]
        ),
        (
            9,
            [
                "pharmacy", "pharmcy", "pharma", "apollo", "medplus", "1mg", "pharmeasy", "hospital", "clinic", "diagnostic", "netmeds",
                "chemist", "laboratory", "nursing home", "scan", "sonovision", "dental", "medical", "optical",
            ]
        ),
        (
            10,
            [
                "makemytrip", "goibibo", "indigo", "air india", "cleartrip", "ixigo", "irctc", "redbus", "akasa", "oyo", "easy trip",
                "travels", "tours", "lodge",
            ]
        ),
        (
            11,
            [
                "school", "college", "university", "udemy", "coursera", "byju", "unacademy", "jntu", "vidyapeeth", "projects services",
                "technoarete", "skilldzire", "academy", "institute", "tuition", "xerox", "printing", "stationery", "book",
            ]
        ),
        (
            13,
            [
                "zerodha", "groww", "upstox", "mutual fund", "amc", "sip", "nps", "kuvera", "coin", "td payin", "term deposit",
                "fixed deposit",
            ]
        ),
        (16, ["masjid", "mosque", "temple", "church", "trust", "foundation", "donation", "services charges"]),
    ]

    private static let noise = Rx("[^a-z0-9]+")

    static func category(name: String?, vpa: String?, channel: String, isCredit: Bool) -> Int64? {
        if channel == "ATM" { return 14 }
        let text = " " + noise.replacing("\(name ?? "") \(vpa ?? "")".lowercased(), with: " ") + " "
        if isCredit { return ["salary", "payroll", "dognosis", "decentro"].contains { text.contains(" \($0)") } ? 15 : nil }
        // Short words must match whole ("ola" isn't "cola"); longer ones may start a word ("mcdonalds"). A word
        // listed with a trailing space is whole too: "chai " is not Chaitanya, "mess " is not Messi.
        return rules.first { _, words in
            words.contains { text.contains(" \($0)" + ($0.count < 4 ? " " : "")) }
        }?.0
    }
}

extension String {
    /// Bank SMS shout payee names ("AIRTEL PREPAID"); show them in title case ("Airtel Prepaid"). Short words
    /// stay capitalised as likely acronyms ("ACT Fibernet", "SBI"), except common little words. Anything with
    /// a lowercase letter (your own renames, UPI IDs) is left exactly as typed.
    var displayName: String {
        // Statements mask numbers ("XXXXXXXXXX6040", "******1234", "Bank Account XXXXXXX5678"): keep the last
        // digits that tell two apart, drop the noise. Plain character scans: this runs for every row drawn.
        let digitCount = reversed().prefix(while: \.isNumber).count
        if digitCount >= 3 {
            let mask = dropLast(digitCount)
            let tail = suffix(min(4, digitCount))
            if mask.count >= 4, mask.allSatisfy({ $0 == "X" || $0 == "x" }) { return "Account ••\(tail)" }
            if mask.count >= 4, mask.allSatisfy({ $0 == "*" }) { return "Phone ••\(tail)" }
            if mask.count > 13, mask.prefix(13).lowercased() == "bank account ", mask.dropFirst(13).allSatisfy({ "Xx*".contains($0) }) {
                return "Bank account ••\(tail)"
            }
        }
        guard contains(where: \.isLetter), !contains(where: \.isLowercase) else { return self }
        return split(separator: " ", omittingEmptySubsequences: false).map { word -> String in
            let w = String(word)
            if w.count <= 3, !Self.smallWords.contains(w), w.allSatisfy(\.isLetter) { return w }
            return w.prefix(1) + w.dropFirst().lowercased()
        }.joined(separator: " ")
    }

    private static let smallWords: Set<String> = ["THE", "AND", "OF", "FOR", "PVT", "LTD", "CO", "BY", "AT", "IN"]
}
