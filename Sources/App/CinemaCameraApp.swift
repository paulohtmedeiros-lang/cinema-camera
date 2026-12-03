import SwiftUI

@main
struct CinemaCameraApp: App {
    @StateObject private var app = AppModel()

    init() {
        CrashLog.install()
    }
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.engine)
                .environmentObject(app.recorder)
                .environmentObject(app.library)
                .environmentObject(app.audio)
                .environmentObject(app.settings)
                .environmentObject(app.scopes)
                .environmentObject(app.level)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
        .onChange(of: scenePhase) { _, phase in app.scenePhaseChanged(phase) }
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if app.started {
                CameraScreen()
            } else {
                VStack(spacing: 14) {
                    Circle()
                        .stroke(Color.white, lineWidth: 2)
                        .frame(width: 46, height: 46)
                        .overlay(Circle().fill(Theme.record).frame(width: 14, height: 14))
                    Text("Cinema Camera").font(.rounded(22, .semibold))
                    Text("Ligando a câmera...").font(.rounded(15)).foregroundStyle(Theme.secondary)
                }
                .foregroundStyle(Theme.label)
            }
        }
        .onAppear { app.start() }
    }
}
