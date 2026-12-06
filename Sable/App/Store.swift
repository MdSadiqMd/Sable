import Observation
import SwiftUI

/// App state the screens share. Lists query the database themselves, keyed on `version`.
@Observable
final class Store {
    private(set) var accounts: [AccountRow] = []
    private(set) var categories: [CategoryRow] = []
    private(set) var reviewCount = 0
    private(set) var version = 0

    private(set) var screen = Screen.dashboard
    /// Where you were before the current screen, for "Go back" from a locked page.
    private(set) var previousScreen = Screen.dashboard
    private(set) var accountFilter: AccountRow?
    var path: [Route] = []
    /// The months the Overview and Categories show; one picker drives both.
    var period = Period.thisMonth
    /// Income and bank details stay hidden until unlocked with the phone's passcode, and hide again when the
    /// app leaves the screen or you leave the page that showed them.
    private(set) var privateUnlocked = false
    private(set) var toast: String?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var categoryById: [Int64: CategoryRow] = [:]

    init() {
        reload()
        // ponytail: photos load once per launch; a new contact's photo shows after the next launch or a Contacts match in Settings.
        ContactPhotos.shared.load()
    }

    func reload() {
        let db = Database.shared
        db.attributeSalaries()
        accounts = db.accounts()
        categories = db.categories()
        categoryById = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        reviewCount = db.reviewCount() + db.unmatchedRepayments().count + db.reviewPayeeCount()
        version += 1
    }

    /// The phone's passcode only, never Face ID: a face can be borrowed while you're asleep, a passcode can't.
    func unlockPrivate() async {
        if await DevicePasscode.confirm(reason: "Show your private details") {
            withAnimation(Theme.quick) { privateUnlocked = true }
        }
    }

    func lockPrivate() { privateUnlocked = false }

    func category(_ id: Int64?) -> CategoryRow? { id.flatMap { categoryById[$0] } }

    // Categories nest to any depth: Bills › Mobile recharge › Mom's phone.

    func children(of id: Int64?) -> [CategoryRow] { categories.filter { $0.parentId == id } }

    /// Root first, ending with the category itself.
    func ancestry(of id: Int64?) -> [CategoryRow] {
        var chain: [CategoryRow] = []
        var current = category(id)
        while let node = current, !chain.contains(node) {  // the contains check guards against a cycle
            chain.insert(node, at: 0)
            current = category(node.parentId)
        }
        return chain
    }

    /// "Bills › Mobile recharge › Mom's phone"
    func path(of id: Int64?) -> String { ancestry(of: id).map(\.name).joined(separator: " › ") }

    /// The category and everything nested under it.
    func subtree(of id: Int64) -> Set<Int64> {
        var result: Set<Int64> = [id]
        var frontier = [id]
        while let next = frontier.popLast() {
            for child in children(of: next) where result.insert(child.id).inserted { frontier.append(child.id) }
        }
        return result
    }

    /// Adds each leaf amount to its category and every ancestor, so a parent's total includes its subcategories.
    func rollUp(_ amounts: [(id: Int64?, amount: Int64)]) -> [Int64?: Int64] {
        var totals: [Int64?: Int64] = [:]
        for (id, amount) in amounts {
            let chain = ancestry(of: id)
            if chain.isEmpty { totals[nil, default: 0] += amount }
            for node in chain { totals[node.id, default: 0] += amount }
        }
        return totals
    }

    /// Sum of known bank and wallet balances (credit cards excluded).
    var bankTotal: Int64? {
        let known = accounts.filter { !$0.isCard && !$0.disabled }.compactMap(\.balance)
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    func go(_ screen: Screen, account: AccountRow? = nil) {
        withAnimation(Theme.quick) {
            if screen != self.screen { previousScreen = self.screen }
            self.screen = screen
            accountFilter = account
            path = []
        }
    }

    func open(_ route: Route) { path.append(route) }

    func show(_ text: String) {
        withAnimation(Theme.drawer) { toast = text }
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            withAnimation(Theme.quick) { toast = nil }
        }
    }
}
