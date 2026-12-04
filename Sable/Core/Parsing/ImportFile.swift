import Foundation

/// The text-file import format: messages separated by a blank line. A message may start with a header line
/// `#sms <ISO 8601 time> <sender>` (as written by Seed/export_mac_sms.py), which keeps the time the SMS really
/// arrived and the sender, so the sender check applies and SMS without a date in their text land on the right day.
enum ImportFile {
    struct Message: Equatable {
        let body: String
        var sender: String?
        var at: Date?
    }

    private static let iso = ISO8601DateFormatter()

    static func messages(_ text: String) -> [Message] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: #"\n[ \t]*\n"#, with: "\u{1E}", options: .regularExpression)
            .split(separator: "\u{1E}")
            .compactMap { chunk -> Message? in
                var lines = chunk.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n", omittingEmptySubsequences: false)
                    .map(String.init)
                var message = Message(body: "")
                if let first = lines.first, first.hasPrefix("#sms ") {
                    let fields = first.dropFirst(5).split(separator: " ", maxSplits: 1).map(String.init)
                    message.at = fields.first.flatMap(iso.date(from:))
                    message.sender = fields.count > 1 ? fields[1].trimmingCharacters(in: .whitespaces) : nil
                    lines.removeFirst()
                }
                let body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !body.isEmpty else { return nil }
                return Message(body: body, sender: message.sender, at: message.at)
            }
    }
}
