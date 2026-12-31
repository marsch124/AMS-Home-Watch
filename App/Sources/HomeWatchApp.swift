import SwiftUI
import HomeWatchCore

@main
struct HomeWatchApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #else
    @NSApplicationDelegateAdaptor(MacDelegate.self) private var delegate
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

#if os(macOS)
/// The watching belongs to the app, not to its window: it starts with the app and goes on when the window is closed.
@MainActor final class MacDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // macOS may otherwise end an app without a window to save memory: then nobody watches.
        ProcessInfo.processInfo.disableAutomaticTermination("Home Watch keeps watching")
        ProcessInfo.processInfo.disableSuddenTermination()
        let m = Model.shared
        if m.isHome { Probe.shared.start() }
        Task { await m.refresh() }
        #if DEBUG
        if Launch.args.contains("-closeWindow") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { NSApp.windows.filter { $0.title == "Home Watch" }.forEach { $0.performClose(nil) } }
        }
        #endif
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
#endif
