import Foundation
import UserNotifications
import UIKit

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
    var authStatus: UNAuthorizationStatus = .notDetermined
    var permitNote = ""
    var displayName = ""

    var children: [Child] = []
    var tasks: [FamilyTask] = []
    var homework: [Homework] = []
    var reminders: [Reminder] = []
    var events: [TaskEvent] = []
    var calendar: [CalendarEvent] = []
    var routinesByChild: [String: [RoutineItem]] = [:]
    var plans: [EducationPlan] = []
    var asks: [AskRecord] = []
    var seenWords: [String: [String]] = [:]
    var doneLog: [DoneEntry] = []
    var hat: [HatMessage] = []
    var weather: WeatherInfo?
    var notify = NotificationSettings()
    var look = LookSettings()
    var sharedTaskAlerts = true

    private let defaults = UserDefaults.standard
    private let snapshotKeyPrefix = "native.family."
    private let sessionKey = "native.session"
    private let introKey = "native.seenIntro"
    private let notifyKey = "native.notify"
    private let lookKey = "native.look"
    private let sharedAlertsKey = "native.sharedTaskAlerts"
    private let hatKey = "native.hat"
    private let nameKey = "native.displayName"
    private let customBackgroundFile = "custom-background.bin"

    var customBackgroundData: Data? {
        try? Data(contentsOf: customBackgroundURL)
    }

    private var customBackgroundURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(customBackgroundFile)
    }

    static let introPages: [(String, String)] = [
        ("Bugün", "Günün görevleri, hava ve hatırlatmalar tek ekranda."),
        ("Bildirim asistanı", "Kişisel ve ortak uyarılar bu telefonda yerel bildirimle çalışır."),
        ("Aile", "Çocuk profilleri, eğitim ve ebeveyn hattı cihazda saklanır.")
    ]

    init() {
        restore()
    }

    func restore() {
        if let data = defaults.data(forKey: notifyKey),
           let decoded = try? JSONDecoder().decode(NotificationSettings.self, from: data) {
            notify = decoded
        }
        if let data = defaults.data(forKey: lookKey),
           let decoded = try? JSONDecoder().decode(LookSettings.self, from: data) {
            look = decoded
        }
        applyListChrome()
        if let data = defaults.data(forKey: hatKey),
           let decoded = try? JSONDecoder().decode([HatMessage].self, from: data) {
            hat = decoded
        }
        sharedTaskAlerts = defaults.object(forKey: sharedAlertsKey) as? Bool ?? true
        displayName = defaults.string(forKey: nameKey) ?? ""

        let seenIntro = defaults.bool(forKey: introKey)
        guard let sessionData = defaults.data(forKey: sessionKey),
              let session = try? JSONDecoder().decode(PersistedSession.self, from: sessionData)
        else {
            phase = seenIntro ? .login : .intro
            return
        }

        email = session.email
        userId = session.userId
        if displayName.isEmpty {
            displayName = String(email.split(separator: "@").first ?? "Ben")
        }
        loadSnapshot(for: session.userId)
        stripDemoFamilyIfNeeded()
        phase = .ready
        Task {
            await refreshAuthStatus()
            await refreshWeatherIfNeeded()
            await checkDuePlans()
        }
    }

    func finishIntro() {
        defaults.set(true, forKey: introKey)
        phase = .login
    }

    func nextIntro() {
        if introPage >= Self.introPages.count - 1 { finishIntro() } else { introPage += 1 }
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
        if displayName.isEmpty {
            displayName = String(trimmed.split(separator: "@").first ?? "Ben")
            defaults.set(displayName, forKey: nameKey)
        }
        if let data = try? JSONEncoder().encode(PersistedSession(email: trimmed, userId: id)) {
            defaults.set(data, forKey: sessionKey)
        }
        defaults.set(true, forKey: introKey)
        if loadSnapshot(for: id) == false {
            seedFamily()
            persist()
        } else {
            stripDemoFamilyIfNeeded()
        }
        phase = .ready
        Task {
            await refreshAuthStatus()
            await NotificationManager.rescheduleAll(reminders: reminders, settings: notify)
            await refreshWeatherIfNeeded(force: true)
        }
    }

    /// Clears the old Nehir/Eren demo family once so existing installs start empty.
    private func stripDemoFamilyIfNeeded() {
        let key = "native.strippedDemo.v1"
        guard defaults.bool(forKey: key) == false else { return }
        defaults.set(true, forKey: key)

        let demoNames = Set(["Nehir", "Eren"])
        let demoBirths = Set(["2015-10-04", "2020-01-04"])
        let onlyDemo = !children.isEmpty && children.allSatisfy {
            demoNames.contains($0.name) && demoBirths.contains($0.birthDate)
        }
        guard onlyDemo else { return }

        seedFamily()
        persist()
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
        plans = []
        asks = []
        seenWords = [:]
        doneLog = []
        weather = nil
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

    func openTaskCount() -> Int {
        tasks.filter { status(for: $0) != "tamamlandi" }.count
    }

    func doneTaskCount() -> Int {
        tasks.filter { status(for: $0) == "tamamlandi" }.count
    }

    func routines(for childId: UUID) -> [RoutineItem] {
        routinesByChild[childId.uuidString] ?? []
    }

    struct RoutineRow: Identifiable {
        var id: UUID { item.id }
        let item: RoutineItem
        let child: Child
    }

    func allRoutines() -> [RoutineRow] {
        children.flatMap { child in
            routines(for: child.id).map { RoutineRow(item: $0, child: child) }
        }
    }

    func save(child: Child) {
        var item = child
        item.ensureTerms()
        if let index = children.firstIndex(where: { $0.id == item.id }) {
            children[index] = item
        } else {
            children.append(item)
        }
        persist()
    }

    func setChildPhoto(_ childId: UUID, image: UIImage) {
        guard let index = children.firstIndex(where: { $0.id == childId }) else { return }
        let resized = image.resized(maxSide: 900)
        children[index].photoJPEG = resized.jpegData(compressionQuality: 0.82)
        persist()
    }

    func addChild(name: String, birthDate: String, gender: String?, school: String?, grade: String?) {
        var child = Child(
            id: UUID(),
            name: name,
            birthDate: birthDate,
            gender: gender,
            school: school,
            grade: grade,
            interests: nil,
            goals: nil,
            notes: nil,
            schoolYear: "2026-2027",
            photoJPEG: nil,
            terms: [TermRecord(), TermRecord()]
        )
        child.ensureTerms()
        children.append(child)
        persist()
    }

    func deleteChild(_ id: UUID) {
        children.removeAll { $0.id == id }
        tasks = tasks.map { task in
            var copy = task
            if copy.childId == id { copy.childId = nil }
            return copy
        }
        homework.removeAll { $0.childId == id }
        routinesByChild.removeValue(forKey: id.uuidString)
        plans = plans.map { plan in
            var copy = plan
            if copy.childId == id { copy.active = false }
            return copy
        }
        persist()
    }

    func addTask(title: String, childId: UUID?, kind: String = "rutin") {
        let task = FamilyTask(
            id: UUID(),
            title: title,
            details: kind,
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

    func addHomework(title: String, childId: UUID, lesson: String, dueOn: String, detail: String) {
        homework.insert(
            Homework(
                id: UUID(),
                title: title,
                lessonName: lesson,
                childId: childId,
                dueOn: dueOn,
                detail: detail.isEmpty ? nil : detail,
                done: false,
                doneOn: ""
            ),
            at: 0
        )
        persist()
    }

    func toggleHomework(_ id: UUID) {
        guard let index = homework.firstIndex(where: { $0.id == id }) else { return }
        let done = homework[index].done != true
        homework[index].done = done
        homework[index].doneOn = done ? Istanbul.todayString() : ""
        recordDone(
            refId: id,
            kind: "odev",
            title: homework[index].title,
            childId: homework[index].childId,
            note: "\(homework[index].lessonName ?? "Ders") · \(Istanbul.displayDate(homework[index].dueOn ?? ""))",
            on: done
        )
        persist()
    }

    func deleteHomework(_ id: UUID) {
        homework.removeAll { $0.id == id }
        persist()
    }

    func recordDone(refId: UUID, kind: String, title: String, childId: UUID?, note: String, on: Bool) {
        let today = Istanbul.todayString()
        if on {
            guard !doneLog.contains(where: { $0.refId == refId && $0.date == today }) else { return }
            doneLog.append(
                DoneEntry(
                    id: UUID(),
                    date: today,
                    refId: refId,
                    kind: kind,
                    title: title,
                    childId: childId,
                    note: String(note.prefix(180))
                )
            )
            if doneLog.count > 240 { doneLog.removeFirst(doneLog.count - 240) }
        } else {
            doneLog.removeAll { $0.refId == refId && $0.date == today }
        }
    }

    func addReminder(title: String, remindAt: Date) {
        let item = Reminder(id: UUID(), title: title, details: nil, remindAt: Istanbul.timestamp(from: remindAt))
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
            CalendarEvent(id: UUID(), title: title, startsAt: Istanbul.timestamp(from: startsAt), visibility: "ortak"),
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

    func saveLook() {
        if let data = try? JSONEncoder().encode(look) {
            defaults.set(data, forKey: lookKey)
        }
        applyListChrome()
    }

    func setCustomBackground(_ data: Data) {
        let capped = data.count > 8_000_000 ? (UIImage(data: data)?.jpegData(compressionQuality: 0.82) ?? data) : data
        try? capped.write(to: customBackgroundURL, options: .atomic)
        look.backgroundMode = BackgroundMode.image.rawValue
        look.skyBackground = true
        saveLook()
    }

    func clearCustomBackground() {
        try? FileManager.default.removeItem(at: customBackgroundURL)
        if look.backgroundMode == BackgroundMode.image.rawValue {
            look.backgroundMode = BackgroundMode.weather.rawValue
        }
        saveLook()
    }

    func applyListChrome() {
        let clear = look.usesCustomBackground
        UITableView.appearance().backgroundColor = clear ? .clear : .systemBackground
        UICollectionView.appearance().backgroundColor = clear ? .clear : .systemBackground

        let navigation = UINavigationBarAppearance()
        let tab = UITabBarAppearance()
        if clear {
            navigation.configureWithTransparentBackground()
            tab.configureWithTransparentBackground()
        } else {
            navigation.configureWithDefaultBackground()
            tab.configureWithDefaultBackground()
        }
        UINavigationBar.appearance().standardAppearance = navigation
        UINavigationBar.appearance().scrollEdgeAppearance = navigation
        UINavigationBar.appearance().compactAppearance = navigation
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.backgroundColor = clear ? .clear : .systemBackground
                paintChrome(clear: clear, navigation: navigation, tab: tab, in: window)
            }
        }
    }

    private func paintChrome(clear: Bool, navigation: UINavigationBarAppearance, tab: UITabBarAppearance, in view: UIView) {
        if let bar = view as? UINavigationBar {
            bar.standardAppearance = navigation
            bar.scrollEdgeAppearance = navigation
            bar.compactAppearance = navigation
            bar.isTranslucent = true
        }
        if let bar = view as? UITabBar {
            bar.standardAppearance = tab
            bar.scrollEdgeAppearance = tab
            bar.isTranslucent = true
        }
        if clear {
            if let collection = view as? UICollectionView {
                collection.backgroundColor = .clear
                collection.backgroundView = nil
            }
            if let table = view as? UITableView {
                table.backgroundColor = .clear
                table.backgroundView = nil
            }
            let name = NSStringFromClass(type(of: view))
            if name.contains("Background") || name.contains("LayoutContainer") {
                view.backgroundColor = .clear
                view.isOpaque = false
            }
        }
        for subview in view.subviews {
            paintChrome(clear: clear, navigation: navigation, tab: tab, in: subview)
        }
    }

    func saveDisplayName(_ name: String) {
        displayName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
        defaults.set(displayName, forKey: nameKey)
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
        case .sent: permitNote = "Deneme gitti."
        case .quiet: permitNote = "Bu tür veya sessiz saat kapalı."
        case .disabled: permitNote = "Bildirimler kapalı."
        case .denied: permitNote = "Önce bildirim izni gerekir."
        }
    }

    func refreshWeatherIfNeeded(force: Bool = false) async {
        if !force, let weather, Date().timeIntervalSince1970 - weather.at < 30 * 60 { return }
        weather = await WeatherService.shared.load()
    }

    func askAI(question raw: String) async throws {
        let scrubbed = AIAssistant.scrub(raw, email: email, children: children)
        let answer = try await AIAssistant.ask(scrubbed)
        asks.append(AskRecord(id: UUID(), question: scrubbed, answer: answer, at: Date().timeIntervalSince1970, addedAsTask: false))
        asks = Array(asks.suffix(8))
        persist()
    }

    func addAskAsTask(_ ask: AskRecord) {
        guard let index = asks.firstIndex(where: { $0.id == ask.id }) else { return }
        addTask(title: String(ask.question.prefix(80)), childId: nil, kind: "egitim")
        asks[index].addedAsTask = true
        persist()
    }

    func createWordDraft(childId: UUID, count: Int, time: String, weekdays: [Int]) async throws -> EducationPlan {
        guard let child = children.first(where: { $0.id == childId }) else {
            throw AIAssistant.AIError.failed
        }
        let words = try await AIAssistant.createWords(
            grade: child.grade ?? "sınıf",
            count: count,
            avoid: knownWordKeys(childId: childId)
        )
        rememberWords(childId: childId, lines: words)
        return EducationPlan(
            id: UUID(),
            childId: childId,
            cadence: "haftalik",
            time: time,
            title: "İngilizce kelime",
            kind: "kelime",
            words: words,
            generatedAt: Date().timeIntervalSince1970,
            active: false,
            askedOn: "",
            doneOn: "",
            weekdays: weekdays.isEmpty ? Array(1...7) : weekdays
        )
    }

    func startPlan(_ plan: EducationPlan) {
        var item = plan
        item.active = true
        plans.insert(item, at: 0)
        persist()
    }

    func addDailyPlan(title: String, childId: UUID, time: String, weekdays: [Int]) {
        plans.insert(
            EducationPlan(
                id: UUID(),
                childId: childId,
                cadence: "gunluk",
                time: time,
                title: title,
                kind: "gorev",
                words: [],
                generatedAt: Date().timeIntervalSince1970,
                active: true,
                askedOn: "",
                doneOn: "",
                weekdays: weekdays.isEmpty ? Array(1...7) : weekdays
            ),
            at: 0
        )
        persist()
    }

    func togglePlanDone(_ id: UUID) {
        guard let index = plans.firstIndex(where: { $0.id == id }) else { return }
        let today = Istanbul.todayString()
        let done = plans[index].doneOn != today
        plans[index].doneOn = done ? today : ""
        let note = plans[index].words.prefix(6).joined(separator: " · ")
        recordDone(
            refId: id,
            kind: plans[index].kind,
            title: plans[index].title,
            childId: plans[index].childId,
            note: note,
            on: done
        )
        persist()
    }

    func knownWordKeys(childId: UUID) -> [String] {
        let live = plans.filter { $0.childId == childId && $0.kind == "kelime" }.flatMap(\.words)
        rememberWords(childId: childId, lines: live)
        return seenWords[childId.uuidString] ?? []
    }

    func rememberWords(childId: UUID, lines: [String]) {
        let key = childId.uuidString
        var list = seenWords[key] ?? []
        for line in lines {
            let word = AIAssistant.wordKey(line)
            if !word.isEmpty && !list.contains(word) { list.append(word) }
        }
        if list.count > 400 { list.removeFirst(list.count - 400) }
        seenWords[key] = list
        persist()
    }

    func deactivatePlan(_ id: UUID) {
        guard let index = plans.firstIndex(where: { $0.id == id }) else { return }
        plans[index].active = false
        persist()
    }

    func refreshPlanWords(_ id: UUID) async throws {
        guard let index = plans.firstIndex(where: { $0.id == id }) else { return }
        let childId = plans[index].childId
        guard let child = children.first(where: { $0.id == childId }) else { return }
        let words = try await AIAssistant.createWords(
            grade: child.grade ?? "sınıf",
            count: max(3, plans[index].words.count),
            avoid: knownWordKeys(childId: childId)
        )
        plans[index].words = words
        rememberWords(childId: childId, lines: words)
        plans[index].generatedAt = Date().timeIntervalSince1970
        persist()
    }

    func checkDuePlans() async {
        let today = Istanbul.todayString()
        let weekday = Istanbul.weekday()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Istanbul.timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: Date())
        let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        var changed = false
        for index in plans.indices {
            var plan = plans[index]
            guard plan.active, plan.doneOn != today, plan.askedOn != today else { continue }
            guard plan.runs(onWeekday: weekday) else { continue }
            let bits = plan.time.split(separator: ":").compactMap { Int($0) }
            guard bits.count >= 2 else { continue }
            if minutes < bits[0] * 60 + bits[1] { continue }
            plan.askedOn = today
            plans[index] = plan
            changed = true
            let sample = plan.words.prefix(3).joined(separator: ", ")
            let detail = "\(childName(plan.childId)) · \(plan.scheduleLabel)" + (sample.isEmpty ? "" : " · \(sample)")
            await NotificationManager.notifySharedTask(title: "\(plan.title): \(detail)", settings: notify)
        }
        if changed { persist() }
    }

    func sendHat(text: String) {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        guard !trimmed.isEmpty else { return }
        hat.append(
            HatMessage(
                id: UUID(),
                from: email,
                name: displayName.isEmpty ? "Ben" : displayName,
                text: trimmed,
                kind: "yazi",
                at: Date().timeIntervalSince1970
            )
        )
        hat = Array(hat.suffix(80))
        saveHat()
    }

    private func saveHat() {
        if let data = try? JSONEncoder().encode(hat) {
            defaults.set(data, forKey: hatKey)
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
        var plans: [EducationPlan]?
        var asks: [AskRecord]?
        var seenWords: [String: [String]]?
        var doneLog: [DoneEntry]?
    }

    @discardableResult
    private func loadSnapshot(for userId: UUID) -> Bool {
        guard let data = defaults.data(forKey: snapshotKeyPrefix + userId.uuidString),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return false }
        children = snapshot.children.map { child in
            var copy = child
            copy.ensureTerms()
            return copy
        }
        tasks = snapshot.tasks
        homework = snapshot.homework
        reminders = snapshot.reminders
        events = snapshot.events
        calendar = snapshot.calendar
        routinesByChild = snapshot.routinesByChild
        plans = snapshot.plans ?? []
        asks = snapshot.asks ?? []
        seenWords = snapshot.seenWords ?? [:]
        doneLog = snapshot.doneLog ?? []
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
            routinesByChild: routinesByChild,
            plans: plans,
            asks: asks,
            seenWords: seenWords,
            doneLog: doneLog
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

}
