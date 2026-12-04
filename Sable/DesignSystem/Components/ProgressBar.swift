import SwiftUI

/// A full-width bar that fills to `fraction`. Scales instead of resizing, so it animates on the GPU.
struct ProgressBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        Capsule()
            .fill(Theme.fill)
            .overlay(alignment: .leading) {
                Capsule().fill(color).scaleEffect(x: max(0.001, min(1, fraction)), anchor: .leading)
            }
            .frame(height: 5)
    }
}
