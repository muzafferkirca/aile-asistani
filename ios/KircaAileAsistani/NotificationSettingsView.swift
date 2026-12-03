import SwiftUI
import UserNotifications

struct NotificationSettingsView: View {
    @Environment(LocalAppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Form {
            Section {
                Toggle("Bildirimler", isOn: $store.notify.enabled)
                Text("Kapalıysa hiçbir tür çalmaz.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Sessiz saat") {
                TextField("Başlangıç (SS:DD)", text: $store.notify.quietStart)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.numbersAndPunctuation)
                TextField("Bitiş (SS:DD)", text: $store.notify.quietEnd)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.numbersAndPunctuation)
            }

            Section("Türler") {
                ForEach(NotifyKind.allCases) { kind in
                    typeRow(kind)
                }
            }

            Section("İzin") {
                LabeledContent("Durum", value: statusLabel)
                Button("Bildirim iznini iste") {
                    Task { await store.requestNotifyPermission() }
                }
                if !store.permitNote.isEmpty {
                    Text(store.permitNote)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Text("Yerel bildirim kullanılır. Odak ve sessiz anahtar uyarıyı kesebilir. Saat uygulamasına alarm yazılmaz; kesin teslim sözü verilmez.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .clearChrome(when: store.look.usesCustomBackground)
        .navigationTitle("Bildirimler")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: store.notify) { _, _ in
            store.saveNotify()
        }
        .task {
            await store.refreshAuthStatus()
        }
    }

    @ViewBuilder
    private func typeRow(_ kind: NotifyKind) -> some View {
        @Bindable var store = store
        let binding = Binding(
            get: { store.notify.types[kind.rawValue] ?? NotifyTypePref() },
            set: { store.notify.types[kind.rawValue] = $0 }
        )
        VStack(alignment: .leading, spacing: 10) {
            Toggle(kind.title, isOn: Binding(
                get: { binding.wrappedValue.on },
                set: { value in
                    var pref = binding.wrappedValue
                    pref.on = value
                    binding.wrappedValue = pref
                }
            ))
            Picker("Ne zaman", selection: Binding(
                get: { binding.wrappedValue.beforeMinutes },
                set: { value in
                    var pref = binding.wrappedValue
                    pref.beforeMinutes = value
                    binding.wrappedValue = pref
                }
            )) {
                Text("Tam zamanında").tag(0)
                Text("5 dk önce").tag(5)
                Text("10 dk önce").tag(10)
                Text("15 dk önce").tag(15)
                Text("30 dk önce").tag(30)
            }
            Button("Bu türü dene") {
                Task { await store.testNotify(kind: kind) }
            }
        }
        .padding(.vertical, 4)
    }

    private var statusLabel: String {
        switch store.authStatus {
        case .authorized, .provisional: "İzin verildi"
        case .denied: "Reddedildi"
        case .notDetermined: "Henüz sorulmadı"
        case .ephemeral: "Geçici"
        @unknown default: "Bilinmiyor"
        }
    }
}
