import SwiftUI

/// The app's frame: each top-level screen with a quiet header, and iOS 26's floating glass tab bar at the
/// bottom (Overview, Activity, Categories, More, and Add set apart). Detail pages give the bar's room back.
struct RootView: View {
    @Environment(Store.self) private var store
    @State private var showingMore = false
    @State private var showingAdd = false

    var body: some View {
        @Bindable var store = store
        NavigationStack(path: $store.path) {
            screen
                // Inside the stack, so the root screen's lists really end above the bar; applied outside, the
                // stack swallowed the inset and the last rows sat under the bar.
                .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Route.self, destination: destination)
        }
        .sheet(isPresented: $showingMore) { MoreSheet() }
        .sheet(isPresented: $showingAdd) { AddSheet() }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.foreground)
        .animation(Theme.quick, value: store.path.isEmpty)
    }

    private var screen: some View {
        Group {
            switch store.screen {
            case .dashboard: DashboardView()
            case .activity: ActivityView()
            case .categories: CategoriesView()
            case .autopays: AutopaysView()
            case .plans: PlansView()
            case .income: IncomeView()
            case .debts: DebtsView()
            case .review: ReviewView()
            case .settings: SettingsView()
            }
        }
        .id(store.screen)
        .transition(.opacity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        // Swipe left or right across the page to move between the bar's tabs; a mostly vertical drag is a scroll.
        .simultaneousGesture(
            DragGesture(minimumDistance: 40).onEnded { drag in
                guard abs(drag.translation.width) > 80, abs(drag.translation.height) < abs(drag.translation.width) / 2,
                    let index = BarTab.allCases.firstIndex(of: BarTab.of(store.screen))
                else { return }
                let next = index + (drag.translation.width < 0 ? 1 : -1)
                guard BarTab.allCases.indices.contains(next), let screen = BarTab.allCases[next].screen else { return }
                store.go(screen)
            })
    }

    private func destination(_ route: Route) -> some View {
        Group {
            switch route {
            case .category(let id): CategoryDetailView(categoryId: id)
            case .payee(let key): PayeeView(key: key)
            case .autopay(let id): AutopayDetailView(id: id)
            case .split(let id): SplitDetailView(id: id)
            case .account(let id): AccountDetailView(id: id)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(Theme.background.ignoresSafeArea())
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            // Zero-height anchor: the toast hangs above the bar without moving any layout.
            Color.clear
                .frame(height: 0)
                .overlay(alignment: .bottom) {
                    if let toast = store.toast {
                        Text(toast)
                            .font(.footnote.weight(.medium))
                            .lineLimit(2)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .panel(fill: Theme.raised, radius: 18)
                            .padding(.bottom, 8)
                            .allowsHitTesting(false)
                            .transition(.offset(y: 12).combined(with: .opacity))
                    }
                }
            if store.path.isEmpty {
                TabBar(onMore: { showingMore = true }, onAdd: { showingAdd = true })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}
