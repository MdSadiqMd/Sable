import UserNotifications

/// Local reminders for monthly plans (no server). Rebuilt from the plans table each time the app
/// opens or a plan changes, so a payment that already arrived never triggers a reminder.
enum Reminders {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func sync() {
        let cal = Calendar.current
        guard let thisMonth = cal.dateInterval(of: .month, for: .now)?.start,
            let nextMonth = cal.date(byAdding: .month, value: 1, to: thisMonth)
        else { return }
        let plans = Database.shared.plans(month: thisMonth).filter(\.active)

        var requests: [UNNotificationRequest] = []
        for plan in plans {
            // iOS allows 64 pending reminders; two per plan (this month and next) leaves plenty of room.
            for (month, skip) in [(thisMonth, plan.paid), (nextMonth, false)] where !skip {
                guard let fire = cal.date(bySettingHour: 9, minute: 0, second: 0, of: plan.due(in: month)), fire > .now else { continue }
                let content = UNMutableNotificationContent()
                content.title = "\(plan.title) is due today"
                content.body = "\(Money.format(plan.amount)) · marked paid automatically when the payment arrives."
                let trigger = UNCalendarNotificationTrigger(
                    dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)
                requests.append(
                    UNNotificationRequest(identifier: "plan-\(plan.id)-\(Database.monthKey(month))", content: content, trigger: trigger))
            }
        }
        // Money due back or due to be returned: one reminder at 9:00 on the day.
        for debt in Database.shared.debts() where debt.net != 0 {
            guard let due = debt.due, let fire = cal.date(bySettingHour: 9, minute: 0, second: 0, of: due), fire > .now else { continue }
            let content = UNMutableNotificationContent()
            content.title =
                debt.lent
                ? "\(Money.format(debt.open)) from \(debt.name.displayName) is due today"
                : "\(Money.format(debt.open)) to \(debt.name.displayName) is due today"
            content.body = debt.lent ? "Money you lent, expected back today." : "Money you borrowed, to return today."
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)
            requests.append(UNNotificationRequest(identifier: "debt-\(debt.key)", content: content, trigger: trigger))
        }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for request in requests { center.add(request) }
    }
}
