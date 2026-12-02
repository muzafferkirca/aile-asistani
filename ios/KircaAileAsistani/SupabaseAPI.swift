import Foundation

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct SupabaseAPI {
    var accessToken: String?

    private let root: URL
    private let anonKey: String
    private let decoder = JSONDecoder()
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    init(accessToken: String? = nil) throws {
        guard AppConfig.isConfigured, let url = URL(string: AppConfig.supabaseURL) else {
            throw APIError(message: "Supabase adresi henüz yok. Secrets.plist içine URL ve anon anahtar yaz.")
        }
        root = url
        anonKey = AppConfig.supabaseAnonKey
        self.accessToken = accessToken
    }

    func signIn(email: String, password: String) async throws -> AuthSession {
        try await auth(
            path: "token?grant_type=password",
            body: ["email": email, "password": password]
        )
    }

    func signUp(email: String, password: String) async throws -> AuthSession {
        try await auth(path: "signup", body: ["email": email, "password": password])
    }

    func recover(email: String) async throws {
        guard let url = URL(string: "auth/v1/recover", relativeTo: root) else {
            throw APIError(message: "Sıfırlama adresi kurulamadı")
        }
        var request = URLRequest(url: url.absoluteURL)
        request.httpMethod = "POST"
        applyHeaders(to: &request, useUserToken: false)
        request.httpBody = try encoder.encode(["email": email])
        _ = try await send(request)
    }

    func refresh(token: String) async throws -> AuthSession {
        try await auth(path: "token?grant_type=refresh_token", body: ["refresh_token": token])
    }

    func memberships() async throws -> [Membership] {
        try await rest("family_members", query: [
            URLQueryItem(name: "select", value: "family_id,user_id,etiket"),
            URLQueryItem(name: "deleted_at", value: "is.null")
        ])
    }

    func createFamily(label: String) async throws -> FamilyCreated {
        try await rpc("aile_kur", body: ["etiket": label])
    }

    func joinFamily(code: String, label: String) async throws -> UUID {
        let data = try await rpcData("aileye_katil", body: ["kod": code, "etiket": label])
        return try decoder.decode(UUID.self, from: data)
    }

    func children(familyId: UUID) async throws -> [Child] {
        try await rest("children", query: familyQuery(familyId, select: "id,name,birth_date,school,grade,interests,goals"))
    }

    func save(child: Child) async throws {
        try await patch(
            "children",
            id: child.id,
            body: ChildUpdate(
                name: child.name,
                birthDate: child.birthDate,
                school: child.school,
                grade: child.grade,
                interests: child.interests,
                goals: child.goals
            )
        )
    }

    func tasks(familyId: UUID) async throws -> [FamilyTask] {
        try await rest("tasks", query: familyQuery(familyId, select: "id,title,details,visibility,child_id,due_at"))
    }

    func homework(familyId: UUID) async throws -> [Homework] {
        try await rest("homework", query: familyQuery(familyId, select: "id,title,lesson_name,child_id,due_on"))
    }

    func routines(childId: UUID) async throws -> [RoutineItem] {
        try await rest("routine_items", query: [
            URLQueryItem(name: "select", value: "id,title,starts_at,ends_at,child_id"),
            URLQueryItem(name: "child_id", value: "eq.\(childId.uuidString)"),
            URLQueryItem(name: "deleted_at", value: "is.null"),
            URLQueryItem(name: "order", value: "starts_at.asc")
        ])
    }

    func reminders(ownerId: UUID) async throws -> [Reminder] {
        try await rest("reminders", query: [
            URLQueryItem(name: "select", value: "id,title,details,remind_at"),
            URLQueryItem(name: "owner_id", value: "eq.\(ownerId.uuidString)"),
            URLQueryItem(name: "deleted_at", value: "is.null"),
            URLQueryItem(name: "order", value: "remind_at.asc")
        ])
    }

    func events(familyId: UUID) async throws -> [TaskEvent] {
        try await rest("task_events", query: [
            URLQueryItem(name: "select", value: "task_id,occurrence_date,status,created_at"),
            URLQueryItem(name: "family_id", value: "eq.\(familyId.uuidString)"),
            URLQueryItem(name: "order", value: "created_at.desc")
        ])
    }

    func calendar(familyId: UUID) async throws -> [CalendarEvent] {
        try await rest("calendar_events", query: familyQuery(familyId, select: "id,title,starts_at,visibility", order: "starts_at.asc"))
    }

    func suggestions(childId: UUID) async throws -> [Suggestion] {
        try await rest("education_suggestions", query: [
            URLQueryItem(name: "select", value: "id,body,status,child_id"),
            URLQueryItem(name: "child_id", value: "eq.\(childId.uuidString)"),
            URLQueryItem(name: "deleted_at", value: "is.null"),
            URLQueryItem(name: "order", value: "created_at.desc")
        ])
    }

    func addTask(familyId: UUID, childId: UUID?, title: String, createdBy: UUID) async throws {
        let body = NewTask(
            familyId: familyId,
            childId: childId,
            visibility: "aile",
            title: title,
            createdBy: createdBy,
            notifyParents: true,
            recurrence: "tek"
        )
        try await insert("tasks", body: body)
    }

    func addReminder(familyId: UUID, ownerId: UUID, title: String, remindAt: Date) async throws {
        let body = NewReminder(
            familyId: familyId,
            ownerId: ownerId,
            title: title,
            remindAt: Istanbul.timestamp(from: remindAt),
            recurrence: "tek"
        )
        try await insert("reminders", body: body)
    }

    func addEvent(familyId: UUID, title: String, startsAt: Date, createdBy: UUID) async throws {
        let body = NewCalendarEvent(
            familyId: familyId,
            visibility: "aile",
            title: title,
            startsAt: Istanbul.timestamp(from: startsAt),
            createdBy: createdBy
        )
        try await insert("calendar_events", body: body)
    }

    func completeTask(familyId: UUID, taskId: UUID, userId: UUID, childId: UUID?) async throws {
        let body = NewTaskEvent(
            familyId: familyId,
            taskId: taskId,
            occurrenceDate: Istanbul.todayString(),
            status: "tamamlandi",
            byUserId: userId,
            byChildId: childId
        )
        try await insert("task_events", body: body)
    }

    func requestSuggestion(childId: UUID) async throws -> Suggestion {
        guard let url = URL(string: "functions/v1/egitim-oneri", relativeTo: root) else {
            throw APIError(message: "Öneri adresi kurulamadı")
        }
        var request = URLRequest(url: url.absoluteURL)
        request.httpMethod = "POST"
        applyHeaders(to: &request)
        request.httpBody = try encoder.encode(["childId": childId.uuidString])
        let data = try await send(request)
        return try decoder.decode(Suggestion.self, from: data)
    }

    private func auth(path: String, body: [String: String]) async throws -> AuthSession {
        guard let url = URL(string: "auth/v1/\(path)", relativeTo: root) else {
            throw APIError(message: "Giriş adresi kurulamadı")
        }
        var request = URLRequest(url: url.absoluteURL)
        request.httpMethod = "POST"
        applyHeaders(to: &request, useUserToken: false)
        request.httpBody = try encoder.encode(body)
        let data = try await send(request)
        let session = try decoder.decode(AuthSession.self, from: data)
        if session.accessToken == nil {
            throw APIError(message: "Hesap açıldı. Doğrulama postası gelen kutuna düşer. Onaydan sonra giriş yap.")
        }
        return session
    }

    private func rest<T: Decodable>(_ table: String, query: [URLQueryItem]) async throws -> T {
        guard var components = URLComponents(url: root.appendingPathComponent("rest/v1/\(table)"), resolvingAgainstBaseURL: false) else {
            throw APIError(message: "Sorgu adresi kurulamadı")
        }
        components.queryItems = query
        guard let url = components.url else {
            throw APIError(message: "Sorgu adresi kurulamadı")
        }
        var request = URLRequest(url: url.absoluteURL)
        applyHeaders(to: &request)
        let data = try await send(request)
        return try decoder.decode(T.self, from: data)
    }

    private func insert(_ table: String, body: some Encodable) async throws {
        var request = URLRequest(url: root.appendingPathComponent("rest/v1/\(table)"))
        request.httpMethod = "POST"
        applyHeaders(to: &request)
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try encoder.encode(body)
        _ = try await send(request)
    }

    private func patch(_ table: String, id: UUID, body: some Encodable) async throws {
        guard var components = URLComponents(url: root.appendingPathComponent("rest/v1/\(table)"), resolvingAgainstBaseURL: false) else {
            throw APIError(message: "Kayıt adresi kurulamadı")
        }
        components.queryItems = [URLQueryItem(name: "id", value: "eq.\(id.uuidString)")]
        guard let url = components.url else {
            throw APIError(message: "Kayıt adresi kurulamadı")
        }
        var request = URLRequest(url: url.absoluteURL)
        request.httpMethod = "PATCH"
        applyHeaders(to: &request)
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try encoder.encode(body)
        _ = try await send(request)
    }

    private func rpc<T: Decodable>(_ name: String, body: some Encodable) async throws -> T {
        let data = try await rpcData(name, body: body)
        return try decoder.decode(T.self, from: data)
    }

    private func rpcData(_ name: String, body: some Encodable) async throws -> Data {
        var request = URLRequest(url: root.appendingPathComponent("rest/v1/rpc/\(name)"))
        request.httpMethod = "POST"
        applyHeaders(to: &request)
        request.httpBody = try encoder.encode(body)
        return try await send(request)
    }

    private func familyQuery(_ familyId: UUID, select: String, order: String? = nil) -> [URLQueryItem] {
        var items = [
            URLQueryItem(name: "select", value: select),
            URLQueryItem(name: "family_id", value: "eq.\(familyId.uuidString)"),
            URLQueryItem(name: "deleted_at", value: "is.null")
        ]
        if let order {
            items.append(URLQueryItem(name: "order", value: order))
        }
        return items
    }

    private func applyHeaders(to request: inout URLRequest, useUserToken: Bool = true) {
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        let token = useUserToken ? (accessToken ?? anonKey) : anonKey
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError(message: "Sunucu yanıtı okunamadı")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError(message: Self.message(from: data) ?? "İstek tamamlanamadı (\(http.statusCode))")
        }
        return data
    }

    private static func message(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let key = ["error_description", "msg", "message", "hata", "error"].first { json[$0] is String }
        return key.flatMap { json[$0] as? String }
    }
}

struct AuthSession: Decodable {
    var accessToken: String?
    var refreshToken: String?
    var user: AuthUser?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case user
    }
}

struct AuthUser: Decodable {
    let id: UUID
    let email: String?
}

struct Membership: Decodable {
    let familyId: UUID
    let userId: UUID
    let etiket: String?

    enum CodingKeys: String, CodingKey {
        case etiket
        case familyId = "family_id"
        case userId = "user_id"
    }
}

private struct ChildUpdate: Encodable {
    var name: String
    var birthDate: String
    var school: String?
    var grade: String?
    var interests: String?
    var goals: String?

    enum CodingKeys: String, CodingKey {
        case name, school, grade, interests, goals
        case birthDate = "birth_date"
    }
}

private struct NewTask: Encodable {
    var familyId: UUID
    var childId: UUID?
    var visibility: String
    var title: String
    var createdBy: UUID
    var notifyParents: Bool
    var recurrence: String

    enum CodingKeys: String, CodingKey {
        case visibility, title, recurrence
        case familyId = "family_id"
        case childId = "child_id"
        case createdBy = "created_by"
        case notifyParents = "notify_parents"
    }
}

private struct NewReminder: Encodable {
    var familyId: UUID
    var ownerId: UUID
    var title: String
    var remindAt: String
    var recurrence: String

    enum CodingKeys: String, CodingKey {
        case title, recurrence
        case familyId = "family_id"
        case ownerId = "owner_id"
        case remindAt = "remind_at"
    }
}

private struct NewCalendarEvent: Encodable {
    var familyId: UUID
    var visibility: String
    var title: String
    var startsAt: String
    var createdBy: UUID

    enum CodingKeys: String, CodingKey {
        case title, visibility
        case familyId = "family_id"
        case startsAt = "starts_at"
        case createdBy = "created_by"
    }
}

private struct NewTaskEvent: Encodable {
    var familyId: UUID
    var taskId: UUID
    var occurrenceDate: String
    var status: String
    var byUserId: UUID
    var byChildId: UUID?

    enum CodingKeys: String, CodingKey {
        case status
        case familyId = "family_id"
        case taskId = "task_id"
        case occurrenceDate = "occurrence_date"
        case byUserId = "by_user_id"
        case byChildId = "by_child_id"
    }
}
