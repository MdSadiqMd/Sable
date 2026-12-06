# Sable

Personal, offline money tracker for iOS. Reads bank SMS with fixed rules (no AI, no servers) and keeps everything in a local SQLite file.

## Build

    nix run nixpkgs#xcodegen -- generate   # creates Sable.xcodeproj from project.yml
    open Sable.xcodeproj

## Parser check

    swiftc -swift-version 5 Sable/Core/Money.swift Sable/Core/Models/Period.swift Sable/Core/Models/Dashboard.swift Sable/Core/Models/Income.swift Sable/Core/Services/Vault.swift Sable/Core/Hash.swift Sable/Core/Parsing/*.swift ParserCheck/main.swift -o /tmp/parsercheck && /tmp/parsercheck

## Importing PhonePe and Google Pay statements

    nix shell nixpkgs#poppler-utils -c python3 Seed/build_seed.py \
        --phonepe PhonePe_Transaction_Statement.csv --gpay gpay_statement.pdf

Writes `Seed/out/sable-seed.json` (git-ignored, it's your money). Send it to the phone (AirDrop or Files), then in Sable:
More, Settings, Import a seed file. Payments are matched by UPI reference, so importing again adds nothing twice; payees
the rules can't label land in Review. `python3 Seed/build_seed.py --selftest` checks the labelling rules.


## Installing on your iPhone (personal use, no App Store)

1. Xcode → Settings → Accounts → add your Apple Account. That gives you a free "Personal Team".
2. Find its team ID (Xcode → Settings → Accounts → your team, or `security find-identity -v -p codesigning` after the
   first signing) and add `DEVELOPMENT_TEAM: <ID>` and `CODE_SIGN_STYLE: Automatic` under `targets.Sable.settings.base`
   in `project.yml`, then regenerate. (Setting the team in Xcode's Signing tab is lost on the next regenerate.) If
   Xcode says the bundle ID is taken, change `PRODUCT_BUNDLE_IDENTIFIER` once and keep it from then on.
3. Plug in the iPhone, trust the Mac, choose the iPhone as the run destination and press Run.
4. On the iPhone: Settings → Privacy & Security → Developer Mode → on (it restarts). Then Settings → General →
   VPN & Device Management → your Apple Account → Trust.

A free team's app stops opening after 7 days. Plug in and press Run again: same bundle ID, so the data stays (it's
an update, not a reinstall). Deleting the app deletes the data, so back up first (More → Settings → Back up). A paid
Apple Developer Program membership signs for a year.

Then set up SMS capture: More → Settings → Automatic SMS capture lists the Shortcuts automation steps.

## Past SMS (back-fill)

iOS gives no app access to SMS history; the automation only sees new messages. If Messages in iCloud (or Text
Message Forwarding) is on, the Mac has the history:

    python3 Seed/export_mac_sms.py --since 2024-04-01     # needs Full Disk Access for the terminal

It copies `~/Library/Messages/chat.db`, keeps only business senders whose text looks like money, and writes
`Seed/out/sms-history.txt` with each message's real time and sender. Put it in the **Sable** folder in the Files app
(AirDrop, or from a Mac: `xcrun devicectl device copy to --device <udid> --source Seed/out/sms-history.txt
--destination Documents/sms-history.txt --domain-type appDataContainer --domain-identifier com.sadiq.sable`). Any
`.txt` or seed `.json` in that folder is imported the next time Sable opens, then removed. Messages already stored
are skipped, and payments already imported from statements are matched by UPI reference. `--selftest` checks it on
a made-up database.

A fresh PhonePe statement (CSV) or Google Pay statement (PDF) dropped in the same folder imports on the phone too,
matched by UPI reference, so nothing already there is added twice.

A labels file in the same folder, `{"labels": {"PAYEE KEY": "Food", "ZUDIO": "Shopping"}}`, files those payees
(category paths use " › "); it never overrides a category you chose yourself.

To see what the parser makes of an export before importing it: `/tmp/parsercheck Seed/out/sms-history.txt`
(after building the parser check above), or `… show <text>` to print the messages behind one outcome.

## Improving the parser

Every SMS is stored with the parser version that read it. Ones it couldn't read wait in Review; More → Settings →
Export parser log writes them (and skipped ones, with the reason) as JSON lines, OTP-like numbers masked. Fix the
rule in `Sable/Core/Parsing`, add the message to `ParserCheck/main.swift`, bump `SMSParser.version`: on the next
launch the app re-reads every message an older version couldn't.
