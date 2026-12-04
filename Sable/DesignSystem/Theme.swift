import SwiftUI

/// Linear's dark theme: near-black canvas, flat panels split by translucent white hairlines, a neutral grey
/// text ladder and one indigo accent. Values follow Linear's published tokens (bg #08090a, panel #0f1011,
/// elevated #191a1b, text #f7f8f8, accent #5e6ad2) and its label palette for status and category colours.
/// Text greys are neutral, without Linear's blue cast (as in Phantom), and both stay above WCAG AA (4.5:1)
/// on the canvas and on cells.
enum Theme {
    static let background = Color(hex: 0x08090A)
    static let surface = Color(hex: 0x141517)
    static let raised = Color(hex: 0x1D1E21)
    static let foreground = Color(hex: 0xF7F8F8)
    static let muted = Color(hex: 0x9C9C9C)
    static let label2 = Color(hex: 0x8A8A8A)
    static let border = Color.white.opacity(0.08)
    static let input = Color.white.opacity(0.10)
    static let fill = Color.white.opacity(0.04)
    static let selected = Color.white.opacity(0.06)
    static let primary = Color(hex: 0x5E6AD2)
    static let onPrimary = Color.white
    // Money: spending stays white and unsigned; green and "+" mark money in or left over; red only for what you
    // owe or overspend. Both are light, low-saturation tints (soft mint, soft rose) so they read clearly on the
    // dark canvas without glare. Colour is never the only cue.
    static let success = Color(hex: 0x9DD4B4)
    static let error = Color(hex: 0xEFAAAA)
    static let warning = Color(hex: 0xF2C94C)
    /// Linear's label colours. Every category colour snaps to the nearest of these by hue (see Color(category:)),
    /// so categories look like one family instead of twenty random tints.
    static let labels: [UInt32] = [0xEB5757, 0xF2994A, 0xF2C94C, 0x4CB782, 0x26B5CE, 0x4EA7FC, 0x5E6AD2, 0xBB87FC, 0xF7A8C6]
    static let labelGrey: UInt32 = 0x95A2B3

    static let radius: CGFloat = 8
    /// T3's --ease-drawer, cubic-bezier(0.32, 0.72, 0, 1): fast start, soft landing.
    static let drawer = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.32)
    static let quick = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.18)
    static let chart = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.6)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// A category's stored colour snapped to the nearest Linear label colour by hue; greys stay grey.
    init(category hex: UInt32) { self.init(hex: Theme.label(for: hex)) }
}

extension View {
    /// Flat surface for cards, matching list cells: a solid fill, no shadow or gradient, and a hairline only when
    /// asked for (inputs). Elevation in the dark comes from slightly lighter fills, not effects.
    func panel(fill: Color = Theme.surface, stroke: Color = .clear, radius: CGFloat = 16) -> some View {
        background(fill, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(stroke, lineWidth: 1))
    }

    /// One list row as its own rounded cell (Phantom-style), instead of rows sharing a bordered panel.
    func cell() -> some View {
        padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.surface, in: .rect(cornerRadius: 16))
            .contentShape(.rect)
    }

    /// T3-style text input.
    func field() -> some View {
        font(.subheadline)
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .panel(fill: Theme.fill, stroke: Theme.input, radius: Theme.radius)
    }

    /// Bottom sheet styling shared by every sheet in the app.
    func sheetStyle(_ detents: Set<PresentationDetent> = [.large]) -> some View {
        presentationDetents(detents)
            .presentationDragIndicator(.visible)
            .presentationBackground(Theme.surface)
    }
}

extension Theme {
    static func label(for hex: UInt32) -> UInt32 {
        func hsb(_ hex: UInt32) -> (h: CGFloat, s: CGFloat) {
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(Color(hex: hex)).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return (h, s)
        }
        let source = hsb(hex)
        if source.s < 0.18 { return labelGrey }
        // Hue is circular: 0.98 is close to 0.02.
        func distance(_ a: CGFloat, _ b: CGFloat) -> CGFloat { min(abs(a - b), 1 - abs(a - b)) }
        return labels.min { distance(hsb($0).h, source.h) < distance(hsb($1).h, source.h) } ?? labelGrey
    }
}
