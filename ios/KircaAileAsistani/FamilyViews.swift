import SwiftUI
import PhotosUI

struct MainTabView: View {
    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("Bugün", systemImage: "sun.max") }
            ChildrenView()
                .tabItem { Label("Aile", systemImage: "person.2") }
            CalendarTab()
                .tabItem { Label("Takvim", systemImage: "calendar") }
            MineView()
                .tabItem { Label("Benim", systemImage: "person") }
            MoreView()
                .tabItem { Label("Diğer", systemImage: "ellipsis.circle") }
        }
    }
}

struct TodayView: View {
    @Environment(LocalAppStore.self) private var store
    @State private var title = ""
    @State private var childId: UUID?
    @State private var taskTime = "18:00"

    var body: some View {
        NavigationStack {
            List {
                weatherSection

                Section {
                    Text("\(store.openTaskCount()) açık iş · \(store.homework.count) ödev")
                        .foregroundStyle(.secondary)
                }

                let activePlans = store.plans.filter(\.active)
                if !activePlans.isEmpty {
                    Section("Program") {
                        ForEach(activePlans) { plan in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(plan.title)
                                    Text("\(store.childName(plan.childId)) · \(plan.time)")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    store.togglePlanDone(plan.id)
                                } label: {
                                    Image(systemName: plan.doneOn == Istanbul.todayString() ? "checkmark.circle.fill" : "circle")
                                }
                            }
                        }
                    }
                }

                Section("Rutin") {
                    let rows = store.allRoutines()
                    if rows.isEmpty {
                        Text("Rutin yok.").foregroundStyle(.secondary)
                    }
                    ForEach(rows, id: \.item.id) { row in
                        HStack {
                            Circle().fill(row.child.tint).frame(width: 8, height: 8)
                            VStack(alignment: .leading) {
                                Text(row.item.title)
                                Text("\(row.child.name) · \(row.item.startsAt ?? "")")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Görev") {
                    if store.tasks.isEmpty {
                        Text("Görev yok.").foregroundStyle(.secondary)
                    }
                    ForEach(store.tasks) { task in
                        taskRow(task)
                    }
                }

                Section("Ödev") {
                    if store.homework.isEmpty {
                        Text("Açık ödev yok.").foregroundStyle(.secondary)
                    }
                    ForEach(store.homework) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title)
                            Text("\(store.childName(item.childId)) · \(item.lessonName ?? "Ders")")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            if let due = item.dueOn {
                                Text(Istanbul.displayDate(due))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Yeni ortak görev") {
                    TextField("Başlık", text: $title)
                    Picker("Çocuk", selection: $childId) {
                        Text("Aile").tag(nil as UUID?)
                        ForEach(store.children) { child in
                            Text(child.name).tag(Optional(child.id))
                        }
                    }
                    TextField("Saat (SS:DD)", text: $taskTime)
                    Button("Ekle ve haber ver") {
                        let taskTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !taskTitle.isEmpty else { return }
                        store.addTask(title: taskTitle, childId: childId)
                        title = ""
                    }
                    Text("Bildirim açıksa bu telefona yerel uyarı gider. Kesin teslim sözü yok.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Bugün")
            .refreshable {
                await store.refreshWeatherIfNeeded(force: true)
                await store.checkDuePlans()
            }
            .task {
                await store.refreshWeatherIfNeeded()
                await store.checkDuePlans()
            }
        }
    }

    @ViewBuilder
    private var weatherSection: some View {
        Section("Hava") {
            if let weather = store.weather, !weather.error {
                VStack(alignment: .leading, spacing: 8) {
                    Text(weather.place).font(.footnote).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(Int(weather.temp.rounded()))°")
                            .font(.system(size: 40, weight: .bold))
                        Text(weather.label).font(.title3)
                    }
                    Text("Hissedilen \(Int(weather.feels.rounded()))° · Rüzgar \(Int(weather.wind.rounded())) km/s · Yağış %\(weather.rain)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("Ne giysin").font(.headline).padding(.top, 4)
                    ForEach(store.children) { child in
                        let warmer = (Istanbul.age(from: child.birthDate) ?? 10) < 8
                        VStack(alignment: .leading, spacing: 2) {
                            Text(child.name).font(.subheadline.weight(.semibold))
                            Text(WeatherService.outfit(feels: weather.feels, rain: weather.rain, wind: weather.wind, warmer: warmer))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)
            } else if store.weather?.error == true {
                Text("Hava bilgisi alınamadı.").foregroundStyle(.secondary)
            } else {
                Text("Hava alınıyor…").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func taskRow(_ task: FamilyTask) -> some View {
        let status = store.status(for: task)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle()
                    .fill(tint(for: task.childId))
                    .frame(width: 8, height: 8)
                Text(task.title)
                Spacer()
                Text(status == "tamamlandi" ? "Tamam" : "Bekliyor")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(store.childName(task.childId))
                .font(.footnote)
                .foregroundStyle(.secondary)
            if status != "tamamlandi" {
                Button("Tamamlandı") {
                    store.complete(task: task, childId: task.childId)
                }
                .font(.footnote)
            }
        }
    }

    private func tint(for childId: UUID?) -> Color {
        guard let childId, let child = store.children.first(where: { $0.id == childId }) else {
            return .accentColor
        }
        return child.tint
    }
}

struct ChildrenView: View {
    @Environment(LocalAppStore.self) private var store
    @State private var childMode: Child?
    @State private var showAdd = false
    @State private var newName = ""
    @State private var newBirth = "2015-01-01"
    @State private var newSchool = ""
    @State private var newGrade = ""

    var body: some View {
        NavigationStack {
            List(store.children) { child in
                NavigationLink(value: child) {
                    HStack(spacing: 12) {
                        childAvatar(child)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(child.name).font(.headline)
                            Text(detail(child))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .swipeActions {
                    Button("Çocuk modu") { childMode = child }
                        .tint(child.tint)
                }
            }
            .navigationTitle("Aile")
            .navigationDestination(for: Child.self) { child in
                ChildEditor(child: child)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Menu("Çocuk modu") {
                        ForEach(store.children) { child in
                            Button(child.name) { childMode = child }
                        }
                    }
                }
            }
            .sheet(isPresented: $showAdd) {
                NavigationStack {
                    Form {
                        TextField("Ad", text: $newName)
                        TextField("Doğum (YYYY-AA-GG)", text: $newBirth)
                        TextField("Okul", text: $newSchool)
                        TextField("Sınıf", text: $newGrade)
                    }
                    .navigationTitle("Çocuk ekle")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Vazgeç") { showAdd = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Ekle") {
                                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                store.addChild(
                                    name: name,
                                    birthDate: newBirth,
                                    school: newSchool.isEmpty ? nil : newSchool,
                                    grade: newGrade.isEmpty ? nil : newGrade
                                )
                                newName = ""
                                showAdd = false
                            }
                        }
                    }
                }
            }
            .fullScreenCover(item: $childMode) { child in
                ChildModeView(child: child)
            }
        }
    }

    @ViewBuilder
    private func childAvatar(_ child: Child) -> some View {
        if let data = child.photoJPEG, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        } else {
            Circle().fill(child.tint).frame(width: 12, height: 12)
        }
    }

    private func detail(_ child: Child) -> String {
        let age = Istanbul.age(from: child.birthDate).map { "\($0) yaş" } ?? ""
        return [child.grade, child.school, age].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct ChildEditor: View {
    @Environment(LocalAppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var child: Child
    @State private var termIndex = 0
    @State private var photoItem: PhotosPickerItem?

    var body: some View {
        Form {
            Section {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    if let data = child.photoJPEG, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 180)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    } else {
                        ContentUnavailableView("Fotoğraf ekle", systemImage: "camera")
                            .frame(height: 120)
                    }
                }
                .onChange(of: photoItem) { _, item in
                    Task {
                        guard let item,
                              let data = try? await item.loadTransferable(type: Data.self),
                              let image = UIImage(data: data)
                        else { return }
                        store.setChildPhoto(child.id, image: image)
                        if let updated = store.children.first(where: { $0.id == child.id }) {
                            child = updated
                        }
                    }
                }
            }

            Section {
                HStack {
                    stat("Yaş", Istanbul.age(from: child.birthDate).map(String.init) ?? "–")
                    stat("1. dönem", child.termAverage(0))
                    stat("2. dönem", child.termAverage(1))
                }
            }

            Section("Profil") {
                TextField("Ad", text: $child.name)
                TextField("Doğum tarihi", text: $child.birthDate)
                TextField("Okul", text: text(\.school))
                TextField("Sınıf", text: text(\.grade))
                TextField("Öğretim yılı", text: text(\.schoolYear))
                TextField("Notlar", text: text(\.notes), axis: .vertical)
            }

            Section {
                Picker("Dönem", selection: $termIndex) {
                    Text("1. dönem").tag(0)
                    Text("2. dönem").tag(1)
                }
                .pickerStyle(.segmented)
            }

            if child.terms != nil {
                ForEach(0..<2, id: \.self) { slot in
                    Section("\(slot + 1). sınav") {
                        TextField("Ders", text: examBinding(slot, \.lesson))
                        TextField("Not", text: examBinding(slot, \.score))
                            .keyboardType(.decimalPad)
                        TextField("Tarih", text: examBinding(slot, \.date))
                        TextField("Kısa not", text: examBinding(slot, \.note))
                    }
                }
                Section("Karne") {
                    TextField("Dönem sonu karne notu", text: karneBinding(), axis: .vertical)
                }
            }

            Button("Profili kaydet") {
                store.save(child: child)
                dismiss()
            }
            .disabled(child.name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .navigationTitle(child.name)
        .onAppear { child.ensureTerms() }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack {
            Text(value).font(.headline)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func text(_ keyPath: WritableKeyPath<Child, String?>) -> Binding<String> {
        Binding(
            get: { child[keyPath: keyPath] ?? "" },
            set: { child[keyPath: keyPath] = $0 }
        )
    }

    private func examBinding(_ slot: Int, _ keyPath: WritableKeyPath<ExamRecord, String>) -> Binding<String> {
        Binding(
            get: {
                child.ensureTerms()
                return child.terms?[termIndex].exams[slot][keyPath: keyPath] ?? ""
            },
            set: { value in
                child.ensureTerms()
                child.terms?[termIndex].exams[slot][keyPath: keyPath] = value
            }
        )
    }

    private func karneBinding() -> Binding<String> {
        Binding(
            get: {
                child.ensureTerms()
                return child.terms?[termIndex].karne ?? ""
            },
            set: { value in
                child.ensureTerms()
                child.terms?[termIndex].karne = value
            }
        )
    }
}

extension Child {
    var tint: Color {
        switch name {
        case "Nehir": Color(red: 0.16, green: 0.45, blue: 0.42)
        case "Eren": Color(red: 0.76, green: 0.45, blue: 0.20)
        default: .accentColor
        }
    }
}
