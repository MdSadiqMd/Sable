import AppIntents

/// The Shortcuts action the Message automation runs. Records one bank SMS without opening the app.
struct LogBankSMSIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Bank SMS"
    static let description = IntentDescription("Reads a bank SMS and records the transaction in Sable.")

    @Parameter(title: "Message")
    var message: String

    @Parameter(
        title: "Sender",
        description: "The automation's Message → Sender. Texts from phone numbers are skipped, since banks never send alerts from one.")
    var sender: String?

    // AppIntent's perform() is nonisolated; the database lives on the main actor.
    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: Ingest.ingest(message, source: "sms", sender: sender).message)
    }
}
