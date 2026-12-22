import AppKit
import IdlemarkCore
import SwiftUI

/// The menu bar items: one per figure, or one for all of them, each opening the same panel.
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    static let shared = MenuBarController()

    private var items: [NSStatusItem] = []
    private var popover: NSPopover?
    private var stats: MenuBarStats { .shared }

    private override init() {}

    func start() {
        stats.onLayoutChange = { [weak self] in self?.rebuild() }
        rebuild()
        stats.restart()
    }

    /// Called when Show in menu bar changes.
    func showMenuBarChanged() {
        rebuild()
        stats.restart()
    }

    func rebuild() {
        popover?.performClose(nil)
        for item in items { NSStatusBar.system.removeStatusItem(item) }
        items = []
        guard Prefs.showMenuBar else { return }

        let layout = stats.layout
        let enabled = layout.enabled
        let contents: [AnyView]
        if enabled.isEmpty {
            // Nothing switched on: keep a plain icon, so Idlemark can still be reached.
            contents = [AnyView(Image(systemName: "memorychip").font(.system(size: 13, weight: .medium)))]
        } else if layout.grouping == .combined {
            contents = [AnyView(StatStrip(stats: enabled, textSize: layout.textSize))]
        } else {
            contents = enabled.map { AnyView(StatItemView(stat: $0, textSize: layout.textSize)) }
        }
        // macOS puts each new item to the left of the last, so add them right to left.
        for content in contents.reversed() {
            items.insert(makeItem(content), at: 0)
        }
    }

    private func makeItem(_ content: AnyView) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = item.button else { return item }
        button.title = ""
        button.image = nil
        button.target = self
        button.action = #selector(clicked(_:))
        button.setAccessibilityLabel("Idlemark")

        let hosting = PassThroughHostingView(rootView: AnyView(
            content
                .padding(.horizontal, 5)
                .frame(maxHeight: .infinity)
                .background(SizeReader { [weak item] width in item?.length = ceil(width) })
        ))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            hosting.topAnchor.constraint(equalTo: button.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: button.bottomAnchor),
        ])
        item.length = ceil(hosting.fittingSize.width)
        return item
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        switch stats.layout.click {
        case .panel: togglePanel(from: sender)
        case .freeUp: WindowOpener.showFreeUp()
        case .openWindow: WindowOpener.showMain()
        }
    }

    private func togglePanel(from button: NSStatusBarButton) {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: MenuPanel { [weak popover] in
            popover?.performClose(nil)
        })
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        self.popover = popover
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        MainActor.assumeIsolated { popover = nil }
    }
}

/// Shows SwiftUI inside a menu bar button without taking its clicks.
private final class PassThroughHostingView: NSHostingView<AnyView> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Reports the content's width, so the menu bar item can be sized to fit.
@MainActor
private struct SizeReader: View {
    let onChange: @MainActor (CGFloat) -> Void

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { onChange(proxy.size.width) }
                .onChange(of: proxy.size.width) { _, width in onChange(width) }
        }
    }
}

/// Opens the windows from places that aren't windows themselves: the menu bar, the keyboard shortcut.
@MainActor
enum WindowOpener {
    /// Handed over by the app's menu commands, which always exist.
    static var openWindow: OpenWindowAction?

    static func showMain() {
        show(id: "main")
    }

    static func showSettings(_ page: SettingsPage? = nil) {
        if let page { SettingsState.shared.page = page }
        show(id: "settings")
    }

    static func showFreeUp() {
        Monitor.shared.section = .memory
        let wasOpen = window(id: "main")?.isVisible ?? false
        showMain()
        // A sheet needs its window on screen first.
        Task {
            if !wasOpen { try? await Task.sleep(for: .milliseconds(400)) }
            Monitor.shared.showsFreeUp = true
        }
    }

    static func window(id: String) -> NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(id) ?? false }
    }

    private static func show(id: String) {
        NSApp.setActivationPolicy(.regular)
        if let window = window(id: id), window.isVisible || window.isMiniaturized {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow?(id: id)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// No Dock icon while only the menu bar is in use.
    static func updateDockIcon(closing: String) {
        let anyOpen = ["main", "settings"].filter { $0 != closing }.contains { window(id: $0)?.isVisible ?? false }
        if !anyOpen, Prefs.showMenuBar { NSApp.setActivationPolicy(.accessory) }
    }
}
