import Foundation
import UserNotifications

@MainActor
@Observable
final class LocalAppStore {
    enum Phase: Equatable {
        case intro
        case login
        case ready
    }

    var phase: Phase = .intro
    var introPage = 0
    var email = ""
    var userId: UUID?
    var message: String?
    var isBusy = false
    var authStatus: UNAuthorizationStatus = .notDetermined
    var permitNote = ""

    var children: [Child] = []
    var tasks: [FamilyTask] = []
    var homework: [Homework] = []
    var reminders: [Reminder] = []
    var events: [TaskEvent] = []
    var calendar: [CalendarEvent] = []
    var routinesByChild: [String: [RoutineItem]] = [:]
    var notify = NotificationSettings()
    var sharedTaskAlerts = true

    private let defaults = UserDefaults.standard
    private let snapshotKeyPrefix = "native.family."
    private let sessionKey = "native.session"
    private let introKey = "native.seenIntro"
    private let notifyKey = "native.notify"
    private let sharedAlertsKey = "native.sharedTaskAlerts"

    static let introPages: [(String, String)] = [
        ("Bugün", "Günün görevleri ve hatırlatmaları tek ekranda."),
        ("Bildirim asistanı", "Kişisel ve ortak uyarılar bu telefonda yerel bildirimle çalışır."),
        ("Aile", "Çocuk profilleri ve görevler cihazda saklanır.")
    ]

    init() {
        restore()
    }

    func restore() {
        if let data = defaults.data(forKey: notifyKey),
           let decoded = try? JSONDecoder().decode(NotificationSettings.self, from: data) {
            notify = decoded
        }
        sharedTaskAlerts = defaults.object(forKey: sharedAlertsKey) as? Bool ?? true

        let seenIntro = defaults.bool(forKey: introKey)
        guard let sessionData = defaults.data(forKey: sessionKey),
              let session = try? JSONDecoder().decode(PersistedSession.self, from: sessionData)
        else {
            phase = seenIntro ? .login : .intro
            return
        }

        email = session.email
        userId = session.userId
        loadSnapshot(for: session.userId)
        phase = .ready
        Task { await refreshAuthStatus() }
    }

    func finishIntro() {
        defaults.set(true, forKey: introKey)
        phase = .login
    }

    func nextIntro() {
        if introPage >= Self.introPages.count - 1 {
            finishIntro()
        } else {
            introPage += 1
        }
    }

    func continueWithEmail(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.contains("@") else {
            message = "Geçerli bir e-posta gir."
            return
        }
        message = nil
        email = trimmed
        let id = stableUserId(for: trimmed)
        userId = id
        if let data = try? JSONEncoder().encode(PersistedSession(email: trimmed, userId: id)) {
            defaults.set(data, forKey: sessionKey)
        }
        defaults.set(true, forKey: introKey)

        if loadSnapshot(for: id) == false {
            seedFamily()
            persist()
        }
        phase = .ready
        Task {
            await refreshAuthStatus()
            await NotificationManager.rescheduleAll(reminders: reminders, settings: notify)
        }
    }

    func signOut() {
        defaults.removeObject(forKey: sessionKey)
        email = ""
        userId = nil
        children = []
        tasks = []
        homework = []
        reminders = []
        events = []
        calendar = []
        routinesByChild = [:]
        phase = .login
        message = nil
    }

    func childName(_ id: UUID?) -> String {
        guard let id, let child = children.first(where: { $0.id == id }) else { return "Aile" }
        return child.name
    }

    func status(for task: FamilyTask, on day: String = Istanbul.todayString()) -> String {
        events.first(where: { $0.taskId == task.id && $0.occurrenceDate == day })?.status ?? "bekliyor"
    }

    func routines(for childId: UUID) -> [RoutineItem] {
        routinesByChild[childId.uuidString] ?? []
    }

    func save(child: Child) {
        if let index = children.firstIndex(where: { $0.id == child.id }) {
            children[index] = child
        } else {
            children.append(child)
        }
        persist()
    }

    func addChild(name: String, birthDate: String, school: String?, grade: String?) {
        let child = Child(
            id: UUID(),
            name: name,
            birthDate: birthDate,
            school: school,
            grade: grade,
            interests: nil,
            goals: nil
        )
        children.append(child)
        persist()
    }

    func addTask(title: String, childId: UUID?) {
        let task = FamilyTask(
            id: UUID(),
            title: title,
            details: nil,
            visibility: "ortak",
            childId: childId,
            dueAt: nil
        )
        tasks.insert(task, at: 0)
        persist()
        guard sharedTaskAlerts else { return }
        Task { await NotificationManager.notifySharedTask(title: title, settings: notify) }
    }

    func complete(task: FamilyTask, childId: UUID?) {
        let day = Istanbul.todayString()
        events.removeAll { $0.taskId == task.id && $0.occurrenceDate == day }
        events.append(
            TaskEvent(
                taskId: task.id,
                occurrenceDate: day,
                status: "tamamlandi",
                createdAt: Istanbul.timestamp(from: Date())
            )
        )
        persist()
    }

    func addReminder(title: String, remindAt: Date) {
        let item = Reminder(
            id: UUID(),
            title: title,
            details: nil,
            remindAt: Istanbul.timestamp(from: remindAt)
        )
        reminders.insert(item, at: 0)
        persist()
        Task {
            await NotificationManager.scheduleReminder(
                id: item.id,
                title: item.title,
                remindAt: remindAt,
                settings: notify
            )
        }
    }

    func deleteReminder(_ reminder: Reminder) {
        reminders.removeAll { $0.id == reminder.id }
        NotificationManager.cancelReminder(id: reminder.id)
        persist()
    }

    func addCalendar(title: String, startsAt: Date) {
        calendar.insert(
            CalendarEvent(
                id: UUID(),
                title: title,
                startsAt: Istanbul.timestamp(from: startsAt),
                visibility: "ortak"
            ),
            at: 0
        )
        persist()
    }

    func saveNotify() {
        if let data = try? JSONEncoder().encode(notify) {
            defaults.set(data, forKey: notifyKey)
        }
        defaults.set(sharedTaskAlerts, forKey: sharedAlertsKey)
        Task { await NotificationManager.rescheduleAll(reminders: reminders, settings: notify) }
    }

    func refreshAuthStatus() async {
        authStatus = await NotificationManager.refreshStatus()
    }

    func requestNotifyPermission() async {
        permitNote = "İzin isteniyor…"
        let granted = await NotificationManager.requestPermission()
        await refreshAuthStatus()
        permitNote = granted ? "İzin verildi." : "İzin verilmedi."
        if granted {
            await NotificationManager.rescheduleAll(reminders: reminders, settings: notify)
        }
    }

    func testNotify(kind: NotifyKind) async {
        await refreshAuthStatus()
        let result = await NotificationManager.fireTest(kind: kind, settings: notify)
        switch result {
        case .sent:
            permitNote = "Deneme gitti."
        case .quiet:
            permitNote = "Bu tür veya sessiz saat kapalı."
        case .disabled:
            permitNote = "Bildirimler kapalı."
        case .denied:
            permitNote = "Önce bildirim izni gerekir."
        }
    }

    private struct PersistedSession: Codable {
        var email: String
        var userId: UUID
    }

    private struct Snapshot: Codable {
        var children: [Child]
        var tasks: [FamilyTask]
        var homework: [Homework]
        var reminders: [Reminder]
        var events: [TaskEvent]
        var calendar: [CalendarEvent]
        var routinesByChild: [String: [RoutineItem]]
    }

    @discardableResult
    private func loadSnapshot(for userId: UUID) -> Bool {
        guard let data = defaults.data(forKey: snapshotKeyPrefix + userId.uuidString),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return false }
        children = snapshot.children
        tasks = snapshot.tasks
        homework = snapshot.homework
        reminders = snapshot.reminders
        events = snapshot.events
        calendar = snapshot.calendar
        routinesByChild = snapshot.routinesByChild
        return true
    }

    private func persist() {
        guard let userId else { return }
        let snapshot = Snapshot(
            children: children,
            tasks: tasks,
            homework: homework,
            reminders: reminders,
            events: events,
            calendar: calendar,
            routinesByChild: routinesByChild
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: snapshotKeyPrefix + userId.uuidString)
        }
    }

    private func stableUserId(for email: String) -> UUID {
        let key = "native.userid.\(email)"
        if let raw = defaults.string(forKey: key), let id = UUID(uuidString: raw) {
            return id
        }
        let id = UUID()
        defaults.set(id.uuidString, forKey: key)
        return id
    }

    private func seedFamily() {
        let nehir = Child(
            id: UUID(),
            name: "Nehir",
            birthDate: "2015-10-04",
            school: "Çekmeköy Merkez Ortaokul",
            grade: "6",
            interests: nil,
            goals: nil
        )
        let eren = Child(
            id: UUID(),
            name: "Eren",
            birthDate: "2020-01-04",
            school: "Kemal Türkler İlkokulu",
            grade: "1",
            interests: nil,
            goals: nil
        )
        children = [nehir, eren]
        tasks = [
            FamilyTask(
                id: UUID(),
                title: "Okul çantasını hazırla",
                details: nil,
                visibility: "ortak",
                childId: nehir.id,
                dueAt: nil
            ),
            FamilyTask(
                id: UUID(),
                title: "Diş fırçala",
                details: nil,
                visibility: "ortak",
                childId: eren.id,
                dueAt: nil
            )
        ]
        homework = []
        reminders = []
        events = []
        calendar = []
        routinesByChild = [
            nehir.id.uuidString: [
                RoutineItem(id: UUID(), title: "Kahvaltı", startsAt: "07:30", endsAt: nil, childId: nehir.id),
                RoutineItem(id: UUID(), title: "Ödev saati", startsAt: "19:00", endsAt: nil, childId: nehir.id)
            ],
            eren.id.uuidString: [
                RoutineItem(id: UUID(), title: "Kahvaltı", startsAt: "08:00", endsAt: nil, childId: eren.id),
                RoutineItem(id: UUID(), title: "Uyku hazırlığı", startsAt: "20:30", endsAt: nil, childId: eren.id)
            ]
        ]
    }
}
