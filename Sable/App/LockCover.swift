import SwiftUI

/// With the lock on: hides the screen in the app switcher and asks for Face ID when the app returns.
struct LockCover: View {
    let lock: AppLock
    let active: Bool

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "indianrupeesign.circle.fill").font(.system(size: 44)).foregroundStyle(Theme.foreground)
                if lock.locked && active {
                    Button("Unlock") { Task { await lock.unlock() } }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 20)
                        .frame(height: 40)
                        .panel(fill: Theme.fill, stroke: Theme.input, radius: Theme.radius)
                        .buttonStyle(.press)
                }
            }
        }
        .task(id: active) {
            guard active, lock.locked, !lock.prompted else { return }
            lock.prompted = true
            await lock.unlock()
        }
    }
}
