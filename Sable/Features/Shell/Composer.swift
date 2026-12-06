import SwiftUI

/// Paste bank SMS here (in the Add sheet): older messages copied from Messages, or tests in the simulator.
/// Messages separated by an empty line are read one by one.
struct Composer: View {
    @Environment(Store.self) private var store
    @State private var text = ""
    @State private var sent = 0
    @FocusState private var focused: Bool

    var body: some View {
        let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        HStack(alignment: .bottom, spacing: 8) {
            TextField("", text: $text, prompt: Text("Paste a bank SMS").foregroundStyle(Theme.muted), axis: .vertical)
                .font(.subheadline)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.vertical, 9)

            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(empty ? Theme.label2 : Theme.onPrimary)
                    .frame(width: 32, height: 32)
                    .background(empty ? Theme.selected : Theme.primary, in: .circle)
                    .animation(Theme.quick, value: empty)
            }
            .buttonStyle(.press)
            .disabled(empty)
            .accessibilityLabel("Add")
        }
        .padding(.leading, 16)
        .padding(.trailing, 5)
        .padding(.vertical, 5)
        .panel(stroke: focused ? Theme.input : Theme.border, radius: 21)
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .sensoryFeedback(.impact(weight: .light), trigger: sent)
    }

    private func send() {
        let outcomes = text.split(separator: /\n\s*\n/)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { Ingest.ingest($0, source: "paste") }
        guard !outcomes.isEmpty else { return }
        text = ""
        focused = false
        sent += 1
        store.reload()
        let recorded = outcomes.filter(\.recorded).count
        store.show(outcomes.count == 1 ? outcomes[0].message : "\(recorded) of \(outcomes.count) recorded")
    }
}
