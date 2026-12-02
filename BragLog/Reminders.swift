import Foundation
import UserNotifications

struct ReminderAccess: Equatable, Sendable {
    var pro = false
    var expires: Date?
}

actor WeeklyReminder {
    static let identifier = "weekly-win"
    static let earlyIdentifier = "weekly-win-early"
    static let legacyEarlyIdentifiers = (1...5).map { earlyIdentifier + "-" + String($0) }
    static let earlyIdentifiers = [earlyIdentifier] + legacyEarlyIdentifiers

    func apply(_ reminder: Reminder, ask: Bool, access: ReminderAccess) async throws -> Bool {
        if Launch.testing { return reminder.enabled && !Launch.testFlag("-deny-notifications") }
        let center = UNUserNotificationCenter.current()
        guard reminder.enabled else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.identifier] + Self.earlyIdentifiers)
            return false
        }
        let state = await center.notificationSettings().authorizationStatus
        let allowed: Bool
        switch state {
        case .authorized, .provisional, .ephemeral: allowed = true
        case .notDetermined where ask:
            allowed = try await center.requestAuthorization(options: [.alert, .sound])
        default: allowed = false
        }
        try Task.checkCancellation()
        if allowed {
            let content = UNMutableNotificationContent()
            content.title = L.t("app.name")
            content.body = L.t("reminder.body")
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.components, repeats: true)
            try await center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger))
            try Task.checkCancellation()
            let calendar = Calendar.journal
            let now = Date()
            let triggers = Self.earlyTriggers(for: reminder, access: access, now: now, calendar: calendar)
            let activeIDs = Set(triggers.map { $0.0 })
            center.removePendingNotificationRequests(withIdentifiers: Self.earlyIdentifiers.filter { !activeIDs.contains($0) })
            for (id, trigger) in triggers {
                try Task.checkCancellation()
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        } else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.identifier] + Self.earlyIdentifiers)
        }
        return allowed
    }

    private static func earlyTriggers(for reminder: Reminder, access: ReminderAccess,
                                      now: Date, calendar: Calendar) -> [(String, UNNotificationTrigger)] {
        if access.pro, let hours = reminder.earlyHours,
           let first = reminder.nextEarlyDate(hours: hours, after: now, calendar: calendar) {
            if let end = access.expires {
                return legacyEarlyIdentifiers.enumerated().compactMap { index, id in
                    guard let date = calendar.date(byAdding: .day, value: index * 7, to: first), date < end
                    else { return nil }
                    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSince(now), repeats: false)
                    return (id, trigger)
                }
            }
            let parts = calendar.dateComponents([.weekday, .hour, .minute], from: first)
            return [(earlyIdentifier, UNCalendarNotificationTrigger(dateMatching: parts, repeats: true))]
        }
        if let date = reminder.oneTimeEarly, date > now {
            return [(earlyIdentifier, UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSince(now), repeats: false))]
        }
        return []
    }
}
