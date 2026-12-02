import UIKit

extension LocalAppStore {
    func seedFamily() {
        var nehir = Child(
            id: UUID(), name: "Nehir", birthDate: "2015-10-04",
            school: "Çekmeköy Merkez Ortaokul", grade: "6. sınıf",
            interests: nil, goals: nil, notes: nil, schoolYear: "2026-2027",
            photoJPEG: nil, terms: [TermRecord(), TermRecord()]
        )
        var eren = Child(
            id: UUID(), name: "Eren", birthDate: "2020-01-04",
            school: "Kemal Türkler İlkokulu", grade: "1. sınıf",
            interests: nil, goals: nil, notes: nil, schoolYear: "2026-2027",
            photoJPEG: nil, terms: [TermRecord(), TermRecord()]
        )
        nehir.ensureTerms()
        eren.ensureTerms()
        children = [nehir, eren]
        tasks = [
            FamilyTask(id: UUID(), title: "Okul çantasını hazırla", details: "rutin", visibility: "ortak", childId: nehir.id, dueAt: nil),
            FamilyTask(id: UUID(), title: "Diş fırçala", details: "rutin", visibility: "ortak", childId: eren.id, dueAt: nil)
        ]
        homework = [
            Homework(id: UUID(), title: "Kesirler", lessonName: "Matematik", childId: nehir.id, dueOn: Istanbul.todayString())
        ]
        reminders = []
        events = []
        calendar = []
        plans = []
        asks = []
        routinesByChild = [
            nehir.id.uuidString: [
                RoutineItem(id: UUID(), title: "Uyanma ve hazırlık", startsAt: "07:10", endsAt: nil, childId: nehir.id),
                RoutineItem(id: UUID(), title: "İngilizce çalışma", startsAt: "16:30", endsAt: nil, childId: nehir.id)
            ],
            eren.id.uuidString: [
                RoutineItem(id: UUID(), title: "Okuma çalışması", startsAt: "19:00", endsAt: nil, childId: eren.id),
                RoutineItem(id: UUID(), title: "Uyku hazırlığı", startsAt: "21:00", endsAt: nil, childId: eren.id)
            ]
        ]
    }
}

extension UIImage {
    func resized(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let scale = maxSide / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
