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
    var body: some View {
        WebAppView()
            .ignoresSafeArea()
    }
}
