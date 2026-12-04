import Foundation

/// Rule-based bank SMS reader: the same text always gives the same result.
/// Anything it can't read goes to Review instead of being guessed. To support new wording,
/// add the sample to ParserCheck/main.swift, fix the rule here, then tap "Re-read all" in the app.
enum SMSParser {
    /// Bump whenever a rule changes. Messages that failed under an older version are read again at launch,
    /// and every stored message records the version that last read it (see the parser log export).
    static let version = 5

    private static let spaces = Rx(#"\s+"#)
    private static let keyNoise = Rx("[^A-Z0-9]+")

    static func parse(_ raw: String, sender: String? = nil, receivedAt: Date) -> ParseResult {
        let text = spaces.replacing(raw, with: " ").trimmingCharacters(in: .whitespaces)
        if let sender {
            if let problem = senderProblem(sender) { return .ignored(problem) }
            // Airtel receipts, wallet nudges and reminders talk about rupees too; only a bank's word counts.
            if bank(fromSender: sender) == nil, bank(in: text) == nil { return .ignored("Not from a bank") }
            // A payment app's own "You have sent…" repeats the bank's SMS, which carries the account.
            if isApp(sender), accountNumber(text).0 == nil { return .ignored("Payment app copy") }
        }
        if promo.matches(text) { return .ignored("Promotional") }
        let bank = sender.flatMap(bank(fromSender:)) ?? bank(in: text)

        // Everything after "Not you? Call ..." is boilerplate full of phone numbers and the word "OTP".
        var core = footer.first(text).flatMap { Range($0.range, in: text) }.map { String(text[..<$0.lowerBound]) } ?? text
        for (reason, rule) in hardIgnores where rule.matches(core) { return .ignored(reason) }
        if mandateWord.matches(core), let event = mandateEvent(core, full: text, receivedAt: receivedAt) { return .mandate(event) }
        for (reason, rule) in softIgnores where rule.matches(core) { return .ignored(reason) }

        // The balance can sit after "Not you?", so read it from the whole text. Then strip balance and
        // card-limit figures so they are never taken as the amount.
        // The loose form ("Avl Bal in A/C *1234 is Rs.X") isn't stripped: it holds the account number.
        let balance = (balanceRule.group(text) ?? balanceLoose.group(text)).flatMap(Money.paise)
        core = limitRule.replacing(balanceRule.replacing(core, with: " "), with: " ")

        let (last4, usesCardNumber) = accountNumber(core)
        let isCard = usesCardNumber && balance == nil  // debit cards report the account balance
        let plain = cardPhrase.replacing(core, with: "card")
        let isCredit: Bool
        switch (debitWords.first(plain)?.range.location, creditWords.first(plain)?.range.location) {
        case let (d?, c?): isCredit = c < d
        case (nil, _?): isCredit = true
        case (_?, nil): isCredit = false
        case (nil, nil):
            if let balance, let last4 {
                return .balance(BalanceUpdate(bank: bank, last4: last4, balance: balance, at: txnDate(core, receivedAt: receivedAt)))
            }
            for (reason, rule) in notices where rule.matches(text) { return .ignored(reason) }
            return .unrecognized("No debit or credit word")
        }

        guard let amountText = currencyAmount.group(core) ?? bareAmount.group(core),
            let amount = Money.paise(amountText), amount > 0
        else {
            if let foreign = foreignAmount.group(core) {
                return .unrecognized("Foreign currency (\(foreign.uppercased())). Add it by hand in rupees.")
            }
            for (reason, rule) in notices where rule.matches(text) { return .ignored(reason) }
            return .unrecognized("No amount")
        }

        let vpa = vpaRule.group(core)?.lowercased()
        var name = (isCredit ? creditNames : debitNames).lazy.compactMap { firstValidName($0, in: core) }.first
        if name == nil, let digits = toAccount.group(core) { name = "A/c ••\(digits.suffix(4))" }

        var kind = TxnKind.normal
        if cardBill.matches(core) {
            kind = .transfer
            if name == nil { name = "Card bill payment" }
        } else if isCredit, refundWord.matches(core) {
            kind = .refund
        }

        let ref = [slashRef, upiRef, transferRef, labelledRef].lazy
            .compactMap { $0.group(core) }
            .first { $0.count >= 6 && $0.contains(where: \.isNumber) }
            .map { $0.uppercased() }
        let channel = channel(in: text, isCard: isCard, hasVPA: vpa != nil)
        let mandateKey =
            !isCredit && (channel == "Autopay" || mandateWord.matches(core))
            ? umnRule.group(core)?.lowercased() ?? payeeKey(vpa: vpa, name: name) ?? "autopay:\(last4 ?? "")"
            : nil

        return .txn(
            ParsedTxn(
                amount: amount, isCredit: isCredit, bank: bank, last4: last4, isCard: isCard, creditCard: creditCardWord.matches(text),
                channel: channel, ref: ref, name: name, vpa: vpa, date: txnDate(core, receivedAt: receivedAt),
                balance: balance, kind: kind, mandateKey: mandateKey
            ))
    }

    /// Stable key for the rename and category map: the UPI ID, or the merchant name in capitals.
    static func payeeKey(vpa: String?, name: String?) -> String? {
        if let vpa { return vpa.lowercased() }
        guard let name else { return nil }
        let key = keyNoise.replacing(name.uppercased(), with: " ").trimmingCharacters(in: .whitespaces)
        return key.isEmpty ? nil : key
    }

    /// Indian bank alerts come from DLT headers like "AX-HDFCBK-S". A phone number is never a bank,
    /// and a "-P" suffix marks promotions.
    static func senderProblem(_ sender: String) -> String? {
        let s = sender.trimmingCharacters(in: .whitespaces)
        if s.filter(\.isNumber).count >= 10, s.allSatisfy({ $0.isNumber || "+-() ".contains($0) }) {
            return "Sent from a phone number, not a bank"
        }
        if s.uppercased().hasSuffix("-P") { return "Promotional sender" }
        return nil
    }

    private static func mandateEvent(_ s: String, full: String, receivedAt: Date) -> MandateEvent? {
        let kind: MandateEvent.Kind
        if futureDebit.matches(s) {
            kind = .upcoming
        } else if mandateCancelled.matches(s) {
            kind = .cancelled
        } else if mandatePaused.matches(s) {
            kind = .paused
        } else if mandateResumed.matches(s) {
            kind = .resumed
        } else if mandateCreated.matches(s) {
            kind = .created
        } else {
            return nil
        }  // an AutoPay charge: parsed as a transaction

        let amount = (currencyAmount.group(s) ?? mandateAmount.group(s)).flatMap(Money.paise)
        let name = [mandateTowards, mandateFor, mandateForStarting, mandateMerchant].lazy.compactMap { firstValidName($0, in: s) }.first
        let last4 = accountNumber(s).0
        let id = umnRule.group(s) ?? mandateId.group(s)
        var due: Date?
        if kind == .upcoming, let day = smsDay(s) { due = Calendar.current.date(from: withTime(day, s)) }
        return MandateEvent(
            kind: kind,
            key: id?.lowercased() ?? payeeKey(vpa: nil, name: name) ?? "autopay:\(last4 ?? "")-\(amount ?? 0)",
            name: name ?? "AutoPay", amount: amount, frequency: frequencyRule.group(s)?.lowercased(),
            bank: bank(in: full), last4: last4, due: due,
            at: kind == .upcoming ? receivedAt : txnDate(s, receivedAt: receivedAt)
        )
    }

    private static func accountNumber(_ s: String) -> (String?, Bool) {
        let account = [creditedToAccount, accountNo, bankAccount].compactMap { $0.first(s) }.min { $0.range.location < $1.range.location }
        let card = cardNo.first(s)
        let useCard = card.map { c in account.map { c.range.location < $0.range.location } ?? true } ?? false
        if let m = useCard ? card : account, let digits = capture(m, 1, s) { return (String(digits.suffix(4)), useCard) }
        if walletWord.matches(s) { return ("Wallet", false) }
        return (nil, false)
    }

    private static func firstValidName(_ rule: Rx, in s: String) -> String? {
        for m in rule.all(s) {
            // "your account XXX319" or "card" is noise; "DECENTRO TECH ESCROW ACCOUNT" is a name that happens to end
            // in a noise word. A noise word leading, or anywhere in a one- or two-word capture, rejects it.
            guard let n = capture(m, 1, s)?.trimmingCharacters(in: CharacterSet(charactersIn: " .-")), n.count >= 2, !notAName.matches(n)
            else { continue }
            let words = n.split(separator: " ")
            if weakNoise.matches(String(words.first ?? "")) || (words.count <= 2 && weakNoise.matches(n)) { continue }
            return n
        }
        return nil
    }

    static func isApp(_ sender: String) -> Bool {
        let parts = sender.uppercased().split(separator: "-")
        let header = parts.count >= 2 ? parts[1] : parts.first ?? ""
        return appSenders.contains { header.hasPrefix($0) }
    }

    /// The bank behind a DLT header: "AX-CANBNK-S" is Canara whatever banks the text goes on to name
    /// (a NEFT credit names the payer's bank first).
    static func bank(fromSender sender: String) -> String? {
        let parts = sender.uppercased().split(separator: "-")
        let header = parts.count >= 2 ? parts[1] : parts.first ?? ""
        return senderBanks.first { header.hasPrefix($0.0) }?.1
    }

    private static func bank(in text: String) -> String? {
        let s = vpaRule.replacing(text, with: " ")
        return banks.compactMap { name, rule in rule.first(s).map { (name, $0.range.location) } }
            .min { $0.1 < $1.1 }?.0
    }

    private static func channel(in text: String, isCard: Bool, hasVPA: Bool) -> String {
        if let hit = channels.first(where: { $0.1.matches(text) }) { return hit.0 }
        if hasVPA { return "UPI" }
        return isCard ? "Card" : "Bank"
    }
}
