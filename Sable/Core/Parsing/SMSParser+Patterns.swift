import Foundation

/// Every rule the parser uses. All patterns are case-insensitive (see Rx).
extension SMSParser {
    static let footer = Rx(
        #"\b(?:not you|not u\b|if not (?:you|u|done)|call\s*[0-9]|call us|sms block|to block|report fraud|dial\s*[0-9]+ to|to report cyber|for dispute|never share|do not share|for any quer|cheque deposits|t&c|click (?:here|to))"#
    )
    static let promo = Rx(
        #"\b(?:upto|up to) (?:rs\.?|inr|₹)|pre-?approved|apply now|know more|limited period|limited time|offer ends|exclusive offer|you are eligible|eligible for|get (?:a|an|instant) (?:personal )?loan|congratulations|congrats|lucky draw|activate now|cashback!|zero balance|open a .{0,30}account|voucher|claim now|lifetime.free|rupay credit card|credit card .{0,40}(?:facility|apply|avail|offer|enabled)|secure your future|best deposit rates"#
    )

    static let hardIgnores: [(String, Rx)] = [
        ("OTP", Rx(#"\botp\b|one[- ]time password|verification code|\bcvv\b"#)),
        ("Safety notice", Rx(#"\bnever share\b|\bdo not share\b"#)),
        ("Failed", Rx(#"\b(?:declined|failed|unsuccessful|could not be (?:processed|completed)|rejected)\b"#)),
        ("Payment request", Rx(#"\bhas requested\b|\bcollect request\b|\bpayment request\b|\bapprove\b"#)),
    ]
    static let futureDebit = Rx(
        #"\bwill be (?:auto[- ]?)?(?:debited|deducted|charged|processed|presented|paid)\b|\bdue for (?:debit|deduction)\b|\bscheduled (?:for|on)\b|\bupcoming\b|\bpre-?debit\b"#
    )
    static let softIgnores: [(String, Rx)] = [
        ("Future debit", futureDebit),
        (
            "Payment due",
            Rx(
                #"\b(?:is|are) due\b|\bdue (?:date|on|by|amount)\b|\bmin(?:imum)?\.? (?:amt |amount )?(?:due|of)\b|\btotal (?:amt |amount )?due\b|\boverdue\b"#
            )
        ),
        ("Statement or bill", Rx(#"\bstatement\b.{0,60}?\b(?:sent|generated|ready)\b|\bbill\b.{0,60}?\b(?:is|has been) generated\b"#)),
        ("Not a transaction", Rx(#"\brequest is registered\b|\bis registered\b|\bregistration (?:is )?successful\b"#)),
    ]

    static let mandateWord = Rx(#"\b(?:mandate|e-?mandate|auto[- ]?pay|auto[- ]?debit(?:ed)?|standing instruction|nach|ecs|umn|umrn|si)\b"#)
    static let mandateCreated = Rx(#"\b(?:created|registered|set ?up|activated|modified|updated|is now active|auto ?pay active)\b"#)
    static let mandateCancelled = Rx(#"\b(?:cancel(?:l?ed)?|revoked|deleted|deactivated|stopped|terminated)\b"#)
    static let mandatePaused = Rx(#"\b(?:paused|suspended|on hold)\b"#)
    static let mandateResumed = Rx(#"\b(?:resumed|unpaused|re-?activated)\b"#)
    static let mandateAmount = Rx(#"\bfor\s+([0-9][0-9,]*(?:\.[0-9]+)?)\s+from\b"#)
    static let umnRule = Rx(#"\bum(?:r)?n\b\s*[-:#]?\s*([a-z0-9][a-z0-9._-]*@[a-z0-9]+|[a-z0-9]{8,})"#)
    static let mandateId = Rx(#"\bmandate id\s*[-:#]?\s*([a-z0-9]{4,})"#)
    static let frequencyRule = Rx(#"\b(daily|weekly|fortnightly|monthly|quarterly|half[- ]yearly|yearly|annually|as presented)\b"#)

    static let balanceRule = Rx(
        #"\b(?:(?:avl|avail|available|avbl|aval|clr|clear|closing|total|remaining|updated|current|a/c)\.?\s*)?(?:[a-z]+\s+wallet\s+)?(?:bal|balance)\b\.?\s*(?:is|:|-)?\s*(?:rs|inr|₹)?\s*[.:]?\s*([0-9][0-9,]*(?:\.[0-9]+)?)"#
    )
    static let balanceLoose = Rx(
        #"\b(?:avl|avail|available|avbl)\.?\s*bal(?:ance)?\b.{0,50}?\bis\s*(?:rs|inr|₹)\.?\s*([0-9][0-9,]*(?:\.[0-9]+)?)"#)
    static let limitRule = Rx(
        #"\b(?:(?:avl|avail|available|total)\.?\s*)?(?:credit\s*)?(?:lmt|limit)\b\.?\s*(?:is|:|-)?\s*(?:rs|inr|₹)?\s*[.:]?\s*[0-9][0-9,]*(?:\.[0-9]+)?"#
    )

    static let cardPhrase = Rx(#"\b(?:debit|credit)\s+card\b"#)
    static let debitWords = Rx(
        // "Dr. INR 811.99": Canara's wording since June 2026. Only before an amount, so "Dr. Reddy" stays a name.
        #"\b(?:debited|debit|spent|sent|paid|withdrawn|withdrawal|purchase|deducted|availing|placed|has been processed)\b|\bDr\.? ?(?=(?:INR|Rs))"#)
    static let creditWords = Rx(
        #"\b(?:credited|credit|received|deposited|refund|refunded|reversed|reversal|cashback)\b|\btransferred to your\b|\bCr\.? ?(?=(?:INR|Rs))"#)
    static let refundWord = Rx(#"\brefund|revers|\bcashback\b"#)
    static let cardBill = Rx(
        #"\bpayment\b.{0,40}\breceived\b.{0,40}\bcard\b|\btowards\b.{0,30}\bcredit card\b|\b(?:credit card|cc) (?:bill|payment)\b"#)

    static let currencyAmount = Rx(#"(?:\brs|\binr|₹)\s*[.:]?\s*([0-9][0-9,]*(?:\.[0-9]+)?)"#)
    static let bareAmount = Rx(#"\b(?:debited|credited)\s+(?:by|with|for)\s+([0-9][0-9,]*(?:\.[0-9]+)?)"#)
    static let foreignAmount = Rx(#"\b((?:usd|eur|gbp|aed|sgd|jpy|aud|cad|chf|cny|hkd|myr|thb|sar|qar)\s*[0-9][0-9,]*(?:\.[0-9]+)?)"#)

    static let accountNo = Rx(
        #"(?:\ba/c|\bacct|\baccount|\bac\b)\.?\s*(?:no\.?|number|ending(?:\s+with)?)?\s*[:.]?\s*[x*#.\s-]*([0-9]{3,})"#)
    static let bankAccount = Rx(#"\bbank\s+(?:a/?c\s*)?[x*]+\s*([0-9]{3,})"#)
    static let cardNo = Rx(#"\bcard\b\s*(?:no\.?|number|ending(?:\s+with)?)?\s*[:.]?\s*[x*#.\s-]*([0-9]{4})\b"#)
    static let toAccount = Rx(#"\bto\s+a/c\s*(?:no\.?)?\s*[x*]*([0-9]{3,})"#)
    /// "credited to XXX319 … Sender A/c XXXX5555": the account the money reached, not the payer's.
    static let creditedToAccount = Rx(#"\b(?:credited|debited)\s+(?:to|from)\s+(?:your\s+)?(?:account\s+|a/c\s*)?[x*]*([0-9]{3,})"#)
    static let walletWord = Rx(#"\bwallet\b|\bgift card\b"#)

    static let vpaRule = Rx(#"\b([a-z0-9][a-z0-9._-]*@[a-z][a-z0-9]+)\b"#)

    static let slashRef = Rx(#"\bupi/[a-z0-9]+/([0-9]{9,})"#)
    static let upiRef = Rx(#"\bupi\s*[-:]?\s*([0-9]{12})\b"#)
    static let transferRef = Rx(#"\b(?:imps|neft|rtgs)\b[^0-9]{0,60}?([0-9]{12})\b"#)
    // Up to two marks before the number: Canara's emails write "UPI Ref No.:630577770008".
    static let labelledRef = Rx(
        #"\b(?:upi\s*)?(?:ref(?:erence)?|rrn|utr|txn\s*id|transaction\s*id)\s*(?:(?:no|number|id)\b)?(?:\s*[.:#-]){0,2}\s*\(?\s*([a-z0-9]*[0-9][a-z0-9]*)"#
    )

    static let nameChars = #"([a-z][a-z0-9 &.'-]{0,40}?)"#
    static let nameEnd =
        #"(?=\s+(?:on|ref|refno|upi|via|avl|avbl|dated|value|info|for|from|is|has|was|with|using|in|of|towards|through)\b|\s*[;(/|,]|\.\s|\.?$|\s+-)"#
    static let iciciName = Rx(#";\s*"# + nameChars + #"\s+credited\b"#)
    static let slashName = Rx(#"\bupi/[a-z0-9]+/[0-9]{9,}/([a-z0-9][a-z0-9 &.'-]{1,40}?)(?=/|\s*$)"#)
    static let toName = Rx(#"\b(?:trf to|to)\s+(?:vpa\s+)?"# + nameChars + nameEnd)
    static let atName = Rx(#"\bat\s+"# + nameChars + nameEnd)
    static let onDateOnName = Rx(#"\bon\s+[0-9]{1,2}[-/ ]?[a-z0-9]{2,3}[-/ ]?[0-9]{2,4}\s+on\s+"# + nameChars + nameEnd)
    static let infoName = Rx(#"\binfo\s*[-:]\s*([a-z][a-z0-9 &.'-]{1,40}?)(?=[/:]|\s+-|\.\s|\s*$)"#)
    static let mfName = Rx(#"\bin mf[:\s]+"# + nameChars + nameEnd)
    static let fromName = Rx(#"\b(?:transfer from|from)\s+(?:vpa\s+)?"# + nameChars + nameEnd)
    static let transferName = Rx(#"\b(?:imps|neft|rtgs)\s*-\s*([a-z][a-z0-9 &.']{1,40}?)\s*-\s*[0-9]"#)
    static let neftName = Rx(#"\bneft\s*cr-[a-z0-9]+-([a-z][a-z0-9 &.']{1,40}?)-"#)
    static let refundOfName = Rx(#"^([a-z][a-z0-9 &.'-]{1,40}?)\s+refund\b"#)
    static let linkedMobileName = Rx(#"\blinked to mobile\s+[0-9x]+-([a-z][a-z0-9 &.'-]{1,40}?)(?=\s*\(|\s*$)"#)
    static let depositedByName = Rx(#"\bdeposited by\s+"# + nameChars + nameEnd)
    static let bySenderName = Rx(#"\bby\s+sender\s+"# + nameChars + #"(?=\s*,|\s+ifsc\b|\s*$)"#)
    static let mandateTowards = Rx(#"\btowards\s+([a-z][a-z0-9 &.'-]{1,40}?)(?=\s+(?:from|for|of|on|with|via|umn|by)\b|\s*[.,;(]|\s*$)"#)
    static let mandateFor = Rx(#"\bfor\s+([a-z][a-z0-9 &.'-]{1,40}?)\s+mandate\b"#)
    static let mandateForStarting = Rx(#"\bfor\s+([a-z][a-z0-9 &.'-]{1,40}?)\s+starting\b"#)
    /// "Auto-Pay of INR 213.50 for TwitterInc has been processed": the merchant of a card AutoPay charge.
    static let autoPayFor = Rx(#"\bauto-?pay of (?:inr|rs\.?|₹)\s*[0-9.,]+\s+for\s+"# + nameChars + nameEnd)
    static let mandateMerchant = Rx(#"\bmerchant\s*[-:]\s*([a-z][a-z0-9 &.'-]{1,40}?)(?=\s*[,.;]|\s*$)"#)
    /// Never part of a name, wherever they sit.
    static let notAName = Rx(#"\b(?:a/c|acct|your|you|rs|inr|atm|upi|mandate|imps|neft|card|bank)\b"#)
    /// Noise when leading or alone ("your account"), fine at the end of a longer name ("… ESCROW ACCOUNT").
    static let weakNoise = Rx(#"\b(?:account|wallet)\b"#)

    static let debitNames = [autoPayFor, iciciName, slashName, toName, atName, onDateOnName, infoName, mfName, fromName, mandateTowards]
    static let creditNames = [
        slashName, transferName, neftName, bySenderName, refundOfName, linkedMobileName, depositedByName, fromName, atName,
    ]

    // Earliest mention wins, after removing UPI IDs (a Kotak SMS paying "x@okhdfcbank" is still Kotak).
    static let banks: [(String, Rx)] = [
        ("HDFC", Rx(#"\bhdfc"#)), ("SBI", Rx(#"\bsbi\b|state bank"#)), ("ICICI", Rx(#"\bicici"#)),
        ("Axis", Rx(#"\baxis\b"#)), ("Kotak", Rx(#"\bkotak"#)), ("Yes Bank", Rx(#"\byes ?bank"#)),
        ("IDFC First", Rx(#"\bidfc"#)), ("PNB", Rx(#"\bpnb\b|punjab national"#)),
        ("Bank of Baroda", Rx(#"\bbob\b|bank of baroda"#)), ("Canara", Rx(#"\bcanara"#)),
        ("Union Bank", Rx(#"\bunion bank"#)), ("IndusInd", Rx(#"\bindusind"#)), ("Federal", Rx(#"\bfederal bank|\bfedbnk"#)),
        ("AU", Rx(#"\bau (?:small finance )?bank"#)), ("Bank of India", Rx(#"(?<!union )\bbank of india\b|\bboi\b"#)),
        ("Indian Bank", Rx(#"\bindian bank\b"#)), ("IDBI", Rx(#"\bidbi"#)), ("RBL", Rx(#"\brbl\b"#)),
        ("Airtel Payments", Rx(#"\bairtel payments"#)), ("Paytm Payments", Rx(#"\bpaytm payments"#)),
        ("Jio Payments", Rx(#"\bjio payments"#)), ("OneCard", Rx(#"\bonecard"#)), ("PayZapp", Rx(#"\bpayzapp"#)),
        ("PhonePe", Rx(#"\bphonepe\b"#)), ("CRED", Rx(#"\bcred\b"#)),
    ]

    /// DLT header prefixes -> bank. "AX-CANBNK-S" carries "CANBNK"; SBI uses SBIUPI, SBIINB, SBICRD and more.
    static let senderBanks: [(String, String)] = [
        ("CANBNK", "Canara"), ("HDFC", "HDFC"), ("SBI", "SBI"), ("ICICI", "ICICI"), ("AXIS", "Axis"), ("KOTAK", "Kotak"),
        ("IDFC", "IDFC First"), ("PNB", "PNB"), ("BOB", "Bank of Baroda"), ("UNION", "Union Bank"), ("INDUS", "IndusInd"),
        ("FEDBNK", "Federal"), ("AUBANK", "AU"), ("BOI", "Bank of India"), ("INDBNK", "Indian Bank"), ("IDBI", "IDBI"), ("RBL", "RBL"),
        ("PAYTM", "Paytm Payments"), ("AIRBNK", "Airtel Payments"), ("YESB", "Yes Bank"), ("ONECRD", "OneCard"),
    ]

    /// Headers of payment apps. Their "You have sent Rs.5 to X using Paytm App" repeats what the bank also texts.
    static let appSenders = ["PAYTMB", "PHONPE", "GPAY", "AMZNPY", "CRED"]

    /// Bank messages that mention money but aren't a payment. Only consulted when no debit or credit word
    /// (or no amount) was found, so a real payment that happens to mention a limit is never dropped.
    static let notices: [(String, Rx)] = [
        (
            "UPI setup notice",
            Rx(
                #"\bupi\b.{0,60}\b(?:registration|registered|registering|activated|pin)\b|\b(?:registration|registered|registering)\b.{0,60}\bupi\b|\bset(?:ting)? (?:your )?upi pin\b|linked your bank account|1st transaction on upi"#
            )
        ),
        ("Pension reminder", Rx(#"atal pension|pension yojana|\bapy\b"#)),
        ("Balance notice", Rx(#"low balance|avg\.? ?bal|average balance|non-maintenance|minimum balance"#)),
        ("Limit notice", Rx(#"\blimit (?:modified|reached|exceeded|set|increased|reduced|changed)\b|\bnew limit\b|\bdaily limit\b"#)),
        ("Block notice", Rx(#"blocked for upi|invalid pin|wrong pin"#)),
        ("KYC notice", Rx(#"e-?mail.{0,40}validat|validat.{0,40}e-?mail|aadhaar|\bkyc\b|demographic"#)),
        ("Welcome notice", Rx(#"welcome to .{0,40}banking|registration suc+essful|a/c is active|account is active"#)),
        ("Deposit notice", Rx(#"term deposit|fixed deposit|\bdeposit .{0,40}matur|\btd a/c\b"#)),
        ("Hold notice", Rx(#"kept as hold|\bon hold\b|\blien\b"#)),
        ("Insurance notice", Rx(#"premium .{0,60}policy|policy .{0,60}premium"#)),
        ("Receipt", Rx(#"movies? ticket|booking id|order id|ticket details"#)),
        ("Merchant notice", Rx(#"\bsettlement\b|transfer successful from|data coupon"#)),
        ("Service notice", Rx(#"digital rupee|download .{0,30}app|powered by [0-9]+ banks|new upi id|scheduled upgrade|sms banking"#)),
    ]

    static let creditCardWord = Rx(#"\bcredit card\b|\bcc\b"#)

    static let channels: [(String, Rx)] = [
        ("ATM", Rx(#"\batm\b|withdrawn|cash withdrawal"#)), ("Cash", Rx(#"\bcash\b"#)),
        ("Autopay", Rx(#"\bnach\b|\becs\b|mandate|auto[- ]?pay|auto[- ]?debit|standing instruction|\bumn\b|\bumrn\b"#)),
        ("UPI", Rx(#"\bupi"#)), ("IMPS", Rx(#"\bimps\b"#)), ("NEFT", Rx(#"\bneft\b"#)), ("RTGS", Rx(#"\brtgs\b"#)),
        ("Wallet", walletWord),
    ]

}
