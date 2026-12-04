import CoreTransferable
import UniformTypeIdentifiers

/// Share-sheet items that build their file only when you pick a destination.
nonisolated struct DatabaseBackup: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { _ in
            SentTransferredFile(try await MainActor.run { try Database.shared.exportCopy() })
        }
        .suggestedFileName("Sable backup.sqlite")
    }
}

nonisolated struct TransactionsCSV: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { _ in
            SentTransferredFile(try await MainActor.run { try Database.shared.exportCSV() })
        }
        .suggestedFileName("Sable transactions.csv")
    }
}

/// Messages the parser couldn't read or skipped, for improving its rules.
nonisolated struct ParserLog: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { _ in
            SentTransferredFile(try await MainActor.run { try Database.shared.exportParserLog() })
        }
        .suggestedFileName("sable-parser-log.jsonl")
    }
}
