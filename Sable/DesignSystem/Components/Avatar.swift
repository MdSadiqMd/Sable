import SwiftUI

/// The contact's photo when the payee is in your Contacts, else the category icon in its colour, else the
/// payee's initials. `key` is the UPI ID or payee key used to find the contact.
struct Avatar: View {
    let name: String
    var category: CategoryRow?
    var key: String? = nil
    var size: CGFloat = 40

    var body: some View {
        if let photo = ContactPhotos.shared.image(for: key, name: name) {
            Image(uiImage: photo).resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle)
        } else {
            Group {
                if let category {
                    Image(systemName: category.icon)
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(Color(category: category.color))
                } else if name == "?" {
                    // Uncategorised
                    Image(systemName: "questionmark").font(.system(size: size * 0.36, weight: .semibold)).foregroundStyle(Theme.muted)
                } else {
                    Text(initials)
                        .font(.system(size: size * (initials.count > 1 ? 0.34 : 0.4), weight: .semibold))
                        .foregroundStyle(Theme.foreground.opacity(0.85))
                }
            }
            .frame(width: size, height: size)
            .background(Color.white.opacity(0.07), in: .circle)
        }
    }

    /// "Meghana Foods" -> "MF", "Rahul" -> "R", "9876543210@ybl" -> "₹".
    private var initials: String {
        let words = name.split(whereSeparator: { !$0.isLetter }).filter { $0.first?.isLetter == true }
        guard name.first?.isLetter == true, let first = words.first?.first else { return "₹" }
        return words.count > 1 ? String(first).uppercased() + String(words[1].first!).uppercased() : String(first).uppercased()
    }
}

/// Rounded-square icon for accounts and other non-person rows.
struct IconTile: View {
    let symbol: String
    var color = Theme.muted
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.4))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(Theme.fill, in: .rect(cornerRadius: Theme.radius))
    }
}

/// Sable's mark, the tally: four strokes and an indigo strike, counting by hand. It draws itself when it
/// appears and again when tapped, the same motion as the app icon's story.
struct LogoMark: View {
    var size: CGFloat = 24
    /// The tile behind the strokes; the app icon's near-black by default. The More sheet passes its own surface
    /// so the mark sits on it without a box.
    var tile = Color(hex: 0x0B0B0D)
    @State private var progress = 1.0

    var body: some View {
        ZStack {
            TallyStrokes(progress: progress).stroke(Theme.foreground, style: StrokeStyle(lineWidth: size * 0.065, lineCap: .round))
            TallyStrike(progress: progress).stroke(Color(hex: 0x7C86E8), style: StrokeStyle(lineWidth: size * 0.065, lineCap: .round))
        }
        .frame(width: size, height: size)
        .background(tile, in: .rect(cornerRadius: size * 0.225))
        .onAppear(perform: draw)
        .onTapGesture(perform: draw)
        .accessibilityLabel("Sable")
    }

    private func draw() {
        progress = 0
        withAnimation(.timingCurve(0.32, 0.72, 0, 1, duration: 0.9)) { progress = 1 }
    }
}

/// The four strokes on a 100-point grid, drawn one after another as `progress` runs from 0 to 1.
nonisolated private struct TallyStrokes: Shape {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 100
        return Path { path in
            for (index, x) in [32.0, 43.5, 55, 66.5].enumerated() {
                // Each stroke takes 30% of the timeline and starts 12% after the one before.
                let t = min(1, max(0, (progress - Double(index) * 0.12) / 0.3))
                guard t > 0 else { continue }
                path.move(to: CGPoint(x: x * unit, y: 31 * unit))
                path.addLine(to: CGPoint(x: x * unit, y: (31 + 38 * t) * unit))
            }
        }
    }
}

/// The strike across them, drawn in the last part of the timeline.
nonisolated private struct TallyStrike: Shape {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 100
        let t = min(1, max(0, (progress - 0.55) / 0.45))
        return Path { path in
            guard t > 0 else { return }
            path.move(to: CGPoint(x: 24 * unit, y: 63 * unit))
            path.addLine(to: CGPoint(x: (24 + 51 * t) * unit, y: (63 - 26 * t) * unit))
        }
    }
}
