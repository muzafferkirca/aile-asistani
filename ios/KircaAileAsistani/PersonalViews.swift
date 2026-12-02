import SwiftUI

struct CalendarTab: View {
    @Environment(SessionStore.self) private var session
    @State private var title = ""
    @State private var starts = Date()

    var body: some View {
        NavigationStack {
            List {
                Section("Aile takvimi") {
                    if session.calendar.isEmpty {
                        Text("Kayıt yok.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(session.calendar) { event in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.title)
                            Text(Istanbul.displayDate(event.startsAt))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Yeni etkinlik") {
                    TextField("Başlık", text: $title)
                    DatePicker("Başlangıç", selection: $starts)
                    Button("Ekle") {
                        let eventTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !eventTitle.isEmpty else { return }
                        Task {
                            await session.addCalendar(title: eventTitle, startsAt: starts)
                            title = ""
                        }
                    }
                    .disabled(session.isBusy)
                }
                if let message = session.message {
                    Text(message).foregroundStyle(.red)
                }
            }
            .navigationTitle("Takvim")
        }
    }
}

struct MineView: View {
    @Environment(SessionStore.self) private var session
    @State private var title = ""
    @State private var remindAt = Date()

    var body: some View {
        NavigationStack {
            List {
                Section("Hatırlatmalarım") {
                    if session.reminders.isEmpty {
                        Text("Sana özel hatırlatma yok. Diğer ebeveyn bunları görmez.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(session.reminders) { reminder in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reminder.title)
                            Text(Istanbul.displayDate(reminder.remindAt))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Yeni hatırlatma") {
                    TextField("Başlık", text: $title)
                    DatePicker("Zaman", selection: $remindAt)
                    Button("Ekle") {
                        let reminderTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !reminderTitle.isEmpty else { return }
                        Task {
                            await session.addReminder(title: reminderTitle, remindAt: remindAt)
                            title = ""
                        }
                    }
                    .disabled(session.isBusy)
                }
                Section("Sağlık") {
                    Text("Yetişkin ilaç kaydı bir sonraki adımda bu ekrana gelir. Çocuk ilacı yok. Doz uygulama tarafından önerilmez.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Benim")
        }
    }
}

struct MoreView: View {
    @Environment(SessionStore.self) private var session
    @State private var childId: UUID?
    @State private var suggestion = ""
    @State private var sharedAlerts = true
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            List {
                Section("Eğitim önerisi") {
                    Picker("Çocuk", selection: $childId) {
                        Text("Seç").tag(nil as UUID?)
                        ForEach(session.children) { child in
                            Text(child.name).tag(Optional(child.id))
                        }
                    }
                    Button("Bugün için öner") {
                        guard let childId else { return }
                        Task {
                            if let created = await session.requestSuggestion(childId: childId) {
                                suggestion = created.body
                            }
                        }
                    }
                    .disabled(session.isBusy || childId == nil)
                    if !suggestion.isEmpty {
                        Text(suggestion)
                    }
                    Text("Öneri programa kendiliğinden eklenmez.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Bildirim") {
                    Toggle("Ortak görevleri haber ver", isOn: $sharedAlerts)
                    Text("Yerel bildirim kullanılır. Odak ve sessiz anahtar uyarıyı kesebilir. Saat uygulamasına alarm yazılmaz.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Hesap") {
                    LabeledContent("E-posta", value: session.email)
                    Button("Çıkış", role: .destructive) { confirmSignOut = true }
                }
                Section("Hakkında") {
                    LabeledContent("Uygulama", value: "Aile Asistanı")
                    LabeledContent("Sürüm", value: "1.0")
                }
                if let message = session.message {
                    Text(message).foregroundStyle(.red)
                }
            }
            .navigationTitle("Diğer")
            .confirmationDialog("Bu telefondan çıkılsın mı?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Çıkış", role: .destructive) { session.signOut() }
            }
            .onAppear {
                if childId == nil {
                    childId = session.children.first?.id
                }
            }
        }
    }
}

struct ChildModeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let child: Child

    @State private var pin = ""
    @State private var pinAgain = ""
    @State private var unlocked = false
    @State private var routines: [RoutineItem] = []
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Group {
                if unlocked {
                    day
                } else if ChildPin.isSet(for: child.id) {
                    pinGate(setting: false)
                } else {
                    pinGate(setting: true)
                }
            }
            .navigationTitle(child.name)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Ebeveyn") {
                        Task {
                            if await DeviceAuth.confirm(reason: "Ebeveyn ekranına dön") {
                                dismiss()
                            }
                        }
                    }
                }
            }
        }
    }

    private var day: some View {
        List {
            Section("Rutin") {
                if routines.isEmpty {
                    Text("Bu çocuk için rutin yok.")
                        .foregroundStyle(.secondary)
                }
                ForEach(routines) { item in
                    HStack {
                        Text(item.title)
                        Spacer()
                        if let start = item.startsAt {
                            Text(String(start.prefix(5)))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Görev") {
                let mine = session.tasks.filter { $0.childId == child.id }
                if mine.isEmpty {
                    Text("Görev yok.")
                        .foregroundStyle(.secondary)
                }
                ForEach(mine) { task in
                    HStack {
                        Text(task.title)
                        Spacer()
                        if session.status(for: task) == "tamamlandi" {
                            Image(systemName: "checkmark")
                                .foregroundStyle(child.tint)
                        } else {
                            Button("Bitti") {
                                Task { await session.complete(task: task, childId: child.id) }
                            }
                        }
                    }
                }
            }
            if !note.isEmpty {
                Text(note).foregroundStyle(.red)
            }
        }
        .task { await loadRoutines() }
    }

    private func pinGate(setting: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(setting ? "Bu çocuk için 4 haneli PIN belirle. PIN telefonda kalır." : "PIN")
                .foregroundStyle(.secondary)
            SecureField("PIN", text: $pin)
                .keyboardType(.numberPad)
            if setting {
                SecureField("PIN tekrar", text: $pinAgain)
                    .keyboardType(.numberPad)
            }
            Button(setting ? "Kaydet" : "Gir") {
                submit(setting: setting)
            }
            .buttonStyle(.borderedProminent)
            .tint(child.tint)
            if !note.isEmpty {
                Text(note).font(.footnote).foregroundStyle(.red)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func submit(setting: Bool) {
        guard pin.count == 4, pin.allSatisfy(\.isNumber) else {
            note = "PIN 4 rakam olmalı."
            return
        }
        if setting {
            guard pin == pinAgain else {
                note = "İki PIN aynı değil."
                return
            }
            ChildPin.save(pin, for: child.id)
        } else if !ChildPin.matches(pin, childId: child.id) {
            note = "PIN yanlış."
            pin = ""
            return
        }
        note = ""
        unlocked = true
    }

    private func loadRoutines() async {
        do {
            routines = try await session.routines(for: child.id)
        } catch {
            note = error.localizedDescription
        }
    }
}
