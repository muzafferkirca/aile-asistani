import Foundation
import UserNotifications

enum NotifyKind: String, CaseIterable, Codable, Identifiable {
    case rutin
    case odev
    case kisisel
    case egitim
    case saglik

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rutin: "Rutin"
        case .odev: "Ödev"
        case .kisisel: "Kişisel"
        case .egitim: "Eğitim"
        case .saglik: "Sağlık"
        }
    }
}

struct NotifyTypePref: Codable, Hashable {
    var on: Bool = true
    var beforeMinutes: Int = 0
}

struct NotificationSettings: Codable, Hashable {
    var enabled: Bool = true
    var quietStart: String = "22:00"
    var quietEnd: String = "07:00"
    var types: [String: NotifyTypePref] = Dictionary(
        uniqueKeysWithValues: NotifyKind.allCases.map { ($0.rawValue, NotifyTypePref()) }
    )

    func pref(for kind: NotifyKind) -> NotifyTypePref {
        types[kind.rawValue] ?? NotifyTypePref()
    }
}

enum NotifyResult: Equatable {
    case sent
    case quiet
    case denied
    case disabled
}

@MainActor
enum NotificationManager {
    private static let center = UNUserNotificationCenter.current()

    static func refreshStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    static func requestPermission() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    static func isQuietNow(_ settings: NotificationSettings, now: Date = Date()) -> Bool {
        guard
            let start = minutes(from: settings.quietStart),
            let end = minutes(from: settings.quietEnd)
        else { return false }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Istanbul.timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let current = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)

        if start == end { return false }
        if start < end {
            return current >= start && current < end
        }
        return current >= start || current < end
    }

    static func canDeliver(_ kind: NotifyKind, settings: NotificationSettings, now: Date = Date()) -> NotifyResult {
        guard settings.enabled else { return .disabled }
        guard settings.pref(for: kind).on else { return .quiet }
        if isQuietNow(settings, now: now) { return .quiet }
        return .sent
    }

    static func fireTest(kind: NotifyKind, settings: NotificationSettings) async -> NotifyResult {
        let gate = canDeliver(kind, settings: settings)
        guard gate == .sent else { return gate }

        let status = await refreshStatus()
        guard status == .authorized || status == .provisional else { return .denied }

        let content = UNMutableNotificationContent()
        content.title = kind.title
        content.body = "Deneme bildirimi"
        content.sound = .default
        content.threadIdentifier = kind.rawValue

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "test-\(kind.rawValue)-\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        do {
            try await center.add(request)
            return .sent
        } catch {
            return .denied
        }
    }

    static func scheduleReminder(
        id: UUID,
        title: String,
        remindAt: Date,
        settings: NotificationSettings
    ) async {
        cancelReminder(id: id)
        let kind = NotifyKind.kisisel
        guard settings.enabled, settings.pref(for: kind).on else { return }

        let before = settings.pref(for: kind).beforeMinutes
        let fireDate = remindAt.addingTimeInterval(TimeInterval(-before * 60))
        guard fireDate > Date().addingTimeInterval(2) else { return }

        let status = await refreshStatus()
        guard status == .authorized || status == .provisional else { return }

        let content = UNMutableNotificationContent()
        content.title = "Hatırlatma"
        content.body = title
        content.sound = .default
        content.threadIdentifier = kind.rawValue

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Istanbul.timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        let request = UNNotificationRequest(
            identifier: reminderId(id),
            content: content,
            trigger: trigger
        )
        try? await center.add(request)
    }

    static func cancelReminder(id: UUID) {
        center.removePendingNotificationRequests(withIdentifiers: [reminderId(id)])
        center.removeDeliveredNotifications(withIdentifiers: [reminderId(id)])
    }

    static func rescheduleAll(reminders: [Reminder], settings: NotificationSettings) async {
        for reminder in reminders {
            cancelReminder(id: reminder.id)
            guard let date = parseISO(reminder.remindAt) else { continue }
            await scheduleReminder(id: reminder.id, title: reminder.title, remindAt: date, settings: settings)
        }
    }

    static func notifySharedTask(title: String, settings: NotificationSettings) async {
        guard canDeliver(.rutin, settings: settings) == .sent else { return }
        let status = await refreshStatus()
        guard status == .authorized || status == .provisional else { return }

        let content = UNMutableNotificationContent()
        content.title = "Ortak görev"
        content.body = title
        content.sound = .default
        content.threadIdentifier = NotifyKind.rutin.rawValue
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "task-\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        try? await center.add(request)
    }

    private static func reminderId(_ id: UUID) -> String {
        "reminder-\(id.uuidString)"
    }

    private static func minutes(from hhmm: String) -> Int? {
        let parts = hhmm.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
        return hour * 60 + minute
    }

    private static func parseISO(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = Istanbul.timeZone
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        return formatter.date(from: value)
    }
}
