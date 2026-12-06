import Foundation

/// The top-level screens: three on the tab bar, the rest under More.
enum Screen: String, CaseIterable {
    case dashboard = "Overview"
    case activity = "Activity"
    case categories = "Categories"
    case autopays = "AutoPay"
    case plans = "Monthly"
    case income = "Income"
    case debts = "Splits & debts"
    case review = "Review"
    case settings = "Settings"

    var icon: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .activity: "list.bullet"
        case .categories: "circle.hexagongrid"
        case .autopays: "arrow.triangle.2.circlepath"
        case .plans: "calendar"
        case .income: "lock"
        case .debts: "person.2"
        case .review: "tray"
        case .settings: "gearshape"
        }
    }
}

/// Screens pushed on top of a top-level screen.
enum Route: Hashable {
    case category(Int64?)  // nil: uncategorized
    case payee(String)
    case autopay(Int64)
    case split(Int64)
    case account(Int64)
}

/// The floating bar's four places. Everything else lives under More.
enum BarTab: CaseIterable, Identifiable {
    case overview, activity, categories, more
    var id: Self { self }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .activity: "Activity"
        case .categories: "Categories"
        case .more: "More"
        }
    }

    func icon(selected: Bool) -> String {
        switch self {
        case .overview: selected ? "square.grid.2x2.fill" : "square.grid.2x2"
        case .activity: selected ? "list.bullet.rectangle.fill" : "list.bullet.rectangle"
        case .categories: selected ? "chart.pie.fill" : "chart.pie"
        case .more: "ellipsis"
        }
    }

    var screen: Screen? {
        switch self {
        case .overview: .dashboard
        case .activity: .activity
        case .categories: .categories
        case .more: nil
        }
    }

    static func of(_ screen: Screen) -> BarTab {
        switch screen {
        case .dashboard: .overview
        case .activity: .activity
        case .categories: .categories
        default: .more
        }
    }
}
