import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }
}

@main
struct KircaAileAsistaniApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = LocalAppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(store.look.theme == "dark" ? .dark : (store.look.theme == "light" ? .light : nil))
                .dynamicTypeSize(store.look.textSize == "large" ? .xLarge : .medium)
                .tint(store.look.theme == "violet" ? Color(red: 0.23, green: 0.18, blue: 0.53) : Color(red: 0.16, green: 0.42, blue: 0.36))
        }
    }
}

struct RootView: View {
    @Environment(LocalAppStore.self) private var store

    var body: some View {
        ZStack {
            if store.look.usesCustomBackground {
                AppBackgroundLayer()
            }
            Group {
                switch store.phase {
                case .intro:
                    IntroView()
                case .login:
                    LoginView()
                case .ready:
                    MainTabView()
                }
            }
        }
        .onAppear {
            store.applyListChrome()
            DispatchQueue.main.async { store.applyListChrome() }
        }
        .onChange(of: store.look.backgroundMode) { _, _ in
            store.applyListChrome()
            DispatchQueue.main.async { store.applyListChrome() }
        }
    }
}

struct IntroView: View {
    @Environment(LocalAppStore.self) private var store

    var body: some View {
        let page = LocalAppStore.introPages[store.introPage]
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 56))
                .foregroundStyle(Color(red: 0.16, green: 0.42, blue: 0.36))
            Text(page.0)
                .font(.largeTitle.bold())
            Text(page.1)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            HStack(spacing: 8) {
                ForEach(0..<LocalAppStore.introPages.count, id: \.self) { index in
                    Circle()
                        .fill(index == store.introPage ? Color.primary : Color.secondary.opacity(0.35))
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.top, 8)
            Spacer()
            Button(store.introPage == LocalAppStore.introPages.count - 1 ? "Başla" : "İleri") {
                store.nextIntro()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity)
            Button("Atla") {
                store.finishIntro()
            }
            .padding(.bottom, 24)
        }
        .padding(.horizontal, 24)
    }
}

struct LoginView: View {
    @Environment(LocalAppStore.self) private var store
    @State private var email = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer()
            Text("Aile Asistanı")
                .font(.largeTitle.bold())
            Text("E-posta ile devam et. Kayıtlar ve bildirimler bu telefonda kalır.")
                .foregroundStyle(.secondary)
            TextField("E-posta", text: $email)
                .textInputAutocapitalization(.never)
                .keyboardType(.emailAddress)
                .textContentType(.username)
                .padding(14)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            if let message = store.message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            Button("Devam") {
                store.continueWithEmail(email)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity)
            Spacer()
        }
        .padding(24)
    }
}
