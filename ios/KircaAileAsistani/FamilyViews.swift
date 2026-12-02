import SwiftUI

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

    var body: some View {
        NavigationStack {
            List {
                Section("Ortak görev") {
                    if store.tasks.isEmpty {
                        Text("Bugün için görev yok.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.tasks) { task in
                        taskRow(task)
                    }
                }
                Section("Ödev") {
                    if store.homework.isEmpty {
                        Text("Açık ödev yok.")
                            .foregroundStyle(.secondary)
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
                    Button("Ekle") {
                        let taskTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !taskTitle.isEmpty else { return }
                        store.addTask(title: taskTitle, childId: childId)
                        title = ""
                    }
                    Text("Ortak görev eklenince, bildirim açıksa bu telefona yerel uyarı gider. Kesin teslim sözü yok.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Bugün")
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
                Text(statusLabel(status))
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

    private func statusLabel(_ status: String) -> String {
        switch status {
        case "tamamlandi": "Tamam"
        case "ertelendi": "Ertelendi"
        case "atlandi": "Atlandı"
        default: "Bekliyor"
        }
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
                        Circle()
                            .fill(child.tint)
                            .frame(width: 12, height: 12)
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
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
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

    private func detail(_ child: Child) -> String {
        let age = Istanbul.age(from: child.birthDate).map { "\($0) yaş" } ?? ""
        return [child.grade, child.school, age].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct ChildEditor: View {
    @Environment(LocalAppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var child: Child

    var body: some View {
        Form {
            TextField("Ad", text: $child.name)
            TextField("Doğum tarihi", text: $child.birthDate)
            TextField("Okul", text: text(\.school))
            TextField("Sınıf", text: text(\.grade))
            TextField("İlgi alanları", text: text(\.interests))
            TextField("Hedefler", text: text(\.goals))
            Button("Kaydet") {
                store.save(child: child)
                dismiss()
            }
            .disabled(child.name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .navigationTitle(child.name)
    }

    private func text(_ keyPath: WritableKeyPath<Child, String?>) -> Binding<String> {
        Binding(
            get: { child[keyPath: keyPath] ?? "" },
            set: { child[keyPath: keyPath] = $0 }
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
