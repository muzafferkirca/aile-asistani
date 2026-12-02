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
    var routinesByChild: [String: [RoutineItem]] = [:]

    private var accessToken: String?
    private var localMode = !AppConfig.isConfigured

    func restore() async {
        localMode = !AppConfig.isConfigured
        if localMode {
            if LocalVault.loadSession() != nil {
                phase = .locked
            } else {
                phase = .signedOut
            }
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
        if localMode {
            await resumeLocal()
        } else {
            await resume()
        }
    }

    func continueLocal(email rawEmail: String) async {
        let trimmed = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.contains("@") else {
            message = "E-posta gerekli."
            return
        }
        isBusy = true
        message = nil
        defer { isBusy = false }
        self.email = trimmed
        let id = LocalVault.stableUserId(for: trimmed)
        userId = id
        LocalVault.saveSession(email: trimmed, userId: id)
        if let snapshot = LocalVault.loadFamily(for: id) {
            applyLocal(snapshot)
            phase = .ready
        } else {
            phase = .needsFamily
        }
    }

    func signIn(email: String, password: String) async {
        if localMode {
            await continueLocal(email: email)
            return
        }
        await authenticate(email: email, password: password, create: false)
    }

    func signUp(email: String, password: String) async {
        if localMode {
            await continueLocal(email: email)
            return
        }
        await authenticate(email: email, password: password, create: true)
    }

    func createFamily(label: String) async {
        if localMode {
            await run {
                let family = UUID()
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
                familyId = family
                etiket = label
                inviteCode = LocalVault.makeInviteCode()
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
                persistLocal()
                phase = .ready
            }
            return
        }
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
        if localMode {
            message = "Bu TestFlight sürümünde kayıt telefonda kalır. Aileyi bu telefonda kur."
            return
        }
        await run {
            familyId = try await api().joinFamily(code: code.trimmingCharacters(in: .whitespacesAndNewlines), label: label)
            etiket = label
            phase = .ready
            try await loadContent()
        }
    }

    func reload() async {
        if localMode {
            guard let userId, let snapshot = LocalVault.loadFamily(for: userId) else { return }
            applyLocal(snapshot)
            return
        }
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
            if localMode {
                if let index = children.firstIndex(where: { $0.id == child.id }) {
                    children[index] = child
                } else {
                    children.append(child)
                }
                persistLocal()
                saved = true
                return
            }
            try await api().save(child: child)
            try await loadContent()
            saved = true
        }
        return saved
    }

    func routines(for childId: UUID) async throws -> [RoutineItem] {
        if localMode {
            return routinesByChild[childId.uuidString] ?? []
        }
        return try await api().routines(childId: childId)
    }

    func addTask(title: String, childId: UUID?) async {
        guard let familyId, let userId else { return }
        await run {
            if localMode {
                tasks.insert(
                    FamilyTask(
                        id: UUID(),
                        title: title,
                        details: nil,
                        visibility: "ortak",
                        childId: childId,
                        dueAt: nil
                    ),
                    at: 0
                )
                persistLocal()
                return
            }
            try await api().addTask(familyId: familyId, childId: childId, title: title, createdBy: userId)
            try await loadContent()
        }
    }

    func addReminder(title: String, remindAt: Date) async {
        guard let familyId, let userId else { return }
        await run {
            if localMode {
                reminders.insert(
                    Reminder(
                        id: UUID(),
                        title: title,
                        details: nil,
                        remindAt: Istanbul.timestamp(from: remindAt)
                    ),
                    at: 0
                )
                persistLocal()
                return
            }
            try await api().addReminder(familyId: familyId, ownerId: userId, title: title, remindAt: remindAt)
            try await loadContent()
        }
    }

    func addCalendar(title: String, startsAt: Date) async {
        guard let familyId, let userId else { return }
        await run {
            if localMode {
                calendar.insert(
                    CalendarEvent(
                        id: UUID(),
                        title: title,
                        startsAt: Istanbul.timestamp(from: startsAt),
                        visibility: "ortak"
                    ),
                    at: 0
                )
                persistLocal()
                return
            }
            try await api().addEvent(familyId: familyId, title: title, startsAt: startsAt, createdBy: userId)
            try await loadContent()
        }
    }

    func complete(task: FamilyTask, childId: UUID?) async {
        guard let familyId, let userId else { return }
        await run {
            if localMode {
                let day = Istanbul.todayString()
                events.removeAll { $0.taskId == task.id && $0.occurrenceDate == day }
                events.append(
                    TaskEvent(
                        taskId: task.id,
                        occurrenceDate: day,
                        status: "tamam",
                        createdAt: Istanbul.timestamp(from: Date())
                    )
                )
                persistLocal()
                return
            }
            try await api().completeTask(familyId: familyId, taskId: task.id, userId: userId, childId: childId)
            try await loadContent()
        }
    }

    func requestSuggestion(childId: UUID) async -> Suggestion? {
        var created: Suggestion?
        await run {
            if localMode {
                let child = children.first { $0.id == childId }
                let grade = child?.grade ?? "?"
                let body = "\(child?.name ?? "Çocuk") için \(grade). sınıf seviyesinde 10 İngilizce kelime çalışması önerilir. Akşam tekrar için kısa bir görev ekleyebilirsin."
                created = Suggestion(id: UUID(), body: body, status: "bekliyor", childId: childId)
                return
            }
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
        if localMode {
            message = "Bu sürümde şifre yok. E-posta ile devam et."
            return
        }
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
        routinesByChild = [:]
        KeychainStore.delete(key: "refresh")
        LocalVault.clearSession()
        phase = .signedOut
    }

    private func resumeLocal() async {
        guard let session = LocalVault.loadSession() else {
            phase = .signedOut
            return
        }
        email = session.email
        userId = session.userId
        if let snapshot = LocalVault.loadFamily(for: session.userId) {
            applyLocal(snapshot)
            phase = .ready
        } else {
            phase = .needsFamily
        }
    }

    private func applyLocal(_ snapshot: LocalVault.FamilySnapshot) {
        familyId = snapshot.familyId
        etiket = snapshot.etiket
        inviteCode = snapshot.inviteCode
        children = snapshot.children
        tasks = snapshot.tasks
        homework = snapshot.homework
        reminders = snapshot.reminders
        events = snapshot.events
        calendar = snapshot.calendar
        routinesByChild = snapshot.routinesByChild
    }

    private func persistLocal() {
        guard let userId, let familyId else { return }
        LocalVault.saveFamily(
            for: userId,
            snapshot: .init(
                familyId: familyId,
                etiket: etiket,
                inviteCode: inviteCode,
                children: children,
                tasks: tasks,
                homework: homework,
                reminders: reminders,
                events: events,
                calendar: calendar,
                routinesByChild: routinesByChild
            )
        )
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

enum LocalVault {
    struct Session: Codable {
        var email: String
        var userId: UUID
    }

    struct FamilySnapshot: Codable {
        var familyId: UUID
        var etiket: String?
        var inviteCode: String?
        var children: [Child]
        var tasks: [FamilyTask]
        var homework: [Homework]
        var reminders: [Reminder]
        var events: [TaskEvent]
        var calendar: [CalendarEvent]
        var routinesByChild: [String: [RoutineItem]]
    }

    private static let sessionKey = "local.session"
    private static func familyKey(_ userId: UUID) -> String { "local.family.\(userId.uuidString)" }

    static func loadSession() -> Session? {
        guard let data = UserDefaults.standard.data(forKey: sessionKey) else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    static func saveSession(email: String, userId: UUID) {
        let value = Session(email: email, userId: userId)
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: sessionKey)
        }
    }

    static func clearSession() {
        UserDefaults.standard.removeObject(forKey: sessionKey)
    }

    static func loadFamily(for userId: UUID) -> FamilySnapshot? {
        guard let data = UserDefaults.standard.data(forKey: familyKey(userId)) else { return nil }
        return try? JSONDecoder().decode(FamilySnapshot.self, from: data)
    }

    static func saveFamily(for userId: UUID, snapshot: FamilySnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: familyKey(userId))
        }
    }

    static func stableUserId(for email: String) -> UUID {
        let key = "local.userid.\(email.lowercased())"
        if let raw = UserDefaults.standard.string(forKey: key), let id = UUID(uuidString: raw) {
            return id
        }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: key)
        return id
    }

    static func makeInviteCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<6).map { _ in alphabet.randomElement()! })
    }
}
