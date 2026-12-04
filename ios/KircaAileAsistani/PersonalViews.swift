import SwiftUI

struct CalendarTab: View {
    @Environment(LocalAppStore.self) private var store
    @State private var title = ""
    @State private var starts = Date()

    var body: some View {
        NavigationStack {
            List {
                Section("Aile takvimi") {
                    if store.calendar.isEmpty {
                        Text("Kayıt yok.").foregroundStyle(.secondary)
                    }
                    ForEach(store.calendar) { event in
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
                        store.addCalendar(title: eventTitle, startsAt: starts)
                        title = ""
                    }
                }
            }
            .clearChrome(when: store.look.usesCustomBackground)
            .navigationTitle("Takvim")
        }
    }
}

struct MineView: View {
    @Environment(LocalAppStore.self) private var store
    @State private var title = ""
    @State private var remindAt = Date().addingTimeInterval(60 * 5)

    var body: some View {
        NavigationStack {
            List {
                Section("Hatırlatmalarım") {
                    if store.reminders.isEmpty {
                        Text("Sana özel hatırlatma yok. Diğer ebeveyn bunları görmez.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.reminders) { reminder in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reminder.title)
                            Text(Istanbul.displayDate(reminder.remindAt))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .swipeActions {
                            Button("Sil", role: .destructive) {
                                store.deleteReminder(reminder)
                            }
                        }
                    }
                }
                Section("Yeni hatırlatma") {
                    TextField("Başlık", text: $title)
                    DatePicker("Zaman", selection: $remindAt)
                    Button("Ekle") {
                        let reminderTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !reminderTitle.isEmpty else { return }
                        store.addReminder(title: reminderTitle, remindAt: remindAt)
                        title = ""
                        remindAt = Date().addingTimeInterval(60 * 5)
                    }
                    Text("Eklenince yerel bildirim zamanlanır.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Sağlık") {
                    Text("Yetişkin ilaç kaydı bir sonraki adımda bu ekrana gelir. Çocuk ilacı yok. Doz uygulama tarafından önerilmez.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .clearChrome(when: store.look.usesCustomBackground)
            .navigationTitle("Benim")
        }
    }
}

struct MoreView: View {
    @Environment(LocalAppStore.self) private var store
    @State private var confirmSignOut = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section("Aile araçları") {
                    NavigationLink {
                        ParentLineView()
                    } label: {
                        labeled("Bizim hattımız", "İkiniz yazın; bu telefonda saklanır")
                    }
                    NavigationLink {
                        NotificationSettingsView()
                    } label: {
                        labeled("Bildirimler", "Tür, sessiz saat, izin, deneme")
                    }
                    NavigationLink {
                        LookSettingsView()
                    } label: {
                        labeled("Görünüm", "Hava animasyonu, gradyan veya kendi görselin")
                    }
                    NavigationLink {
                        AskAIView()
                    } label: {
                        labeled("AI'ya sor", "Ücretsiz yardımcı; sen eklemeden görev olmaz")
                    }
                    NavigationLink {
                        WeeklyProgramView()
                    } label: {
                        labeled("Haftalık program", "Gün gün iş, kelime, ödev ve A4")
                    }
                    NavigationLink {
                        ReportView()
                    } label: {
                        labeled("Rapor", "Tamamlanan işler burada kalır")
                    }
                }
                Section("Bildirim tercihi") {
                    Toggle("Ortak görevleri haber ver", isOn: $store.sharedTaskAlerts)
                        .onChange(of: store.sharedTaskAlerts) { _, _ in
                            store.saveNotify()
                        }
                    Text("Yerel bildirim kullanılır. Odak ve sessiz anahtar uyarıyı kesebilir.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Hesap") {
                    LabeledContent("E-posta", value: store.email)
                    Button("Çıkış", role: .destructive) { confirmSignOut = true }
                }
                Section("Hakkında") {
                    LabeledContent("Uygulama", value: "Aile Asistanı")
                    LabeledContent("Sürüm", value: "1.0")
                    Text("Native SwiftUI. Kayıtlar bu telefonda kalır.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .clearChrome(when: store.look.usesCustomBackground)
            .navigationTitle("Diğer")
            .confirmationDialog("Bu telefondan çıkılsın mı?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Çıkış", role: .destructive) { store.signOut() }
            }
        }
    }

    private func labeled(_ title: String, _ meta: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Text(meta)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

struct ChildModeView: View {
    @Environment(LocalAppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let child: Child

    @State private var pin = ""
    @State private var pinAgain = ""
    @State private var unlocked = false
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
            .appBackdrop(enabled: store.look.usesCustomBackground)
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
                let routines = store.routines(for: child.id)
                if routines.isEmpty {
                    Text("Bu çocuk için rutin yok.").foregroundStyle(.secondary)
                }
                ForEach(routines) { item in
                    HStack {
                        Text(item.title)
                        Spacer()
                        if let start = item.startsAt {
                            Text(String(start.prefix(5))).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Görev") {
                let mine = store.tasks.filter { $0.childId == child.id }
                if mine.isEmpty {
                    Text("Görev yok.").foregroundStyle(.secondary)
                }
                ForEach(mine) { task in
                    HStack {
                        Text(task.title)
                        Spacer()
                        if store.status(for: task) == "tamamlandi" {
                            Image(systemName: "checkmark").foregroundStyle(child.tint)
                        } else {
                            Button("Bitti") {
                                store.complete(task: task, childId: child.id)
                            }
                        }
                    }
                }
            }
            if !note.isEmpty {
                Text(note).foregroundStyle(.red)
            }
        }
        .clearChrome(when: store.look.usesCustomBackground)
    }

    private func pinGate(setting: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(setting ? "Bu çocuk için 4 haneli PIN belirle. PIN telefonda kalır." : "PIN")
                .foregroundStyle(.secondary)
            SecureField("PIN", text: $pin).keyboardType(.numberPad)
            if setting {
                SecureField("PIN tekrar", text: $pinAgain).keyboardType(.numberPad)
            }
            Button(setting ? "Kaydet" : "Gir") { submit(setting: setting) }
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
}
