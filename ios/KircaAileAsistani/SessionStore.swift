import Foundation

@MainActor
@Observable
final class SessionStore {
    enum Phase: Equatable {
        case loading
        case needsConfig
        case signedOut
        case locked
        case needsFamily
        case ready
    }

    var phase: Phase = .loading
    var email = ""
    var userId: UUID?
    var familyId: UUID?
    var etiket: String?
    var inviteCode: String?
    var message: String?
    var isBusy = false

    var children: [Child] = []
    var tasks: [FamilyTask] = []
    var homework: [Homework] = []
    var reminders: [Reminder] = []
    var events: [TaskEvent] = []
    var calendar: [CalendarEvent] = []

    private var accessToken: String?

    func restore() async {
        guard AppConfig.isConfigured else {
            phase = .needsConfig
            return
        }
        guard KeychainStore.read(key: "refresh") != nil else {
            phase = .signedOut
            return
        }
        phase = .locked
    }

    func unlock() async {
        let allowed = await DeviceAuth.confirm(reason: "Aile Asistanı oturumunu aç")
        guard allowed else {
            message = "Kilit açılmadı."
            return
        }
        await resume()
    }

    func signIn(email: String, password: String) async {
        await authenticate(email: email, password: password, create: false)
    }

    func signUp(email: String, password: String) async {
        await authenticate(email: email, password: password, create: true)
    }

    func createFamily(label: String) async {
        await run {
            let created = try await api().createFamily(label: label)
            familyId = created.aileId
            etiket = label
            inviteCode = created.davetKodu
            phase = .ready
            try await loadContent()
        }
    }

    func joinFamily(code: String, label: String) async {
        await run {
            familyId = try await api().joinFamily(code: code.trimmingCharacters(in: .whitespacesAndNewlines), label: label)
            etiket = label
            phase = .ready
            try await loadContent()
        }
    }

    func reload() async {
        guard familyId != nil, userId != nil else { return }
        do {
            try await loadContent()
        } catch {
            message = error.localizedDescription
        }
    }

    func save(child: Child) async -> Bool {
        var saved = false
        await run {
            try await api().save(child: child)
            try await loadContent()
            saved = true
        }
        return saved
    }

    func routines(for childId: UUID) async throws -> [RoutineItem] {
        try await api().routines(childId: childId)
    }

    func addTask(title: String, childId: UUID?) async {
        guard let familyId, let userId else { return }
        await run {
            try await api().addTask(familyId: familyId, childId: childId, title: title, createdBy: userId)
            try await loadContent()
        }
    }

    func addReminder(title: String, remindAt: Date) async {
        guard let familyId, let userId else { return }
        await run {
            try await api().addReminder(familyId: familyId, ownerId: userId, title: title, remindAt: remindAt)
            try await loadContent()
        }
    }

    func addCalendar(title: String, startsAt: Date) async {
        guard let familyId, let userId else { return }
        await run {
            try await api().addEvent(familyId: familyId, title: title, startsAt: startsAt, createdBy: userId)
            try await loadContent()
        }
    }

    func complete(task: FamilyTask, childId: UUID?) async {
        guard let familyId, let userId else { return }
        await run {
            try await api().completeTask(familyId: familyId, taskId: task.id, userId: userId, childId: childId)
            try await loadContent()
        }
    }

    func requestSuggestion(childId: UUID) async -> Suggestion? {
        var created: Suggestion?
        await run {
            created = try await api().requestSuggestion(childId: childId)
        }
        return created
    }

    func status(for task: FamilyTask, on day: String = Istanbul.todayString()) -> String {
        events.first { $0.taskId == task.id && $0.occurrenceDate == day }?.status ?? "bekliyor"
    }

    func childName(_ id: UUID?) -> String {
        guard let id else { return "Aile" }
        return children.first { $0.id == id }?.name ?? "Çocuk"
    }

    func requestReset(email: String) async {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("@") else {
            message = "E-posta gerekli."
            return
        }
        await run {
            try await api().recover(email: trimmed)
            message = "Sıfırlama bağlantısı e-posta adresine gider."
        }
    }

    func signOut() {
        accessToken = nil
        userId = nil
        familyId = nil
        etiket = nil
        inviteCode = nil
        children = []
        tasks = []
        homework = []
        reminders = []
        events = []
        calendar = []
        KeychainStore.delete(key: "refresh")
        phase = .signedOut
    }

    private func authenticate(email: String, password: String, create: Bool) async {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("@"), password.count >= 6 else {
            message = "E-posta ve en az 6 karakterlik şifre gerekli."
            return
        }
        await run {
            let session = create
                ? try await api().signUp(email: trimmed, password: password)
                : try await api().signIn(email: trimmed, password: password)
            try await apply(session)
            self.email = trimmed
        }
    }

    private func resume() async {
        guard let refresh = KeychainStore.read(key: "refresh") else {
            phase = .signedOut
            return
        }
        await run {
            let session = try await api().refresh(token: refresh)
            try await apply(session)
        }
    }

    private func apply(_ session: AuthSession) async throws {
        guard let access = session.accessToken, let user = session.user else {
            throw APIError(message: "Oturum açılmadı. Postadaki doğrulamayı kontrol et.")
        }
        accessToken = access
        userId = user.id
        email = user.email ?? email
        if let refresh = session.refreshToken {
            KeychainStore.write(key: "refresh", value: refresh)
        }
        let rows = try await memberships()
        if let row = rows.first(where: { $0.userId == user.id }) {
            familyId = row.familyId
            etiket = row.etiket
            phase = .ready
            try await loadContent()
        } else {
            phase = .needsFamily
        }
    }

    private func memberships() async throws -> [Membership] {
        try await api().memberships()
    }

    private func loadContent() async throws {
        guard let familyId, let userId else { return }
        let client = try api()
        async let loadedChildren = client.children(familyId: familyId)
        async let loadedTasks = client.tasks(familyId: familyId)
        async let loadedHomework = client.homework(familyId: familyId)
        async let loadedReminders = client.reminders(ownerId: userId)
        async let loadedEvents = client.events(familyId: familyId)
        async let loadedCalendar = client.calendar(familyId: familyId)
        children = try await loadedChildren
        tasks = try await loadedTasks
        homework = try await loadedHomework
        reminders = try await loadedReminders
        events = try await loadedEvents
        calendar = try await loadedCalendar
    }

    private func api() throws -> SupabaseAPI {
        try SupabaseAPI(accessToken: accessToken)
    }

    private func run(_ work: () async throws -> Void) async {
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            try await work()
        } catch {
            message = error.localizedDescription
        }
    }
}
