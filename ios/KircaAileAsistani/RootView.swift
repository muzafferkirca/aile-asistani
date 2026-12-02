import SwiftUI

@main
struct KircaAileAsistaniApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    @AppStorage("didSeeIntro") private var didSeeIntro = false
    @State private var session = SessionStore()

    var body: some View {
        Group {
            if !didSeeIntro {
                OnboardingView { didSeeIntro = true }
            } else {
                switch session.phase {
                case .loading, .needsConfig:
                    LaunchView()
                case .signedOut:
                    LoginView()
                case .locked:
                    LockedView()
                case .needsFamily:
                    FamilySetupView()
                case .ready:
                    MainTabView()
                }
            }
        }
        .environment(session)
        .task { await session.restore() }
    }
}

struct LaunchView: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("Aile Asistanı")
                .font(.title.bold())
            ProgressView()
        }
    }
}

struct OnboardingView: View {
    var finish: () -> Void
    @State private var page = 0

    private let pages: [(String, String, String)] = [
        ("sun.max", "Bugün", "Günün görevleri, ödevleri ve yaklaşan saat tek ekranda."),
        ("person.2", "Ortak ve kişisel", "Çocukların işi iki ebeveynde görünür. Kişisel not ve sağlık yalnızca sende kalır."),
        ("checkmark.circle", "Çocuk modu", "Çocuk kendi görevini işaretler. Eğitim önerisi, sen eklemeden programa girmez.")
    ]

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            Image(systemName: pages[page].0)
                .font(.system(size: 44))
                .foregroundStyle(Color.accentColor)
            Text(pages[page].1)
                .font(.largeTitle.bold())
            Text(pages[page].2)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Spacer()
            HStack(spacing: 8) {
                ForEach(0..<pages.count, id: \.self) { index in
                    Circle()
                        .fill(index == page ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 8, height: 8)
                }
            }
            Button(page == pages.count - 1 ? "Başla" : "İleri") {
                if page == pages.count - 1 {
                    finish()
                } else {
                    page += 1
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            if page < pages.count - 1 {
                Button("Atla") { finish() }
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
    }
}

struct LockedView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.fill")
                .font(.largeTitle)
            Text("Oturum kilitli")
                .font(.title2.bold())
            if let message = session.message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Face ID veya parola ile aç") {
                Task { await session.unlock() }
            }
            .buttonStyle(.borderedProminent)
            Button("Başka hesap") {
                session.signOut()
            }
        }
        .padding(24)
        .task { await session.unlock() }
    }
}

struct LoginView: View {
    @Environment(SessionStore.self) private var session
    @State private var email = AppIdentity.ownerEmail
    @State private var password = ""
    @State private var showPassword = false

    private var cloudReady: Bool { AppConfig.isConfigured }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Aile Asistanı")
                        .font(.largeTitle.bold())
                    Text(cloudReady
                         ? "Anne ve baba ayrı giriş yapar. Ortak aile bilgisi iki telefonda da durur."
                         : "E-posta ile devam et. Kayıtlar bu telefonda kalır.")
                        .foregroundStyle(.secondary)
                    TextField("E-posta", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 12))
                    if cloudReady {
                        HStack {
                            Group {
                                if showPassword {
                                    TextField("Şifre", text: $password)
                                } else {
                                    SecureField("Şifre", text: $password)
                                }
                            }
                            .textContentType(.password)
                            Button {
                                showPassword.toggle()
                            } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 12))
                    }
                    if let message = session.message {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    Button(cloudReady ? "Giriş yap" : "Devam") {
                        Task {
                            if cloudReady {
                                await session.signIn(email: email, password: password)
                            } else {
                                await session.continueLocal(email: email)
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(session.isBusy)
                    if cloudReady {
                        Button("Hesap aç") {
                            Task { await session.signUp(email: email, password: password) }
                        }
                        .disabled(session.isBusy)
                        Button("Şifremi unuttum") {
                            Task { await session.requestReset(email: email) }
                        }
                        .font(.footnote)
                        .disabled(session.isBusy)
                        Text("Apple ile giriş, ücretli geliştirici hesabı açılınca eklenecek. Doğrulama postası iCloud kutuna gelir.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("İki telefon arasında ortak bulut henüz yok. Her telefon kendi kaydını tutar.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(24)
            }
        }
    }
}

struct FamilySetupView: View {
    @Environment(SessionStore.self) private var session
    @State private var label = "baba"
    @State private var code = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Senin rolün") {
                    Picker("Etiket", selection: $label) {
                        Text("Anne").tag("anne")
                        Text("Baba").tag("baba")
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Button("Aileyi kur") {
                        Task { await session.createFamily(label: label) }
                    }
                    .disabled(session.isBusy)
                    Text("Nehir ve Eren profilleri oluşur. Okul ve sınıf sonradan değişir.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let invite = session.inviteCode {
                    Section("Diğer ebeveyne ver") {
                        Text(invite)
                            .font(.title3.monospaced())
                            .textSelection(.enabled)
                    }
                }
                if AppConfig.isConfigured {
                    Section("Davet kodum var") {
                        TextField("Kod", text: $code)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Aileye katıl") {
                            Task { await session.joinFamily(code: code, label: label) }
                        }
                        .disabled(session.isBusy || code.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if let message = session.message {
                    Section {
                        Text(message)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Aile")
            .toolbar {
                Button("Çıkış") { session.signOut() }
            }
        }
    }
}
