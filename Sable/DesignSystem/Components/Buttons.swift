import SwiftUI

/// Slight shrink while pressed: the only motion on buttons.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(Theme.quick, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressStyle {
    static var press: PressStyle { PressStyle() }
}

/// Small bordered text button for headers and rows.
struct GhostButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 11, weight: .semibold)) }
                Text(title)
            }
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 12)
            .frame(height: 30)
            .panel(fill: Theme.fill, radius: Theme.radius)
        }
        .buttonStyle(.press)
    }
}

struct PrimaryButton: View {
    let title: String
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(disabled ? Theme.muted : Theme.onPrimary)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(disabled ? Theme.fill : Theme.primary, in: .rect(cornerRadius: Theme.radius))
        }
        .buttonStyle(.press)
        .disabled(disabled)
    }
}

/// Red text button at the bottom of sheets and detail screens.
struct DestructiveButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.error).frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(.press)
    }
}

/// Square "+" button for page headers.
struct AddButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).frame(width: 32, height: 32)
        }
        .buttonStyle(.press)
        .accessibilityLabel(label)
    }
}
