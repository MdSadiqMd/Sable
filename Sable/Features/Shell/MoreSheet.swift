import SwiftUI

/// Everything that isn't one of the bar's three places: one tap to any screen, and your accounts.
struct MoreSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    private let grid = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
    private let screens: [Screen] = [.autopays, .plans, .debts, .income, .review, .settings]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 8) {
                    LogoMark(size: 26, tile: Theme.surface)
                    Text("Sable").font(.headline)
                }
                LazyVGrid(columns: grid, spacing: 10) {
                    ForEach(screens, id: \.self) { screen in tile(screen) }
                }
                if !store.accounts.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(store.accounts.count == 1 ? "Account" : "Accounts")
                        VStack(spacing: 0) {
                            ForEach(store.accounts) { account in
                                Button {
                                    dismiss()
                                    store.go(.dashboard)
                                    store.open(.account(account.id))
                                } label: {
                                    HStack(spacing: 10) {
                                        BankLogo(bank: account.bank, size: 26)
                                        Text(account.title).font(.subheadline).lineLimit(1)
                                        if account.disabled { Badge(text: "Disabled", color: Theme.label2) }
                                        Spacer(minLength: 8)
                                        if let balance = account.balance {
                                            Text(Money.format(balance)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.muted)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.press)
                            }
                        }
                        .panel(fill: Theme.fill)
                    }
                }
            }
            .padding(20)
            .padding(.top, 6)
        }
        .sheetStyle([.medium, .large])
    }

    private func tile(_ screen: Screen) -> some View {
        Button {
            dismiss()
            store.go(screen)
        } label: {
            VStack(spacing: 8) {
                Image(systemName: screen.icon)
                    .font(.system(size: 18, weight: .medium))
                    .frame(height: 24)
                    .overlay(alignment: .topTrailing) {
                        if screen == .review && store.reviewCount > 0 {
                            Text(store.reviewCount > 99 ? "99+" : "\(store.reviewCount)")
                                .lineLimit(1)
                                .fixedSize()
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.background)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(Theme.error, in: .capsule)
                                .offset(x: 12, y: -6)
                        }
                    }
                Text(screen.rawValue).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(store.screen == screen ? Theme.foreground : Theme.muted)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(store.screen == screen ? Color.white.opacity(0.08) : Theme.fill, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border, lineWidth: 1))
        }
        .buttonStyle(.press)
    }
}

/// The add button's menu: paste bank SMS right here, or start a payment, a split or a monthly payment.
struct AddSheet: View {
    @Environment(Store.self) private var store
    @State private var addingPayment = false
    @State private var splitting = false
    @State private var planning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add").font(.headline).padding(.horizontal, 20)
            Composer()
            VStack(spacing: 8) {
                action("Payment", detail: "Cash, or anything an SMS missed", icon: "indianrupeesign") { addingPayment = true }
                action("Split a bill", detail: "Share it and get paid back by UPI", icon: "person.2") { splitting = true }
                action("Monthly payment", detail: "Rent, money home, a maid or a tutor", icon: "calendar") { planning = true }
            }
            .padding(.horizontal, 20)
            Spacer(minLength: 0)
        }
        .padding(.top, 22)
        .sheetStyle([.medium])
        .sheet(isPresented: $addingPayment) { AddTransactionSheet() }
        .sheet(isPresented: $splitting) { SplitSheet(bill: nil, theyPaid: false) }
        .sheet(isPresented: $planning) { PlanSheet(plan: nil) }
    }

    private func action(_ title: String, detail: String, icon: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.07), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.label2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.fill, in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.press)
    }
}
