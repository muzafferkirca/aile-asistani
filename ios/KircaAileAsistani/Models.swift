import Foundation

struct ExamRecord: Codable, Hashable {
    var lesson: String = ""
    var score: String = ""
    var date: String = ""
    var note: String = ""
}

struct TermRecord: Codable, Hashable {
    var exams: [ExamRecord] = [ExamRecord(), ExamRecord()]
    var karne: String = ""
}

struct Child: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var birthDate: String
    var gender: String?
    var school: String?
    var grade: String?
    var interests: String?
    var goals: String?
    var notes: String?
    var schoolYear: String?
    var photoJPEG: Data?
    var terms: [TermRecord]?

    enum CodingKeys: String, CodingKey {
        case id, name, gender, school, grade, interests, goals, notes
        case birthDate = "birth_date"
        case schoolYear = "school_year"
        case photoJPEG = "photo_jpeg"
        case terms
    }

    init(
        id: UUID,
        name: String,
        birthDate: String,
        gender: String? = nil,
        school: String? = nil,
        grade: String? = nil,
        interests: String? = nil,
        goals: String? = nil,
        notes: String? = nil,
        schoolYear: String? = "2026-2027",
        photoJPEG: Data? = nil,
        terms: [TermRecord]? = [TermRecord(), TermRecord()]
    ) {
        self.id = id
        self.name = name
        self.birthDate = birthDate
        self.gender = gender
        self.school = school
        self.grade = grade
        self.interests = interests
        self.goals = goals
        self.notes = notes
        self.schoolYear = schoolYear
        self.photoJPEG = photoJPEG
        self.terms = terms
    }

    var isGirl: Bool { gender == "kız" }
    var isBoy: Bool { gender == "erkek" }

    mutating func ensureTerms() {
        if terms == nil || terms?.count != 2 {
            terms = [TermRecord(), TermRecord()]
        }
        if schoolYear == nil || schoolYear?.isEmpty == true {
            schoolYear = "2026-2027"
        }
    }

    func termAverage(_ index: Int) -> String {
        guard let terms, terms.indices.contains(index) else { return "–" }
        let scores = terms[index].exams.compactMap { Double($0.score.replacingOccurrences(of: ",", with: ".")) }
        guard !scores.isEmpty else { return "–" }
        return String(Int((scores.reduce(0, +) / Double(scores.count)).rounded()))
    }
}

struct EducationPlan: Codable, Identifiable, Hashable {
    let id: UUID
    var childId: UUID
    var cadence: String
    var time: String
    var title: String
    var kind: String
    var words: [String]
    var generatedAt: TimeInterval
    var active: Bool
    var askedOn: String
    var doneOn: String
    /// Calendar weekday numbers: 1=Pazar … 7=Cumartesi. Nil/empty → her gün.
    var weekdays: [Int]?

    var effectiveWeekdays: [Int] {
        let values = weekdays ?? []
        return values.isEmpty ? Array(1...7) : values.sorted()
    }

    func runs(onWeekday day: Int) -> Bool {
        effectiveWeekdays.contains(day)
    }

    var scheduleLabel: String {
        let set = Set(effectiveWeekdays)
        if set.count == 7 { return "Her gün · \(time)" }
        if set == Set([2, 3, 4, 5, 6]) { return "Hafta içi · \(time)" }
        if set == Set([1, 7]) { return "Hafta sonu · \(time)" }
        let names = [1: "Paz", 2: "Pzt", 3: "Sal", 4: "Çar", 5: "Per", 6: "Cum", 7: "Cmt"]
        let days = effectiveWeekdays.compactMap { names[$0] }.joined(separator: ", ")
        return "\(days) · \(time)"
    }
}

struct AskRecord: Codable, Identifiable, Hashable {
    let id: UUID
    var question: String
    var answer: String
    var at: TimeInterval
    var addedAsTask: Bool
}

struct HatMessage: Codable, Identifiable, Hashable {
    let id: UUID
    var from: String
    var name: String
    var text: String
    var kind: String
    var at: TimeInterval
}

struct LookSettings: Codable, Hashable {
    var theme: String = "light"
    var textSize: String = "normal"
    /// weather | gradient | image | off
    var backgroundMode: String = "weather"
    var gradientTop: String = "73B8FA"
    var gradientBottom: String = "C7E6FF"
    /// Kept for older installs; maps into backgroundMode when decoding.
    var skyBackground: Bool = true

    enum CodingKeys: String, CodingKey {
        case theme, textSize, backgroundMode, gradientTop, gradientBottom, skyBackground
    }

    init(
        theme: String = "light",
        textSize: String = "normal",
        backgroundMode: String = "weather",
        gradientTop: String = "73B8FA",
        gradientBottom: String = "C7E6FF",
        skyBackground: Bool = true
    ) {
        self.theme = theme
        self.textSize = textSize
        self.backgroundMode = backgroundMode
        self.gradientTop = gradientTop
        self.gradientBottom = gradientBottom
        self.skyBackground = skyBackground
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        theme = try container.decodeIfPresent(String.self, forKey: .theme) ?? "light"
        textSize = try container.decodeIfPresent(String.self, forKey: .textSize) ?? "normal"
        gradientTop = try container.decodeIfPresent(String.self, forKey: .gradientTop) ?? "73B8FA"
        gradientBottom = try container.decodeIfPresent(String.self, forKey: .gradientBottom) ?? "C7E6FF"
        skyBackground = try container.decodeIfPresent(Bool.self, forKey: .skyBackground) ?? true
        if let mode = try container.decodeIfPresent(String.self, forKey: .backgroundMode) {
            backgroundMode = mode
        } else {
            backgroundMode = skyBackground ? "weather" : "off"
        }
    }

    var usesCustomBackground: Bool {
        backgroundMode != "off"
    }
}

struct WeatherInfo: Codable, Hashable {
    var at: TimeInterval
    var place: String
    var temp: Double
    var feels: Double
    var wind: Double
    var rain: Int
    var label: String
    var code: Int
    var isDay: Bool
    var error: Bool = false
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
    var detail: String? = nil
    var done: Bool? = nil
    var doneOn: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, detail, done
        case lessonName = "lesson_name"
        case childId = "child_id"
        case dueOn = "due_on"
        case doneOn = "done_on"
    }
}

struct DoneEntry: Codable, Identifiable, Hashable {
    let id: UUID
    var date: String
    var refId: UUID
    var kind: String
    var title: String
    var childId: UUID?
    var note: String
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
