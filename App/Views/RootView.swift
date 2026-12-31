import SwiftUI
import Photos

struct RootView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.scenePhase) private var scenePhase
    /// Sin permiso de Fotos decidido todavía: es la primera vez que se abre.
    @State private var isNewInstall = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined
    @State private var backgroundAt: Date?

    var body: some View {
        Group {
            if library.authorized {
                tabs
            } else {
                PermissionView()
            }
        }
        .background(WhatsNewPresenter(ready: library.authorized && library.celebration == nil,
                                      isNewInstall: isNewInstall,
                                      tint: library.accent.color))
        .tint(library.accent.color)
        .preferredColorScheme(library.appearance.scheme)
        .task { await library.reload() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                library.startSessionIfIdle(since: backgroundAt)
                backgroundAt = nil
                Task { await library.reload() }
            }
            if phase == .background {
                backgroundAt = Date()
                library.hiddenUnlocked = false
                library.hiddenKind = .all
            }
        }
        .fullScreenCover(item: $library.celebration) { result in
            DoneView(result: result)
        }
    }

    private var tabs: some View {
        TabView(selection: $library.tab) {
            HomeView()
                .tabItem { Label("Inicio", systemImage: "house") }
                .tag(Library.Tab.home)
            SwipeView()
                .tabItem { Label("Deslizar", systemImage: "rectangle.stack") }
                .tag(Library.Tab.swipe)
            BrowseView()
                .tabItem { Label("Explorar", systemImage: "square.grid.2x2") }
                .tag(Library.Tab.browse)
            ReviewView()
                .tabItem { Label("Por borrar", systemImage: "trash") }
                .badge(library.trash.count)
                .tag(Library.Tab.review)
            SettingsView()
                .tabItem { Label("Ajustes", systemImage: "slider.horizontal.3") }
                .tag(Library.Tab.settings)
        }
    }
}

struct PermissionView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "photo.stack.fill")
                .font(.system(size: 76))
                .foregroundStyle(library.accent.color)
            Text("Barrido").font(.largeTitle.weight(.heavy))
            Text("Para ayudarte a liberar espacio necesito ver tus fotos y videos. Todo se queda en tu iPhone.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            if library.status == .notDetermined {
                Button("Permitir acceso a Fotos") { Task { await library.requestAccess() } }
                    .buttonStyle(PillButtonStyle(fill: library.accent.color))
            } else {
                Button("Abrir Configuración") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(PillButtonStyle(fill: library.accent.color))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Color.screen)
    }
}
