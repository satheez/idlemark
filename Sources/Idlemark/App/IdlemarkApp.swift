import AppKit
import IdlemarkCore
import SwiftUI

@main
@MainActor
struct IdlemarkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        Prefs.registerDefaults()
    }

    var body: some Scene {
        Window("Idlemark", id: "main") {
            MainView()
        }
        .defaultSize(width: 880, height: 760)
        .commands { AppCommands() }

        Window("Settings", id: "settings") {
            SettingsView()
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
    }
}

/// The app's menus. They exist for as long as the app runs, so they also hand the window opener to the menu bar.
@MainActor
private struct AppCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        let _ = WindowOpener.openWindow = openWindow
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { WindowOpener.showSettings() }.keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {}
        CommandGroup(after: .toolbar) {
            Button("Memory") { Monitor.shared.section = .memory }.keyboardShortcut("1")
            Button("Storage") { Monitor.shared.section = .storage }.keyboardShortcut("2")
            Button("Apps") { Monitor.shared.section = .apps }.keyboardShortcut("3")
            Divider()
            Button("Free Up Memory…") { WindowOpener.showFreeUp() }.keyboardShortcut("f", modifiers: [.command, .shift])
            Divider()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        Prefs.appearance.apply()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let folder = ScreenshotTour.folder {
            Task { await ScreenshotTour.run(into: folder) }
            return
        }
        Monitor.shared.start()
        MenuBarController.shared.start()
        GlobalShortcut.update()
        // Opened by macOS at login: stay in the menu bar instead of showing the window.
        if Prefs.showMenuBar, Self.wasOpenedAtLogin {
            DispatchQueue.main.async { WindowOpener.window(id: "main")?.close() }
        }
    }

    /// With the menu bar items hidden there would be no way back in, so closing the window quits.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !Prefs.showMenuBar
    }

    /// Clicking the Dock icon with no window open brings the main window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { WindowOpener.showMain() }
        return true
    }

    private static var wasOpenedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == 0x6F61_7070 else { return false } // 'oapp': open application
        // 'prdt' holds the reason; 'lgit' means "as a login item".
        return event.paramDescriptor(forKeyword: 0x7072_6474)?.enumCodeValue == 0x6C67_6974
    }
}
