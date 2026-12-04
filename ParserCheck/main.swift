// Runs the SMS parser against real-world sample messages. From the project root:
//   swiftc -swift-version 5 Sable/Core/Money.swift Sable/Core/Models/Period.swift Sable/Core/Models/Dashboard.swift Sable/Core/Models/Income.swift Sable/Core/Services/Vault.swift Sable/Core/Parsing/*.swift ParserCheck/main.swift -o /tmp/parsercheck && /tmp/parsercheck
// Add every new SMS format here (numbers masked) before changing a rule.
// Samples marked [ibsp] come from github.com/harshsingh-io/indian-bank-sms-parser (MIT), masked by its authors.
import CryptoKit
import Foundation

let cal = Calendar.current
let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 10))!
var failures = 0

enum Want {
    case txn(paise: Int64, credit: Bool, last4: String?, name: String?, ref: String?, kind: TxnKind = .normal)
    case mandate(MandateEvent.Kind, paise: Int64?, name: String)
    case balance(last4: String, paise: Int64)
    case ignored
    case unrecognized
}

func check(_ sms: String, sender: String? = nil, _ want: Want, line: Int = #line) {
    let got = SMSParser.parse(sms, sender: sender, receivedAt: now)
    var ok: Bool
    switch (want, got) {
    case let (.txn(paise, credit, last4, name, ref, kind), .txn(t)):
        ok = t.amount == paise && t.isCredit == credit && t.last4 == last4 && (t.name ?? t.vpa) == name && t.ref == ref && t.kind == kind
    case let (.mandate(kind, paise, name), .mandate(e)):
        ok = e.kind == kind && e.amount == paise && e.name == name
    case let (.balance(last4, paise), .balance(b)):
        ok = b.last4 == last4 && b.balance == paise
    case (.ignored, .ignored), (.unrecognized, .unrecognized):
        ok = true
    default:
        ok = false
    }
    if !ok {
        failures += 1
        print("✗ line \(line): \(sms.prefix(60))\n  want \(want)\n  got  \(got)")
    }
}

// MARK: UPI and bank transfers

// Canara since June 2026: "Dr." / "Cr." before the amount instead of debited / credited.
check(
    "Dear Customer, Acct XXX319 Dr. INR 811.99 on 05/11/26 to SOURAV MISHR; UPI: 630577770107; Bal INR 5,450.69.Not you?SMS BLOCKUPI to 9901771222-CanaraBank",
    sender: "AX-CANBNK-S", .txn(paise: 81199, credit: false, last4: "319", name: "SOURAV MISHR", ref: "630577770107"))
check("Appointment with Dr. Rao at 5 PM. Fee INR 500, pay at the desk.", .unrecognized)

// Canara's email alerts (canarabank@canarabank.com) cover every UPI payment, unlike its SMS.
check(
    "Dear Customer, Thanking you for banking with Canara Bank. An amount of INR 57.00 has been DEBITED on 09/11/26 from your account XXX319 to Mrs Nazmeen with UPI Ref No.:630577770008. Total Available Balance INR 457.87.To report fraud & stop further debit transaction, Call : 18001030.",
    sender: "canarabank@canarabank.com", .txn(paise: 5700, credit: false, last4: "319", name: "Mrs Nazmeen", ref: "630577770008"))
check(
    "Dear Customer, Thanking you for banking with Canara Bank. An amount of INR 2100.00 has been CREDITED on 04/11/26 to your account XXX319 from Yuvraj Bisw with UPI Ref No.:530812345678. Total Available Balance INR 7,000.00.To report fraud & stop further debit transaction, Call : 18001030.",
    sender: "canarabank@canarabank.com", .txn(paise: 210000, credit: true, last4: "319", name: "Yuvraj Bisw", ref: "530812345678"))

check(
    "Sent Rs.250.00\nFrom HDFC Bank A/C *4321\nTo RAHUL SHARMA\nOn 01/11/26\nRef 630512345678\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808",
    .txn(paise: 25000, credit: false, last4: "4321", name: "RAHUL SHARMA", ref: "630512345678"))
check(
    "Dear UPI user A/C X9876 debited by 120.0 on date 01Nov26 trf to SWIGGY Refno 630598765432. If not u? call 1800111109. -SBI",
    .txn(paise: 12000, credit: false, last4: "9876", name: "SWIGGY", ref: "630598765432"))
check(
    "Dear SBI UPI User, ur A/cX9876 credited by Rs500 on 01Nov26 by  (Ref no 630511112222)",
    .txn(paise: 50000, credit: true, last4: "9876", name: nil, ref: "630511112222"))
check(
    "ICICI Bank Acct XX123 debited for Rs 1,499.00 on 01-Nov-26; AMAZON PAY credited. UPI:630533334444. Call 18002662 for dispute. SMS BLOCK 123 to 9215676766.",
    .txn(paise: 149900, credit: false, last4: "123", name: "AMAZON PAY", ref: "630533334444"))
check(
    "INR 75.00 debited\nA/c no. XX5555\n01-11-26, 09:12:45\nUPI/P2M/630555556666/ZEPTO MARKETPL\nNot you? SMS BLOCKUPI Cust ID to 919951860002\nAxis Bank",
    .txn(paise: 7500, credit: false, last4: "5555", name: "ZEPTO MARKETPL", ref: "630555556666"))
check(
    "Sent Rs.300.00 from Kotak Bank AC X7777 to priya.k@okhdfcbank on 01-11-26.UPI Ref 630577778888. Not you, kotak.com/fraud",
    .txn(paise: 30000, credit: false, last4: "7777", name: "priya.k@okhdfcbank", ref: "630577778888"))
check(
    "Credit Alert!\nRs.1,000.00 credited to HDFC Bank A/c XX4321 on 01-11-26 from VPA amit@oksbi (UPI 630599990000)",
    .txn(paise: 100000, credit: true, last4: "4321", name: "amit@oksbi", ref: "630599990000"))
check(
    "Your A/c XX4321 is debited with INR 500.00 on 01-11-26 towards NEFT. Avl Bal INR 12,345.67 -IDFC FIRST Bank",
    .txn(paise: 50000, credit: false, last4: "4321", name: nil, ref: nil))
// [ibsp]
check(
    "Sent Rs.180.00\nFrom Example Bank A/C *1234\nTo AAHARA CAFE\nOn 16/09/26\nRef 600000000001",
    .txn(paise: 18000, credit: false, last4: "1234", name: "AAHARA CAFE", ref: "600000000001"))
check(
    "Sent Rs.1,250.50\nFrom Example Bank A/C *1234\nTo payee1@okexbank\nOn 16/09/26\nRef 600000000002",
    .txn(paise: 125050, credit: false, last4: "1234", name: "payee1@okexbank", ref: "600000000002"))
check(
    "Rs.5,000.00 credited to Example Bank A/C *1234 from CHANDRA TRADERS on 16/09/26. Ref 600000000004",
    .txn(paise: 500000, credit: true, last4: "1234", name: "CHANDRA TRADERS", ref: "600000000004"))
check(
    "Rs.640.00 debited from Example Bank A/C *9876 to LOTUS PHARMACY on 16/09/26. UPI Ref 600000000013",
    .txn(paise: 64000, credit: false, last4: "9876", name: "LOTUS PHARMACY", ref: "600000000013"))
check(
    "Sent ₹1,23,456.78\nFrom Example Bank A/C *1234\nTo KIRAN ELECTRICALS\nOn 16/09/26\nRef 600000000014",
    .txn(paise: 12345678, credit: false, last4: "1234", name: "KIRAN ELECTRICALS", ref: "600000000014"))
check(
    "Sent Rs.180.00\nFrom Example Bank A/C *1234\nTo DAILY FRESH MART\nOn 16/09/26\nRef 600000000010\nAvl Bal Rs.45,231.80",
    .txn(paise: 18000, credit: false, last4: "1234", name: "DAILY FRESH MART", ref: "600000000010"))
check(
    "Received!\nINR 5,000.00 in HDFC Bank A/c xx1001\nOn 17-10-25\nFor IMPS -EXAMPLE PAYMENTS LTD- 100000000034\nAvl bal INR 45,549.08",
    .txn(paise: 500000, credit: true, last4: "1001", name: "EXAMPLE PAYMENTS LTD", ref: "100000000034"))
check(
    "IMPS INR 10,000.00\nsent from HDFC Bank A/c XX1001 on 10-09-26\nTo A/c xxxxxxxxxx1007\nRef-100000001037\nNot you?Call 18001234567/SMS BLOCK OB to 7308080808",
    .txn(paise: 1000000, credit: false, last4: "1001", name: "A/c ••1007", ref: "100000001037"))
check(
    "UPDATE: INR 12,990.00 debited from HDFC Bank XX1001 on 18-DEC-25. Info: EXAMPLEAMC/1000000000000221-XXXXXXXXXX8730. Avl bal:INR 99,999.99",
    .txn(paise: 1299000, credit: false, last4: "1001", name: "EXAMPLEAMC", ref: nil))
check(
    "HDFC Bank:Rs. 14000.00 debited from a/c *1001 on 01/02/26 to a/c **1004 (UPI Ref No. 100000000369). Not you? Call on 18001234567",
    .txn(paise: 1400000, credit: false, last4: "1001", name: "A/c ••1004", ref: "100000000369"))
check(
    "SIP Txn Successful!\nYour Monthly SIP for Rs.1000.0 placed on 23/05/2026 in MF EXAMPLE FOCUSED FUND.\nFor details login to HDFC Bank SmartWealth.",
    .txn(paise: 100000, credit: false, last4: nil, name: "EXAMPLE FOCUSED FUND", ref: nil))
check(
    "Update! INR 50,000.00 deposited in HDFC Bank A/c XX1001 on 02-SEP-26 for NEFT Cr-EXBK0001234-EXAMPLE PAYROLL SERVICES-Account Holder-EXBK0000000000001.Avl bal INR 99,999.99. Cheque deposits in A/C are subject to clearing.",
    .txn(paise: 5000000, credit: true, last4: "1001", name: "EXAMPLE PAYROLL SERVICES", ref: nil))
check(
    "Dear UPI user A/C X1001 debited by 305.0 on date 08Oct25 trf to AAHARA CAFE Refno 100000000001 If not u? call-18001234567 for other services-9223766666-SBI",
    .txn(paise: 30500, credit: false, last4: "1001", name: "AAHARA CAFE", ref: "100000000001"))
check(
    "Dear UPI user A/C X1001 debited by 3000.00 on date 11Feb26 trf to DAILY FRESH MART Refno 100000000007 If not u? call-18001234567 for other services-9223766666-SBI",
    .txn(paise: 300000, credit: false, last4: "1001", name: "DAILY FRESH MART", ref: "100000000007"))
check(
    "Dear SBI User, your A/c X1003-credited by Rs.90 on 28Apr26 transfer from HILLSIDE DINER Ref No 100000000011 -SBI",
    .txn(paise: 9000, credit: true, last4: "1003", name: "HILLSIDE DINER", ref: "100000000011"))
check(
    "Dear Customer, Your a/c no. XXXXXXXX4338 is credited by Rs.2.00 on 17-04-26 by a/c linked to mobile 1XXXXXX111-EXAMPLE RIDES (IMPS Ref# 100000000010)-SBI",
    .txn(paise: 200, credit: true, last4: "4338", name: "EXAMPLE RIDES", ref: "100000000010"))
check(
    "Your A/C XXXXX100002 Credited INR 31,700.00 on 28/01/26 -Deposited by Cash by SELF. Avl Bal INR 34,302.79-SBI",
    .txn(paise: 3170000, credit: true, last4: "0002", name: "Cash by SELF", ref: nil))
check(
    "Dear customer, Rs.7500 Zype loan was successfully transferred to your registered bank account ending 1001 - Zype",
    .txn(paise: 750000, credit: true, last4: "1001", name: nil, ref: nil))

// MARK: Cards, ATM, wallets

check(
    "Spent Rs.2,350 On HDFC Bank Card 1234 At SWIGGY On 2026-11-01:13:05:22 Not You? To Block+Reissue Call 18002586161/SMS BLOCK CC 1234 to 7308080808",
    .txn(paise: 235000, credit: false, last4: "1234", name: "SWIGGY", ref: nil))
check(
    "Rs.499.00 spent on ICICI Bank Card XX9999 on 01-Nov-26 at NETFLIX. Avl Lmt: INR 45,000.00.",
    .txn(paise: 49900, credit: false, last4: "9999", name: "NETFLIX", ref: nil))
// [ibsp]
check(
    "Rs.2,499.00 spent on Example Bank Card XX5678 at BLUE LEAF STORES on 16/09/26. Ref 600000000003",
    .txn(paise: 249900, credit: false, last4: "5678", name: "BLUE LEAF STORES", ref: "600000000003"))
check(
    "Rs.2,000.00 withdrawn from Example Bank A/C *1234 at ATM on 16/09/26. Ref 600000000006",
    .txn(paise: 200000, credit: false, last4: "1234", name: nil, ref: "600000000006"))
check(
    "Withdrawn Rs.800\nFrom HDFC Bank Card x1002\nAt EXAMPLE ATM NAGAR\nOn 2025-10-24:21:06:54\nBal Rs.40043.08\nNot You? Call 18001234567/SMS BLOCK DC 3271 to 7308080808",
    .txn(paise: 80000, credit: false, last4: "1002", name: nil, ref: nil))
check(
    "Spent Rs.2049 On HDFC Bank Card 1003 At BLUE LEAF STORES On 2025-11-11:11:04:40.Not You? To Block+Reissue Call 18001234567/SMS BLOCK CC 8515 to 7308080808",
    .txn(paise: 204900, credit: false, last4: "1003", name: "BLUE LEAF STORES", ref: nil))
check(
    "Spent Rs.2 From DAILY FRESH MART On 2025-12-16:09:40:54 Bal Rs.95853.26 Not You? Call 18001234567/SMS BLOCK DC 3271 to 7308080808",
    .txn(paise: 200, credit: false, last4: nil, name: "DAILY FRESH MART", ref: nil))
check(
    "INR 2,995.00 spent using ICICI Bank Card XX1005 on 19-Feb-26 on EXAMPLE STORE E. Avl Limit: INR 87,005.00. If not you, call 1800 2662/SMS BLOCK 6009 to 9215676766.",
    .txn(paise: 299500, credit: false, last4: "1005", name: "EXAMPLE STORE E", ref: nil))
check(
    "Rs 16,275.00 spent on ICICI Bank Card XX1005 on 15-Aug-26 at GREEN CART Avl Lmt: Rs 53,789.23. To block, call 18002662.",
    .txn(paise: 1627500, credit: false, last4: "1005", name: "GREEN CART", ref: nil))
check(
    "Rs.60 debited from your PayZapp Wallet on 08-10-2025 13:37:29\nBal: Rs.2440\nNot you?  Report:\nhttps://example.invalid/x or SMS BLOCKPZW to 5676712",
    .txn(paise: 6000, credit: false, last4: "Wallet", name: nil, ref: nil))
check(
    "Rs.2500\ncredited to your PayZapp Wallet\nOn 08-10-2025 13:37:18\nBal:Rs.2500\nNot you? Report:https://example.invalid/y -HDFC Bank",
    .txn(paise: 250000, credit: true, last4: "Wallet", name: nil, ref: nil))
check(
    "Update from CRED wallet: Rs.208.00 has been successfully credited to your CRED wallet. Your updated CRED wallet balance is Rs.243.00. For any queries or support, call 080-10000000.",
    .txn(paise: 20800, credit: true, last4: "Wallet", name: nil, ref: nil))
check(
    "You've paid Rs.3 via PhonePe gift card to EXAMPLE HOSIERY on May 9, 2026 at 7:06:36 PM. Not you? Call us on 022-10000002. Remaining balance Rs.0.",
    .txn(paise: 300, credit: false, last4: "Wallet", name: "EXAMPLE HOSIERY", ref: nil))
check(
    "Thank you for availing Pay Later credit of Rs274.0. For more info click https://example.invalid/a",
    .txn(paise: 27400, credit: false, last4: nil, name: nil, ref: nil))

// MARK: Refunds, reversals, card bill payments

check(
    "Rs.349.00 credited to Example Bank A/C *1234 as refund from GREEN CART on 17/09/26. Ref 600000000005",
    .txn(paise: 34900, credit: true, last4: "1234", name: "GREEN CART", ref: "600000000005", kind: .refund))
check(
    "EXAMPLE STORE GROCERY refund of Rs 202.00 credited to ICICI Bank Card XX1005 on 17-MAY-26.",
    .txn(paise: 20200, credit: true, last4: "1005", name: "EXAMPLE STORE GROCERY", ref: nil, kind: .refund))
check(
    "Dear Customer, your transaction of Rs.3,587.00 on ICICI Bank Credit Card XX1001 at FITNESS STUDIO dated 08-Aug-26 at 19:31:50 PM has been reversed. A credit will reflect shortly.",
    .txn(paise: 358700, credit: true, last4: "1001", name: "FITNESS STUDIO", ref: nil, kind: .refund))
check(
    "Your A/C XXXXX100002 has credit for UPI/REVERSAL/100000000005/0112 of Rs 2.00 on 03/12/25. Avl Bal Rs 20,407.29.-SBI",
    .txn(paise: 200, credit: true, last4: "0002", name: nil, ref: "100000000005", kind: .refund))
check(
    "Payment of Rs 4,535.00 has been received on your ICICI Bank Credit Card XX1005 through Bharat Bill Payment System on 23-MAR-26.",
    .txn(paise: 453500, credit: true, last4: "1005", name: "Card bill payment", ref: nil, kind: .transfer))

// MARK: AutoPay and e-mandates

check(
    "Your UPI-Mandate for Rs 119.00 is successfully created towards EXAMPLE MEDIA SERVICES from A/c No: **1001. UMN:payee1@pthdfc. If not you, kindly report on 18001234567.",
    .mandate(.created, paise: 11900, name: "EXAMPLE MEDIA SERVICES"))
check(
    "Your UPI-Mandate is successfully cancelled towards EXAMPLE MUSIC LLP for 139.00 from A/c No.XXXXXX1001. UMN:payee1@ibl -SBI",
    .mandate(.cancelled, paise: 13900, name: "EXAMPLE MUSIC LLP"))
check(
    "E-Mandate!\nRs.941.00 will be deducted on 04/07/26, 00:00:00\nFor EXAMPLE FINANCIAL SERVICES mandate\nUMN payee1@axl\nMaintain Balance\n-HDFC Bank",
    .mandate(.upcoming, paise: 94100, name: "EXAMPLE FINANCIAL SERVICES"))
check(
    "Rs.199.00 will be debited from Example Bank A/C *1234 on 20/09/26 towards your monthly mandate.",
    .mandate(.upcoming, paise: 19900, name: "AutoPay"))
check(
    "We have activated Standing Instruction on ICICI Bank Credit Card 1005. Merchant: Example Saas, Maximum Amount: USD 150.00, Frequency: As Presented, Start Date: 28/04/2026, End Date: 28/04/2046, Mandate ID: ABCD1234.",
    .mandate(.created, paise: nil, name: "Example Saas"))
check(
    "Dear customer, your Zype loan EMI of Rs.941 will be auto-debited from your bank account on 5th July 2026. Maintain sufficient balance - Zype",
    .mandate(.upcoming, paise: 94100, name: "AutoPay"))
check(
    "Your AutoPay for NETFLIX of Rs 649.00 has been paused from A/c XX1001. UMN: netflix123@hdfcbank",
    .mandate(.paused, paise: 64900, name: "AutoPay"))
check(
    "Rs.649.00 debited from A/c XX1001 for UPI AutoPay mandate towards NETFLIX. UMN: netflix123@hdfcbank",
    .txn(paise: 64900, credit: false, last4: "1001", name: "NETFLIX", ref: nil))

// MARK: Balance-only alerts update the balance

check("Avl Bal in Example Bank A/C *1234 is Rs.45,231.80 as on 16/09/26.", .balance(last4: "1234", paise: 4523180))
check("Your A/C XXXXX100002 has Avl Bal Rs 20,407.29 as on 03/12/25.-SBI", .balance(last4: "0002", paise: 2040729))

// MARK: Not transactions

for sms in [
    "123456 is the OTP for your transaction of Rs.999.00 at AMAZON on HDFC Bank Card 1234. Valid for 10 mins.",
    "123456 is your OTP for HDFC Bank NetBanking. Do not share it with anyone.",
    "123456 is the OTP for your SBI transaction. Never share it with anyone.-SBI",
    "John has requested Rs.200 from you via UPI. Approve in your app",
    "EXAMPLE STORE LIMITED has requested money from you on CRED.\n\nOn approving the request, Rs.49 will be debited from your account\n\nClick here to approve: https://example.invalid/e",
    "PhonePe UPI Circle payment request: 1948 has requested a payment of Rs.263 to EXAMPLE PIZZA. Click to approve https://example.invalid/f",
    "EXAMPLE FD JOURNEY has requested Rs10000 frm u on a UPI app. Once approved, money will be debited frm ur a/c -SBI",
    "Payment of Rs.5,432 for your ICICI Bank Credit Card XX1234 is due on 05-Nov-26.",
    "ICICI Bank Credit Card XX1005 Statement is sent to yo************me@example.com. Total of Rs 5,227.02 or minimum of Rs 270.00 is due by 30-MAR-26.",
    "Rs.150 debit from A/c XX4321 failed due to insufficient balance",
    "Your payment of Rs.750.00 to HILLSIDE DINER has failed. Ref 600000000008",
    "UPI Transaction Declined for your HDFC Bank\naccount ending 1001 for security reasons.For\nassistance, Call 18001234567",
    "Your Pay Later bill of Rs 1338 will be debited on 5th of this month from registered bank a/c. View Bill https://example.invalid/c",
    "Service Update Customer, We have received your repayment towards your Pay Later a/c on 5th March. You got a Personal loan upto Rs 4,00,000. Click to know more https://example.invalid/b",
    "You made a Smart Move!\nYour Monthly SIP request is registered on HDFC Bank SmartWealth!\nSIP: Rs. 1000.0\nIn MF: EXAMPLE FLEXI CAP FUND\nFrom 23/05/2026 to 23/04/2056",
    "Your EXAMPLE POWER URBAN (1000000001) bill of Rs 3448.00 is generated. Pay now on PayZapp. https://example.invalid/z",
    "Complete your EMI payment of Rs.941 before your due date to avoid overdue interest and late payment penalty charges. Pay Now: https://example.invalid/d - Zype",
    "Dear customer, your Zype EMI of Rs.941 is due on 05 July 2026 - Zype",
    "Dear customer, your Zype loan statement has been generated. Due Date: 05/10/2026 Due Amount: Rs.941. Open the app to pay.",
] {
    check(sms, .ignored)
}
check("Sent Rs.5,000.00\nFrom Example Bank A/C *1234\nTo EASTGATE FUELS\nOn 16/09/26\nRef 600000000012", sender: "+919876543210", .ignored)
check("Sent Rs.5,000.00 From Example Bank A/C *1234 To EASTGATE FUELS On 16/09/26 Ref 600000000012", sender: "VM-OFFERS-P", .ignored)
check(
    "Sent Rs.5,000.00 From Example Bank A/C *1234 To EASTGATE FUELS On 16/09/26 Ref 600000000012", sender: "AX-HDFCBK-S",
    .txn(paise: 500000, credit: false, last4: "1234", name: "EASTGATE FUELS", ref: "600000000012"))

check("Your account statement for October is ready", .ignored)
check("Important update on your Wallet. There will be changes in Wallet usage of Rs.500 coming into effect after 45 days.", .unrecognized)
check(
    "USD 5.90 spent using ICICI Bank Card XX1005 on 28-Apr-26 on EXAMPLE SAAS. Avl Limit: INR 86,950.10. If not you, call 1800 2662/SMS BLOCK 6009 to 9215676766.",
    .unrecognized)

// MARK: Dates, channels, AutoPay keys

func txn(_ sms: String) -> ParsedTxn? {
    if case .txn(let t) = SMSParser.parse(sms, receivedAt: now) { return t }
    return nil
}
func expect<T: Equatable>(_ got: T, _ want: T, line: Int = #line) {
    if got != want { failures += 1; print("✗ line \(line): got \(got), want \(want)") }
}

expect(
    txn("Sent Rs.10.00 From HDFC Bank A/C *4321 To CHAI On 15/10/26 Ref 630500001111")?.date,
    cal.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: 12)))
expect(
    txn("You've paid Rs.3 via PhonePe gift card to EXAMPLE HOSIERY on May 9, 2026 at 7:06:36 PM.")?.date,
    cal.date(from: DateComponents(year: 2026, month: 5, day: 9, hour: 19, minute: 6, second: 36)))
expect(txn("Sent Rs.10.00 From HDFC Bank A/C *4321 To CHAI On 01/11/26 Ref 630500001112")?.date, now)
expect(
    txn("Spent Rs.150 On HDFC Bank Card 1003 At CAFE On 2026-11-01:09:30:00")?.date,
    cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 9, minute: 30)))
expect(txn("Spent Rs.150 On HDFC Bank Card 1003 At CAFE On 2026-11-01:23:30:00")?.date, now)
expect(txn("Sent Rs.10.00 From HDFC Bank A/C *4321 To CHAI On 31/02/26 Ref 630500001113")?.date, now)
expect(txn("Sent Rs.10.00 From HDFC Bank A/C *4321 To CHAI On 09/12/26 Ref 630500001114")?.date, now)
expect(txn("Sent Rs.250.00 From HDFC Bank A/C *4321 To RAHUL On 01/11/26 Ref 630512345678 SMS BLOCK UPI")?.channel, "UPI")
expect(txn("Spent Rs.2,350 On HDFC Bank Card 1234 At SWIGGY On 2026-11-01:13:05:22")?.channel, "Card")
expect(txn("Rs.2,000.00 withdrawn from Example Bank A/C *1234 at ATM on 16/09/26.")?.channel, "ATM")
expect(
    txn("Rs.649.00 debited from A/c XX1001 for UPI AutoPay mandate towards NETFLIX. UMN: netflix123@hdfcbank")?.mandateKey,
    "netflix123@hdfcbank")
expect(txn("Rs.649.00 debited from A/c XX1001 for UPI AutoPay mandate towards NETFLIX. UMN: netflix123@hdfcbank")?.channel, "Autopay")
expect(txn("Sent Rs.300.00 from Kotak Bank AC X7777 to priya.k@okhdfcbank on 01-11-26.UPI Ref 630577778888")?.bank, "Kotak")
expect(txn("Withdrawn Rs.800 From HDFC Bank Card x1002 At EXAMPLE ATM NAGAR On 2025-10-24:21:06:54 Bal Rs.40043.08")?.isCard, false)
expect(txn("Withdrawn Rs.800 From HDFC Bank Card x1002 At EXAMPLE ATM NAGAR On 2025-10-24:21:06:54 Bal Rs.40043.08")?.balance, 4004308)
expect(txn("Spent Rs.2049 On HDFC Bank Card 1003 At BLUE LEAF STORES On 2025-11-11:11:04:40.")?.isCard, true)
expect(SMSParser.payeeKey(vpa: "Amit@OKSBI", name: "x"), "amit@oksbi")
expect(SMSParser.payeeKey(vpa: nil, name: "Swiggy*Order 123"), "SWIGGY ORDER 123")
expect(SMSParser.senderProblem("JD-SBIUPI-S"), nil)

// MARK: Money

expect(Money.paise("1,23,456.7"), 12345670)
expect(Money.paise("12.5.3"), nil)
expect(Money.format(12345678), "₹1,23,456.78")

// MARK: Display names

expect("AIRTEL PREPAID".displayName, "Airtel Prepaid")
expect("ACT FIBERNET".displayName, "ACT Fibernet")
expect("PRIYA K".displayName, "Priya K")
expect("THE BEAR HOUSE".displayName, "The Bear House")
expect("Mom's recharge".displayName, "Mom's recharge")
expect("9876543210@ybl".displayName, "9876543210@ybl")
expect("Bank Account XXXXXXX5678".displayName, "Bank account ••5678")
expect("XXXXXXXXXX6040".displayName, "Account ••6040")
expect("******1234".displayName, "Phone ••1234")
expect("XX12".displayName, "Xx12")  // too short to be a masked number, so it is title-cased like any name
expect("ABC1234".displayName, "Abc1234")
expect("bank account **1234".displayName, "Bank account ••1234")
expect("Bank Account".displayName, "Bank Account")

// MARK: Sender decides the bank; non-bank senders are ignored

let canaraNEFT =
    "An amount of INR 20,000.00 has been credited to XXX319 on 06/03/2025 towards NEFT by Sender SCALEJOBS SERVICES LLP, IFSC IDFB0010204, Sender A/c XXXX5555, IDFC BANK LIMITED, CMS HUB, UTR IDFBH25000000663, Total Avail. Bal INR 2045.00- Canara Bank"
check(
    canaraNEFT, sender: "JD-CANBNK",
    .txn(paise: 2_000_000, credit: true, last4: "319", name: "SCALEJOBS SERVICES LLP", ref: "IDFBH25000000663"))
if case .txn(let t) = SMSParser.parse(canaraNEFT, sender: "JD-CANBNK", receivedAt: .now) {
    expect(t.bank, "Canara")
} else {
    expect("txn", "not txn")
}
let canaraKotakPayee =
    "Rs.31.00 paid thru A/C XX7319 on 29-4-23 08:52:21 to XXXPGN KOTAK 81, UPI Ref 630577776656. If not done, SMS BLOCKUPI to 9901771222.-Canara Bank"
if case .txn(let t) = SMSParser.parse(canaraKotakPayee, sender: "AX-CANBNK", receivedAt: .now) {
    expect(t.bank, "Canara")
    expect(t.last4, "7319")
} else {
    expect("txn", "not txn")
}
expect(SMSParser.bank(fromSender: "JD-SBIUPI-S"), "SBI")
expect(SMSParser.bank(fromSender: "AD-Airtel"), nil)
let airtelReceipt =
    "Hi, recharge of Rs. 479 successfully credited to your Airtel number 9876543210, also the validity has been extended till 07-09-2022."
expect("\(SMSParser.parse(airtelReceipt, sender: "AD-Airtel", receivedAt: .now))", "ignored(\"Not from a bank\")")
expect(
    "\(SMSParser.parse("Clear your bill of Rs. 588.82 for your Airtel Wi-Fi Account 20000000004 at i.airtel.in", sender: "AD-Airtel-S", receivedAt: .now))"
        .hasPrefix("ignored"), true)
// Pasted by hand (no sender), the same text is still read.
expect("\(SMSParser.parse(airtelReceipt, receivedAt: .now))".hasPrefix("txn"), true)

// MARK: Bank notices are ignored, not queued; AutoPay card charges are payments

for (text, reason) in [
    (
        "Low Balance Alert! Rs.220.75 +GST charged for low balance in your HDFC Bank A/c X6040. Balance as of FEB-26 Rs.21882.27 Maintain Rs.25000 to avoid charges",
        "Balance notice"
    ),
    (
        "Limit modified: For Domestic Merchant outlet transactions. On HDFC Bank Debit Card ending 6104. New limit: Rs. 1,00,000.00",
        "Limit notice"
    ),
    (
        "Dear customer, your Atal Pension Yojana contribution amount for the Month May is Rs 50/-, Kindly maintain sufficient balance in your a/c XXXX7319",
        "Pension reminder"
    ),
    (
        "Dear Customer, we got a request for registering your account for UPI in XX7319 app. Do not share your Debit card details",
        "UPI setup notice"
    ),
    (
        "Dear Customer, Thank you for your Deposit. Term Deposit A/c XXX708 for INR 2,80,000.00 for 91Days is successfully opened.",
        "Deposit notice"
    ),
    (
        "An amount of INR 29.00 has been kept as hold in your account Number ending with XXX319. Total Avail Bal INR 89.00 - Canara Bank.",
        "Hold notice"
    ),
    (
        "Important Info: A Lifetime-Free Credit Card facility has been enabled on your HDFC Bank A/c xx6040. Check: https://x T&C",
        "Promotional"
    ),
    ("You have sent Rs.5 to Yellapragada Nagamani using Paytm App. UPI Reference: 630577776434 :PPBL", "Payment app copy"),
] {
    let sender = reason == "Payment app copy" ? "AD-PAYTMB" : "AX-CANBNK-S"
    expect("\(SMSParser.parse(text, sender: sender, receivedAt: .now))", "ignored(\"\(reason)\")")
}
check(
    "An amount of INR 110.00 has been DEBITED to your account XXX319 on 10/08/2024. Total Avail.bal INR 22.90.Dial 1930 to report cyber fraud - Canara Bank",
    sender: "AX-CANBNK", .txn(paise: 11000, credit: false, last4: "319", name: nil, ref: nil))
check(
    "Dear Customer, Auto-Pay of INR 213.50 for TwitterInc has been processed on your Canara Bank Card XX4080. Manage your Auto- Pay with ID YAO5Y46Od5 via https://www.sihub.in/managesi/canara . T&C apply -Canara bank",
    sender: "AX-CANBNK-S", .txn(paise: 21350, credit: false, last4: "4080", name: "TwitterInc", ref: nil))
if case .mandate(let e) = SMSParser.parse(
    "AutoPay Active! For Kiro Starting:23/03/2026 Mandate ID:YMENoJiIxe On HDFC Bank Card 6104 Manage: https://hdfcbk.io/HDFCBK/a/1410ENb TnC",
    sender: "AD-HDFCBK-S", receivedAt: .now)
{
    expect(e.name, "Kiro")
    expect(e.key, "ymenojiixe")
} else {
    expect("mandate", "not mandate")
}

// MARK: A payer name containing a noise word

check(
    "An amount of INR 1,35,726.00 has been credited to XXX319 on 31/01/2026 towards NEFT by Sender DECENTRO TECH ESCROW ACCOUNT, IFSC IDFB0010201, Sender A/c XXXX4444, IDFC BANK LIMITED, INTERNET BA, UTR IDFBH26000000606, Total Avail. Bal INR 1,35,900.00- Canara Bank",
    sender: "AX-CANBNK-S",
    .txn(paise: 13_572_600, credit: true, last4: "319", name: "DECENTRO TECH ESCROW ACCOUNT", ref: "IDFBH26000000606"))
expect(Merchants.category(name: "DECENTRO TECH ESCROW ACCOUNT", vpa: nil, channel: "NEFT", isCredit: true), 15)

// MARK: Statements

expect(Statements.csvFields("a,\"b, c\",d"), ["a", "b, c", "d"])
expect(Statements.payee("Bill paid - DTH"), "DTH")
let phonePe = Statements.phonePe(
    "Transaction Statement for +91\nDuration,01 Dec 2021 - 01 Nov 2026\n\nDate,Time,Transaction Details,Transaction ID,UTR,Transaction Type,Credit/debit instrument,Amount\n2022-12-02,\t08:52,\"Paid to v nirmala, Chandra\",T1,123456789012,Debit,XX7319,32.00\nTerms,apply,,,,,,\n"
)
expect(phonePe.count, 1)
expect(phonePe.first?.amount, 3200)
expect(phonePe.first?.name, "v nirmala, Chandra")
expect(phonePe.first?.ref, "123456789012")
expect(phonePe.first?.last4, "7319")
let googlePay = Statements.googlePay(
    "Transaction statement\nDate & time Transaction details Amount\n14 Jul, 2026\n04:14 AM\nPaid to mohit santosh\nUPI Transaction ID: 126200000000\nPaid by Canara Bank 7319\n₹407.33\n15 Jul, 2026\n08:27 AM\nReceived from mohit santosh\nUPI Transaction ID: 126300000000\nPaid to Canara Bank 7319\n₹150\n"
)
expect(googlePay.map(\.amount), [40733, 15000])
expect(googlePay.map(\.isCredit), [false, true])
expect(googlePay.last?.last4, "7319")

// MARK: Stable hash (FNV-1a 64 test vectors)

expect("".stableHash, Int64(bitPattern: 0xcbf2_9ce4_8422_2325))
expect("a".stableHash, Int64(bitPattern: 0xaf63_dc4c_8601_ec8c))
expect("foobar".stableHash, Int64(bitPattern: 0x8594_4171_f73967e8))

// MARK: Periods and chart buckets

let nov = cal.date(from: DateComponents(year: 2026, month: 11, day: 1))!
let aug = cal.date(from: DateComponents(year: 2026, month: 8, day: 1))!
expect(Period(from: nov, to: aug).months, 4)
expect(Period(from: aug, to: nov).start, aug)
expect(Period(start: nov).shifted(by: -1).start, cal.date(from: DateComponents(year: 2026, month: 10, day: 1))!)
expect(Period(start: aug, months: 4).shifted(by: -1).start, cal.date(from: DateComponents(year: 2026, month: 4, day: 1))!)
expect(Period(start: cal.date(from: DateComponents(year: 2026, month: 4, day: 1))!, months: 12).title, "FY 2026–27")
let day3 = cal.date(from: DateComponents(year: 2026, month: 11, day: 3))!
let midNov = cal.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 12))!
let dayBuckets = SpendBucket.make([nov: 30000, day3: 10000], period: Period(start: nov), now: midNov)
expect(dayBuckets.count, 30)
expect(dayBuckets[2].amount, 10000)
expect(dayBuckets.filter { !$0.upcoming }.count, 3)
expect(SpendBucket.average(dayBuckets), 13300)  // ₹400 over 3 days so far, in whole rupees
expect(SpendBucket.running([nov: 30000, day3: 10000], from: nov, through: 3).map(\.total), [30000, 30000, 40000])
let monthBuckets = SpendBucket.make([nov: 30000, aug: 5000], period: Period(start: aug, months: 4), now: midNov)
expect(monthBuckets.map(\.amount), [5000, 0, 0, 30000])

// MARK: Income

let salary = IncomeSource(id: 1, name: "Salary", isSalary: true, accountId: nil)
let freelance = IncomeSource(id: 2, name: "Freelance", isSalary: false, accountId: nil)
var book = IncomeBook(
    sources: [salary, freelance],
    rates: [
        IncomeRate(sourceId: 1, start: 202604, gross: 10_000_000, tax: 1_000_000),
        IncomeRate(sourceId: 1, start: 202610, gross: 11_000_000, tax: 1_200_000, note: "Raise"),
        IncomeRate(sourceId: 2, start: 202609, gross: 2_000_000, tax: 0),
    ],
    overrides: [IncomeOverride(sourceId: 1, month: 202607, gross: nil, tax: 1_500_000)],
    extras: [IncomeExtra(id: 1, month: 202608, title: "Bonus", gross: 5_000_000, tax: 500_000)])
expect(book.month(202603), nil)
expect(book.month(202605)?.takeHome, 9_000_000)
expect(book.month(202607)?.takeHome, 8_500_000)  // same salary, higher tax that month
expect(book.month(202608)?.takeHome, 13_500_000)  // salary plus a bonus after its tax
expect(book.month(202609)?.takeHome, 11_000_000)  // two sources
expect(book.month(202611)?.gross, 13_000_000)
book.rates.append(IncomeRate(sourceId: 2, start: 202611, gross: 0, tax: 0))  // freelance stopped
expect(book.month(202611)?.takeHome, 9_800_000)
expect(book.firstMonth, 202604)
expect(202601.previousMonthKey, 202512)
expect(nov.monthKey, 202611)
expect(Date(monthKey: 202611), nov)

// MARK: Vault

let vaultKey = SymmetricKey(size: .bits256)
let sealedNote = try! Vault.seal(Data("IFSC HDFC0001234".utf8), key: vaultKey)
expect(String(decoding: try! Vault.open(sealedNote, key: vaultKey), as: UTF8.self), "IFSC HDFC0001234")
expect(sealedNote.contains("HDFC"), false)
expect((try? Vault.open(sealedNote, key: SymmetricKey(size: .bits256))) == nil, true)

// MARK: Import file

let imported = ImportFile.messages(
    "#sms 2026-10-03T12:34:00+05:30 AX-CANBNK-S\nRs.250 debited from A/c XX7319\n\nplain pasted SMS\n\n\n#sms bad-date VM-HDFCBK\nsecond line"
)
expect(imported.count, 3)
expect(imported[0].sender, "AX-CANBNK-S")
expect(imported[0].at, ISO8601DateFormatter().date(from: "2026-10-03T12:34:00+05:30"))
expect(imported[0].body, "Rs.250 debited from A/c XX7319")
expect(imported[1], ImportFile.Message(body: "plain pasted SMS"))
expect(imported[2].at, nil)
expect(imported[2].sender, "VM-HDFCBK")

// MARK: Run a real export

// `parsercheck path/to/sms.txt` reads a file in the import format and reports what the parser makes of it:
// how many payments, balances and AutoPay notices it found, and what it couldn't read, grouped by reason.
if CommandLine.arguments.count > 1, let text = try? String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8) {
    let messages = ImportFile.messages(text)
    var tally: [String: Int] = [:]
    var samples: [String: [String]] = [:]
    var banks: [String: Int] = [:]
    var senders: [String: Int] = [:]
    var bankSamples: [String: [String]] = [:]
    var paise: Int64 = 0
    for m in messages {
        let label: String
        switch SMSParser.parse(m.body, sender: m.sender, receivedAt: m.at ?? .now) {
        case .txn(let t):
            label = "parsed payment"
            banks["\(t.bank ?? "?") \(t.last4 ?? "-") \(t.isCredit ? "in" : "out")", default: 0] += 1
            paise += t.amount
        case .balance: label = "parsed balance"
        case .mandate: label = "parsed autopay"
        case .ignored(let r): label = "ignored: \(r)"
        case .unrecognized(let r): label = "UNREAD: \(r)"
        }
        tally[label, default: 0] += 1
        if samples[label, default: []].count < 3 {
            samples[label, default: []].append(m.body.replacingOccurrences(of: "\n", with: " ").prefix(170).description)
        }
        senders["\(label) ← \(m.sender ?? "?")", default: 0] += 1
        if case .txn(let t) = SMSParser.parse(m.body, sender: m.sender, receivedAt: m.at ?? .now) {
            let key = "\(t.bank ?? "?") \(t.last4 ?? "-")"
            if bankSamples[key, default: []].count < 2 {
                bankSamples[key, default: []].append(m.body.replacingOccurrences(of: "\n", with: " ").prefix(150).description)
            }
        }
    }
    if CommandLine.arguments.count > 3, CommandLine.arguments[2] == "show" {
        // parsercheck file show <text>: bodies whose outcome, sender or account bucket contains <text>.
        let want = CommandLine.arguments[3]
        var shown = 0
        let limit = Int(CommandLine.arguments.dropFirst(4).first ?? "8") ?? 8
        for m in messages where shown < limit {
            let result = SMSParser.parse(m.body, sender: m.sender, receivedAt: m.at ?? .now)
            var key = "\(result) ← \(m.sender ?? "?")"
            if case .txn(let t) = result {
                key = "\(t.bank ?? "?") \(t.last4 ?? "-") \(t.isCredit ? "in" : "out") name=\(t.name ?? "nil") ← \(m.sender ?? "?")"
            }
            if key.localizedCaseInsensitiveContains(want) {
                shown += 1
                print("[\(m.sender ?? "?")] \(m.body.replacingOccurrences(of: "\n", with: " ").prefix(230))")
            }
        }
        exit(0)
    }
    if CommandLine.arguments.count > 2 {
        print("--- senders per outcome")
        for (k, n) in senders.sorted(by: { $0.value > $1.value }) where n >= 10 {
            print("\(String(n).padding(toLength: 6, withPad: " ", startingAt: 0)) \(k)")
        }
        print("--- account samples")
        for (k, v) in bankSamples.sorted(by: { $0.key < $1.key }) { print(k); for s in v { print("   · \(s)") } }
    }
    print("\(messages.count) messages")
    for (label, n) in tally.sorted(by: { $0.value > $1.value }) {
        print("\(String(n).padding(toLength: 6, withPad: " ", startingAt: 0)) \(label)")
        if label.hasPrefix("UNREAD") { for s in samples[label] ?? [] { print("         · \(s)") } }
    }
    print("accounts:", banks.sorted { $0.value > $1.value }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))
    print("total paise through payments:", paise)
    exit(0)
}

if failures > 0 {
    print("\(failures) failure(s)")
    exit(1)
}
print("parser check ok")
