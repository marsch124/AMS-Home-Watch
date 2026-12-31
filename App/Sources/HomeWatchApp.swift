import SwiftUI
import HomeWatchCore

@main
struct HomeWatchApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #endif

    var body: some Scene {
        #if os(macOS)
        Window("Home Watch", id: "main") {
            RootView().environmentObject(Model.shared)
        }
        .defaultSize(width: 420, height: 700)
        MenuBarExtra {
            MenuPanel().environmentObject(Model.shared)
        } label: {
            BarLabel()
        }
        .menuBarExtraStyle(.window)
        #else
        WindowGroup {
            RootView().environmentObject(Model.shared)
        }
        #endif
    }
}
