import PhotosUI
import SwiftUI

struct AskAIView: View {
    @Environment(LocalAppStore.self) private var store
    @State private var question = ""
    @State private var note = ""
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Text("Ücretsiz yardımcı. İsim, okul ve e-posta metinden çıkarılır. Cevap kendiliğinden görev olmaz.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextField("Soru", text: $question, axis: .vertical)
                    .lineLimit(3...6)
                Button("Sor") {
                    Task { await ask() }
                }
                .disabled(busy)
                if !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("Son sorular") {
                if store.asks.isEmpty {
                    Text("Henüz soru yok.").foregroundStyle(.secondary)
                }
                ForEach(store.asks.reversed()) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(item.question).font(.headline)
                        Text(item.answer).font(.body)
                        if !item.addedAsTask {
                            Button("Göreve ekle") {
                                store.addAskAsTask(item)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .clearChrome(when: store.look.usesCustomBackground)
        .navigationTitle("AI'ya sor")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func ask() async {
        note = "Düşünüyor…"
        busy = true
        defer { busy = false }
        do {
            try await store.askAI(question: question)
            question = ""
            note = ""
        } catch {
            note = error.localizedDescription
        }
    }
}

struct WeekdaySchedulePicker: View {
    @Binding var weekdays: Set<Int>

    private let options: [(Int, String)] = [
        (2, "Pzt"), (3, "Sal"), (4, "Çar"), (5, "Per"), (6, "Cum"), (7, "Cmt"), (1, "Paz")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("Hafta içi") { weekdays = [2, 3, 4, 5, 6] }
                Button("Hafta sonu") { weekdays = [1, 7] }
                Button("Her gün") { weekdays = Set(1...7) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            HStack(spacing: 6) {
                ForEach(options, id: \.0) { day, label in
                    Button(label) {
                        if weekdays.contains(day) {
                            weekdays.remove(day)
                        } else {
                            weekdays.insert(day)
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(weekdays.contains(day) ? Color.accentColor : Color.secondary)
                    .controlSize(.small)
                }
            }
            Text("Seçilen günlerde aynı saatte tekrar eder.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct EducationView: View {
    @Environment(LocalAppStore.self) private var store
    @State private var childId: UUID?
    @State private var count = "10"
    @State private var time = "19:00"
    @State private var wordDays: Set<Int> = [2, 3, 4, 5, 6]
    @State private var dailyTitle = ""
    @State private var dailyTime = "21:00"
    @State private var dailyDays: Set<Int> = Set(1...7)
    @State private var draft: EducationPlan?
    @State private var note = ""
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Text("Liste sınıfa göre hazırlanır. İsim ve okul gitmez. Aynı kelime bu çocuğa bir daha yazılmaz. Seçtiğin günlerde aynı saatte tekrar eder.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Haftalık kelime") {
                Picker("Çocuk", selection: $childId) {
                    Text("Seç").tag(nil as UUID?)
                    ForEach(store.children) { child in
                        Text("\(child.name) · \(child.grade ?? "")").tag(Optional(child.id))
                    }
                }
                TextField("Kelime sayısı", text: $count)
                    .keyboardType(.numberPad)
                DatePicker(
                    "Saat",
                    selection: Binding(
                        get: { Self.date(from: time) },
                        set: { time = Self.clock($0) }
                    ),
                    displayedComponents: .hourAndMinute
                )
                WeekdaySchedulePicker(weekdays: $wordDays)
                Button("Kelimeleri oluştur") {
                    Task { await makeWords() }
                }
                .disabled(busy || childId == nil || wordDays.isEmpty)
                if !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
                if let draft {
                    ForEach(draft.words, id: \.self) { word in
                        Text(word).font(.footnote)
                    }
                    Button("Programa başla") {
                        store.startPlan(draft)
                        self.draft = nil
                    }
                }
            }
            Section("Tekrarlayan görev") {
                TextField("Örn. çanta kontrolü", text: $dailyTitle)
                Picker("Çocuk", selection: $childId) {
                    ForEach(store.children) { child in
                        Text(child.name).tag(Optional(child.id))
                    }
                }
                DatePicker(
                    "Saat",
                    selection: Binding(
                        get: { Self.date(from: dailyTime) },
                        set: { dailyTime = Self.clock($0) }
                    ),
                    displayedComponents: .hourAndMinute
                )
                WeekdaySchedulePicker(weekdays: $dailyDays)
                Button("Programa ekle") {
                    guard let childId else { return }
                    let title = dailyTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty, !dailyDays.isEmpty else { return }
                    store.addDailyPlan(
                        title: title,
                        childId: childId,
                        time: dailyTime,
                        weekdays: Array(dailyDays)
                    )
                    dailyTitle = ""
                }
            }
            Section("Açık program") {
                let active = store.plans.filter(\.active)
                if active.isEmpty {
                    Text("Açık program yok.").foregroundStyle(.secondary)
                }
                ForEach(active) { plan in
                    NavigationLink {
                        PlanDetailView(planId: plan.id)
                    } label: {
                        planRow(plan)
                    }
                }
            }
        }
        .clearChrome(when: store.look.usesCustomBackground)
        .navigationTitle("Eğitim")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if childId == nil { childId = store.children.first?.id }
        }
    }

    @ViewBuilder
    private func planRow(_ plan: EducationPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(plan.title).font(.headline)
            Text("\(store.childName(plan.childId)) · \(plan.scheduleLabel)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let first = plan.words.first {
                Text(first).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    private func makeWords() async {
        guard let childId else { return }
        note = "Kelimeler hazırlanıyor…"
        busy = true
        defer { busy = false }
        do {
            let value = max(3, min(15, Int(count) ?? 10))
            draft = try await store.createWordDraft(
                childId: childId,
                count: value,
                time: time,
                weekdays: Array(wordDays)
            )
            note = ""
        } catch {
            note = error.localizedDescription
        }
    }

    private static func date(from clock: String) -> Date {
        let bits = clock.split(separator: ":").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Istanbul.timeZone
        var parts = calendar.dateComponents([.year, .month, .day], from: Date())
        parts.hour = bits.first ?? 19
        parts.minute = bits.count > 1 ? bits[1] : 0
        return calendar.date(from: parts) ?? Date()
    }

    private static func clock(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Istanbul.timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}

struct PlanDetailView: View {
    @Environment(LocalAppStore.self) private var store
    let planId: UUID

    private var plan: EducationPlan? {
        store.plans.first { $0.id == planId }
    }

    var body: some View {
        Group {
            if let plan {
                List {
                    Section {
                        LabeledContent("Çocuk", value: store.childName(plan.childId))
                        LabeledContent("Zaman", value: plan.scheduleLabel)
                        LabeledContent("Bugün", value: plan.doneOn == Istanbul.todayString() ? "Tamam" : "Bekliyor")
                    }
                    if plan.kind == "kelime" {
                        Section("Kelime raporu") {
                            if plan.words.isEmpty {
                                Text("Kelime yok.").foregroundStyle(.secondary)
                            }
                            ForEach(Array(plan.words.enumerated()), id: \.offset) { index, word in
                                Text("\(index + 1). \(word)")
                            }
                        }
                    }
                    Section {
                        Button(plan.doneOn == Istanbul.todayString() ? "Bugünü geri al" : "Bugünü tamamla") {
                            store.togglePlanDone(plan.id)
                        }
                        if plan.kind == "kelime" {
                            Button("Yeni kelimeler oluştur") {
                                Task { try? await store.refreshPlanWords(plan.id) }
                            }
                        }
                        Button("Programı kapat", role: .destructive) {
                            store.deactivatePlan(plan.id)
                        }
                    }
                }
                .clearChrome(when: store.look.usesCustomBackground)
                .navigationTitle(plan.title)
                .navigationBarTitleDisplayMode(.inline)
            } else {
                ContentUnavailableView("Program yok", systemImage: "calendar.badge.exclamationmark")
            }
        }
    }
}

struct ParentLineView: View {
    @Environment(LocalAppStore.self) private var store
    @State private var text = ""
    @State private var name: String = ""

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Text("Bu hat iki ebeveyne özel. Ev bilgisayarı yoksa mesaj bu telefonda saklanır. Ses paylaşımı için ev bilgisayarı gerekir.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TextField("Senin adın", text: $name)
                        .onChange(of: name) { _, value in
                            store.saveDisplayName(value)
                        }
                }
            }
            .clearChrome(when: store.look.usesCustomBackground)
            .frame(maxHeight: 160)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if store.hat.isEmpty {
                            Text("Henüz mesaj yok. İlk yazıyı sen bırak.")
                                .foregroundStyle(.secondary)
                                .padding()
                        }
                        ForEach(store.hat) { item in
                            hatBubble(item)
                                .id(item.id)
                        }
                    }
                    .padding()
                }
                .onChange(of: store.hat.count) { _, _ in
                    if let last = store.hat.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }

            HStack {
                TextField("Mesaj", text: $text)
                    .textFieldStyle(.roundedBorder)
                Button("Gönder") {
                    store.sendHat(text: text)
                    text = ""
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .appBackdrop(enabled: store.look.usesCustomBackground)
        .navigationTitle("Bizim hattımız")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = store.displayName }
    }

    private func hatBubble(_ item: HatMessage) -> some View {
        let mine = item.from == store.email
        return HStack {
            if mine { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 4) {
                Text("\(item.name) · \(timeLabel(item.at))")
                    .font(.caption)
                    .foregroundStyle(mine ? Color.white.opacity(0.8) : .secondary)
                Text(item.text)
            }
            .padding(12)
            .background(mine ? Color.accentColor : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(mine ? .white : .primary)
            if !mine { Spacer(minLength: 40) }
        }
    }

    private func timeLabel(_ at: TimeInterval) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "tr_TR")
        formatter.timeZone = Istanbul.timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: at))
    }
}

struct LookSettingsView: View {
    @Environment(LocalAppStore.self) private var store
    @State private var photoItem: PhotosPickerItem?
    @State private var topColor = Color(red: 0.45, green: 0.72, blue: 0.98)
    @State private var bottomColor = Color(red: 0.78, green: 0.90, blue: 1.0)

    var body: some View {
        @Bindable var store = store
        Form {
            Section("Tema") {
                Picker("Tema", selection: $store.look.theme) {
                    Text("Kâğıt").tag("light")
                    Text("Mor kart").tag("violet")
                    Text("Koyu").tag("dark")
                }
                Picker("Yazı", selection: $store.look.textSize) {
                    Text("Normal").tag("normal")
                    Text("Büyük").tag("large")
                }
            }

            Section("Arka plan") {
                Picker("Mod", selection: $store.look.backgroundMode) {
                    ForEach(BackgroundMode.allCases) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.inline)

                Text(backgroundHelp)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if store.look.backgroundMode == BackgroundMode.gradient.rawValue {
                Section("Renk geçişi") {
                    ColorPicker("Üst renk", selection: $topColor, supportsOpacity: false)
                    ColorPicker("Alt renk", selection: $bottomColor, supportsOpacity: false)
                    RoundedRectangle(cornerRadius: 14)
                        .fill(
                            LinearGradient(colors: [topColor, bottomColor], startPoint: .top, endPoint: .bottom)
                        )
                        .frame(height: 88)
                }
            }

            if store.look.backgroundMode == BackgroundMode.image.rawValue {
                Section("Kendi görselin") {
                    PhotosPicker(selection: $photoItem, matching: .any(of: [.images, .screenshots])) {
                        Label(
                            store.customBackgroundData == nil ? "Fotoğraf veya GIF seç" : "Görseli değiştir",
                            systemImage: "photo.on.rectangle"
                        )
                    }
                    if store.customBackgroundData != nil {
                        Button("Görseli kaldır", role: .destructive) {
                            store.clearCustomBackground()
                        }
                    }
                    Text("Sabit durur, kaydırmaz. GIF seçersen döngüde oynar.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if store.look.backgroundMode == BackgroundMode.weather.rawValue {
                Section("Önizleme") {
                    WeatherMotionBackground(weather: store.weather)
                        .frame(height: 140)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .listRowInsets(EdgeInsets())
                    Text("Açık, bulut, yağmur, kar, fırtına, sis ve gece için ayrı döngü.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .clearChrome(when: store.look.usesCustomBackground)
        .navigationTitle("Görünüm")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            topColor = Color(hex: store.look.gradientTop) ?? topColor
            bottomColor = Color(hex: store.look.gradientBottom) ?? bottomColor
        }
        .onChange(of: store.look) { _, value in
            store.look.skyBackground = value.backgroundMode != BackgroundMode.off.rawValue
            store.saveLook()
        }
        .onChange(of: topColor) { _, value in
            store.look.gradientTop = value.hexString()
            store.saveLook()
        }
        .onChange(of: bottomColor) { _, value in
            store.look.gradientBottom = value.hexString()
            store.saveLook()
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    store.setCustomBackground(data)
                }
            }
        }
    }

    private var backgroundHelp: String {
        switch BackgroundMode(rawValue: store.look.backgroundMode) ?? .weather {
        case .weather:
            return "Hava durumuna göre tüm uygulamada sabit animasyonlu gökyüzü."
        case .gradient:
            return "Seçtiğin iki renk tüm uygulamada sabit geçiş yapar."
        case .image:
            return "Galeriden fotoğraf veya GIF; içerik kayarken arka plan sabit kalır."
        case .off:
            return "Sistem arka planı kullanılır."
        }
    }
}

struct ReportView: View {
    @Environment(LocalAppStore.self) private var store

    var body: some View {
        List {
            Section {
                LabeledContent("Tamam", value: "\(store.doneTaskCount())")
                LabeledContent("Açık görev", value: "\(store.openTaskCount())")
            }
            Section("Açık ödev") {
                let open = store.homework.filter { $0.done != true }
                if open.isEmpty {
                    Text("Açık ödev yok.").foregroundStyle(.secondary)
                }
                ForEach(open) { item in
                    VStack(alignment: .leading) {
                        Text(item.title)
                        Text(store.childName(item.childId))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("Tamamlanan") {
                if store.doneLog.isEmpty {
                    Text("Henüz işaretlenen iş yok. İşaretlenince bu listede kalır.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.doneLog.sorted { $0.date > $1.date }) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                        Text("\(Istanbul.displayDate(item.date)) · \(store.childName(item.childId)) · \(item.note)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("Aktif program") {
                let active = store.plans.filter(\.active)
                if active.isEmpty {
                    Text("Yok.").foregroundStyle(.secondary)
                }
                ForEach(active) { plan in
                    NavigationLink {
                        PlanDetailView(planId: plan.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(plan.title) · \(store.childName(plan.childId))")
                            Text(plan.scheduleLabel)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .clearChrome(when: store.look.usesCustomBackground)
        .navigationTitle("Rapor")
        .navigationBarTitleDisplayMode(.inline)
    }
}
