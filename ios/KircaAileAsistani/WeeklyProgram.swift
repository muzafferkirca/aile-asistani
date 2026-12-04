import SwiftUI
import UIKit

enum WeekProgram {
    static func words(
        for plan: EducationPlan,
        dayISO: String,
        week: [(name: String, iso: String, weekday: Int)]
    ) -> [String] {
        guard plan.kind == "kelime" else { return [] }
        let slots = week.filter { plan.runs(onWeekday: $0.weekday) }
        guard let index = slots.firstIndex(where: { $0.iso == dayISO }), !slots.isEmpty else { return [] }
        let words = plan.words
        let base = words.count / slots.count
        let extra = words.count % slots.count
        var cursor = 0
        for slot in slots.indices {
            let take = base + (slot < extra ? 1 : 0)
            if slot == index {
                return Array(words[cursor..<min(cursor + take, words.count)])
            }
            cursor += take
        }
        return []
    }

    static func homework(for child: Child, dayISO: String, items: [Homework], today: String) -> [Homework] {
        items.filter { item in
            guard item.childId == child.id, item.done != true else { return false }
            if item.dueOn == dayISO { return true }
            return dayISO == today && (item.dueOn ?? "") < today && !(item.dueOn ?? "").isEmpty
        }
    }
}

enum ProgramPDF {
    static func file(children: [Child], plans: [EducationPlan], homework: [Homework]) -> URL? {
        let data = render(children: children, plans: plans, homework: homework)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("haftalik-program.pdf")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    private static func render(children: [Child], plans: [EducationPlan], homework: [Homework]) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        let week = Istanbul.currentWeek()
        let today = Istanbul.todayString()
        return renderer.pdfData { context in
            for child in children {
                for day in week {
                    context.beginPage()
                    draw(child: child, day: day, week: week, plans: plans, homework: homework, today: today, in: page)
                }
            }
        }
    }

    private static func draw(
        child: Child,
        day: (name: String, iso: String, weekday: Int),
        week: [(name: String, iso: String, weekday: Int)],
        plans: [EducationPlan],
        homework: [Homework],
        today: String,
        in page: CGRect
    ) {
        let margin: CGFloat = 40
        var y: CGFloat = 36
        let width = page.width - margin * 2
        y += text("Aile Asistanı · haftalık program", x: margin, y: y, width: width, font: .systemFont(ofSize: 11, weight: .semibold), color: .darkGray)
        y += text(day.name, x: margin, y: y + 4, width: width, font: .systemFont(ofSize: 28, weight: .bold), color: .black)
        let meta = "\(child.name) · \(child.grade ?? "") · \(Istanbul.displayDate(day.iso))"
        y += text(meta, x: margin, y: y + 2, width: width, font: .systemFont(ofSize: 12), color: .darkGray)
        if let school = child.school, !school.isEmpty {
            y += text(school, x: margin, y: y, width: width, font: .systemFont(ofSize: 11), color: .darkGray)
        }
        y += 10
        let path = UIBezierPath()
        path.move(to: CGPoint(x: margin, y: y))
        path.addLine(to: CGPoint(x: page.width - margin, y: y))
        UIColor.black.setStroke()
        path.lineWidth = 1.5
        path.stroke()
        y += 16

        let dayPlans = plans.filter { $0.active && $0.childId == child.id && $0.runs(onWeekday: day.weekday) }
        y = section("Günün işi", y: y, margin: margin, width: width)
        let tasks = dayPlans.filter { $0.kind != "kelime" }
        if tasks.isEmpty {
            y += text("Bu gün için tekrarlayan iş yok.", x: margin, y: y, width: width, font: .systemFont(ofSize: 12), color: .darkGray)
        }
        for task in tasks {
            y += row("\(task.time)  \(task.title)", y: y, margin: margin, width: width)
        }

        y = section("İngilizce", y: y + 8, margin: margin, width: width)
        let words = dayPlans.filter { $0.kind == "kelime" }.flatMap { dayLines(for: $0, dayISO: day.iso, week: week) }
        if words.isEmpty {
            y += text("Bu güne kelime düşmedi.", x: margin, y: y, width: width, font: .systemFont(ofSize: 12), color: .darkGray)
        }
        for (index, word) in words.enumerated() {
            y += row("\(index + 1). \(word)", y: y, margin: margin, width: width)
            y += text("Yaz: ____________________", x: margin + 18, y: y, width: width - 18, font: .systemFont(ofSize: 12), color: .darkGray)
        }

        y = section("Ödev", y: y + 8, margin: margin, width: width)
        let items = WeekProgram.homework(for: child, dayISO: day.iso, items: homework, today: today)
        if items.isEmpty {
            y += text("Bu güne ödev düşmedi.", x: margin, y: y, width: width, font: .systemFont(ofSize: 12), color: .darkGray)
        }
        for item in items {
            let detail = item.detail.map { " — \($0)" } ?? ""
            y += row("\(item.lessonName ?? "Ders") · \(item.title)\(detail)", y: y, margin: margin, width: width)
        }
        _ = text("Bitti ________    Veli ________", x: margin, y: page.height - 56, width: width, font: .systemFont(ofSize: 12), color: .black)
    }

    private static func dayLines(
        for plan: EducationPlan,
        dayISO: String,
        week: [(name: String, iso: String, weekday: Int)]
    ) -> [String] {
        WeekProgram.words(for: plan, dayISO: dayISO, week: week)
    }

    @discardableResult
    private static func section(_ title: String, y: CGFloat, margin: CGFloat, width: CGFloat) -> CGFloat {
        y + 8 + text(title, x: margin, y: y + 8, width: width, font: .systemFont(ofSize: 14, weight: .bold), color: .black)
    }

    @discardableResult
    private static func row(_ title: String, y: CGFloat, margin: CGFloat, width: CGFloat) -> CGFloat {
        let box = UIBezierPath(rect: CGRect(x: margin, y: y + 2, width: 12, height: 12))
        UIColor.black.setStroke()
        box.lineWidth = 1
        box.stroke()
        return 4 + text(title, x: margin + 20, y: y, width: width - 20, font: .systemFont(ofSize: 12), color: .black)
    }

    @discardableResult
    private static func text(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat, font: UIFont, color: UIColor) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let bounds = (value as NSString).boundingRect(
            with: CGSize(width: width, height: 240),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes,
            context: nil
        )
        (value as NSString).draw(
            in: CGRect(x: x, y: y, width: width, height: ceil(bounds.height) + 2),
            withAttributes: attributes
        )
        return ceil(bounds.height) + 4
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct WeeklyProgramView: View {
    @Environment(LocalAppStore.self) private var store
    @State private var childId: UUID?
    @State private var lesson = "Türkçe"
    @State private var title = ""
    @State private var detail = ""
    @State private var due = Date().addingTimeInterval(2 * 24 * 60 * 60)
    @State private var shareURL: URL?
    private let lessons = ["Türkçe", "Matematik", "Fen Bilimleri", "Sosyal Bilgiler", "İngilizce", "Hayat Bilgisi", "Beden Eğitimi", "Görsel Sanatlar", "Müzik", "Diğer"]

    var body: some View {
        List {
            Section {
                Text("Kelime, günlük iş ve ödev çocuğun haftasında durur. A4 çıktısı her gün için ayrı sayfadır.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Gün gün A4 paylaş") {
                    let people = store.children.filter { $0.id == childId }
                    shareURL = ProgramPDF.file(
                        children: people.isEmpty ? store.children : people,
                        plans: store.plans,
                        homework: store.homework
                    )
                }
                .disabled(childId == nil)
            }
            ForEach(store.children) { child in
                Section(child.name) {
                    ForEach(Istanbul.currentWeek(), id: \.iso) { day in
                        dayBlock(child: child, day: day)
                    }
                }
            }
            Section("Ödev ekle") {
                Picker("Çocuk", selection: $childId) {
                    Text("Seç").tag(nil as UUID?)
                    ForEach(store.children) { child in
                        Text(child.name).tag(Optional(child.id))
                    }
                }
                Picker("Ders", selection: $lesson) {
                    ForEach(lessons, id: \.self) { Text($0).tag($0) }
                }
                TextField("Örn. sayfa 42, 1-5", text: $title)
                TextField("Ne yapacak?", text: $detail)
                DatePicker("Teslim", selection: $due, displayedComponents: .date)
                Button("Ödevi kaydet") { saveHomework() }
                    .disabled(childId == nil || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section {
                NavigationLink("Kelime ve tekrar") { EducationView() }
            }
        }
        .clearChrome(when: store.look.usesCustomBackground)
        .navigationTitle("Haftalık program")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
            if let shareURL { ShareSheet(items: [shareURL]) }
        }
        .onAppear {
            if childId == nil { childId = store.children.first?.id }
        }
    }

    private func dayBlock(child: Child, day: (name: String, iso: String, weekday: Int)) -> some View {
        let week = Istanbul.currentWeek()
        let plans = store.plans.filter { $0.active && $0.childId == child.id && $0.runs(onWeekday: day.weekday) }
        let tasks = plans.filter { $0.kind != "kelime" }
        let words = plans.filter { $0.kind == "kelime" }.flatMap { WeekProgram.words(for: $0, dayISO: day.iso, week: week) }
        let homework = WeekProgram.homework(for: child, dayISO: day.iso, items: store.homework, today: Istanbul.todayString())
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(day.name) · \(Istanbul.displayDate(day.iso))").font(.headline)
            if tasks.isEmpty && words.isEmpty && homework.isEmpty {
                Text("Bu gün boş.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(tasks) { plan in
                Text("\(plan.time) · \(plan.title)").font(.footnote)
            }
            ForEach(words, id: \.self) { word in
                Text(word).font(.footnote)
            }
            ForEach(homework) { item in
                Text("Ödev · \(item.lessonName ?? "Ders") · \(item.title)").font(.footnote)
            }
        }
        .padding(.vertical, 2)
    }

    private func saveHomework() {
        guard let childId else { return }
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        store.addHomework(
            title: clean,
            childId: childId,
            lesson: lesson,
            dueOn: Istanbul.isoDate(from: due),
            detail: detail.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        title = ""
        detail = ""
    }
}
