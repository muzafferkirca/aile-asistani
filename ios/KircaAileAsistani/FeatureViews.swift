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

struct EducationView: View {
    @Environment(LocalAppStore.self) private var store
    @State private var childId: UUID?
    @State private var count = "10"
    @State private var time = "19:00"
    @State private var dailyTitle = ""
    @State private var dailyTime = "21:00"
    @State private var draft: EducationPlan?
    @State private var note = ""
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Text("Haftalık liste sınıfa göre hazırlanır. İsim ve okul gitmez. Sen başlatmadan akşam sorusu olmaz.")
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
                TextField("Saat (SS:DD)", text: $time)
                Button("Kelimeleri oluştur") {
                    Task { await makeWords() }
                }
                .disabled(busy || childId == nil)
                if !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
                if let draft {
                    ForEach(draft.words, id: \.self) { word in
                        Text(word).font(.footnote)
                    }
                    Button("Her akşam sormaya başla") {
                        store.startPlan(draft)
                        self.draft = nil
                    }
                }
            }
            Section("Her gün görev") {
                TextField("Örn. çanta kontrolü", text: $dailyTitle)
                Picker("Çocuk", selection: $childId) {
                    ForEach(store.children) { child in
                        Text(child.name).tag(Optional(child.id))
                    }
                }
                TextField("Saat (SS:DD)", text: $dailyTime)
                Button("Her gün ekle") {
                    guard let childId else { return }
                    let title = dailyTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { return }
                    store.addDailyPlan(title: title, childId: childId, time: dailyTime)
                    dailyTitle = ""
                }
            }
            Section("Açık program") {
                let active = store.plans.filter(\.active)
                if active.isEmpty {
                    Text("Açık program yok.").foregroundStyle(.secondary)
                }
                ForEach(active) { plan in
                    planRow(plan)
                }
            }
        }
        .navigationTitle("Eğitim")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if childId == nil { childId = store.children.first?.id }
        }
    }

    @ViewBuilder
    private func planRow(_ plan: EducationPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(plan.title).font(.headline)
                Spacer()
                Button {
                    store.togglePlanDone(plan.id)
                } label: {
                    Image(systemName: plan.doneOn == Istanbul.todayString() ? "checkmark.circle.fill" : "circle")
                }
            }
            Text("\(store.childName(plan.childId)) · \(plan.cadence == "haftalik" ? "Her akşam" : "Her gün") · \(plan.time)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            ForEach(plan.words, id: \.self) { word in
                Text(word).font(.footnote)
            }
            if plan.kind == "kelime", Date().timeIntervalSince1970 - plan.generatedAt > 6 * 24 * 60 * 60 {
                Button("Yeni haftanın kelimelerini oluştur") {
                    Task {
                        try? await store.refreshPlanWords(plan.id)
                    }
                }
            }
            Button("Programı kapat", role: .destructive) {
                store.deactivatePlan(plan.id)
            }
        }
        .padding(.vertical, 4)
    }

    private func makeWords() async {
        guard let childId else { return }
        note = "Kelimeler hazırlanıyor…"
        busy = true
        defer { busy = false }
        do {
            let value = max(3, min(15, Int(count) ?? 10))
            draft = try await store.createWordDraft(childId: childId, count: value, time: time)
            note = ""
        } catch {
            note = error.localizedDescription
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

    var body: some View {
        @Bindable var store = store
        Form {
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
        .navigationTitle("Görünüm")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: store.look) { _, _ in
            store.saveLook()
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
                let open = store.homework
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
            Section("Aktif program") {
                let active = store.plans.filter(\.active)
                if active.isEmpty {
                    Text("Yok.").foregroundStyle(.secondary)
                }
                ForEach(active) { plan in
                    Text("\(plan.title) · \(store.childName(plan.childId))")
                }
            }
        }
        .navigationTitle("Rapor")
        .navigationBarTitleDisplayMode(.inline)
    }
}
