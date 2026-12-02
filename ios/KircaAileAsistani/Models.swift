import Foundation

struct Child: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var birthDate: String
    var school: String?
    var grade: String?
    var interests: String?
    var goals: String?

    enum CodingKeys: String, CodingKey {
        case id, name, school, grade, interests, goals
        case birthDate = "birth_date"
    }
}

struct FamilyTask: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var details: String?
    var visibility: String
    var childId: UUID?
    var dueAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, details, visibility
        case childId = "child_id"
        case dueAt = "due_at"
    }
}

struct Homework: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var lessonName: String?
    var childId: UUID
    var dueOn: String?

    enum CodingKeys: String, CodingKey {
        case id, title
        case lessonName = "lesson_name"
        case childId = "child_id"
        case dueOn = "due_on"
    }
}

struct RoutineItem: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var startsAt: String?
    var endsAt: String?
    var childId: UUID

    enum CodingKeys: String, CodingKey {
        case id, title
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case childId = "child_id"
    }
}

struct Reminder: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var details: String?
    var remindAt: String

    enum CodingKeys: String, CodingKey {
        case id, title, details
        case remindAt = "remind_at"
    }
}

struct CalendarEvent: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var startsAt: String
    var visibility: String

    enum CodingKeys: String, CodingKey {
        case id, title, visibility
        case startsAt = "starts_at"
    }
}

struct TaskEvent: Codable, Hashable {
    var taskId: UUID
    var occurrenceDate: String
    var status: String
    var createdAt: String

    enum CodingKeys: String, CodingKey {
        case status
        case taskId = "task_id"
        case occurrenceDate = "occurrence_date"
        case createdAt = "created_at"
    }
}

struct Suggestion: Codable, Identifiable, Hashable {
    let id: UUID
    var body: String
    var status: String
    var childId: UUID

    enum CodingKeys: String, CodingKey {
        case id, body, status
        case childId = "child_id"
    }
}

struct FamilyCreated: Decodable {
    let aileId: UUID
    let davetKodu: String

    enum CodingKeys: String, CodingKey {
        case aileId = "aile_id"
        case davetKodu = "davet_kodu"
    }
}
