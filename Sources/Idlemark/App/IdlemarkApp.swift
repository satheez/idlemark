import AppKit
import IdlemarkCore
import SwiftUI

@main
@MainActor
struct IdlemarkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(PrefKey.showMenuBar) private var showMenuBar = true

    init() {
        Prefs.registerDefaults()
    }

    var body: some Scene {
        Window("Idlemark", id: "main") {
            MainView()
        }
        .defaultSize(width: 820, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .toolbar) { SectionCommands() }
        }

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuPanel()
        } label: {
            MenuBarLabel()
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
        }
    }
}

/// ⌘1 and ⌘2 switch between Memory and Storage.
@MainActor
private struct SectionCommands: View {
    var body: some View {
        Button("Memory") { Monitor.shared.section = .memory }.keyboardShortcut("1")
        Button("Storage") { Monitor.shared.section = .storage }.keyboardShortcut("2")
        Divider()
    }
}

@MainActor
private struct MenuBarLabel: View {
    private var monitor: Monitor { .shared }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: monitor.pressure == .critical ? "exclamationmark.triangle.fill" : "memorychip")
            if !monitor.menuTitle.isEmpty {
                Text(monitor.menuTitle).monospacedDigit()
            }
        }
        .accessibilityLabel("Idlemark, memory used \(monitor.menuTitle)")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let folder = ScreenshotTour.folder {
            Task { await ScreenshotTour.run(into: folder) }
            return
        }
        Monitor.shared.start()
        // Opened by macOS at login: stay in the menu bar instead of showing the window.
        if Prefs.showMenuBar, Self.wasOpenedAtLogin {
            DispatchQueue.main.async { Self.mainWindow?.close() }
        }
    }

    /// With the menu bar icon hidden there would be no way back in, so closing the window quits.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !Prefs.showMenuBar
    }

    private static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") ?? false }
    }

    private static var wasOpenedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == 0x6F61_7070 else { return false } // 'oapp': open application
        // 'prdt' holds the reason; 'lgit' means "as a login item".
        return event.paramDescriptor(forKeyword: 0x7072_6474)?.enumCodeValue == 0x6C67_6974
    }
}
