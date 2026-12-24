import AppKit
import IdlemarkCore
import SwiftUI

/// The window: Memory, Storage or Apps, switched in the toolbar.
@MainActor
struct MainView: View {
    @Bindable private var monitor = Monitor.shared

    var body: some View {
        NavigationStack {
            Group {
                switch monitor.section {
                case .memory: MemoryView().transition(.opacity)
                case .storage: StorageView().transition(.opacity)
                case .apps: AppsView().transition(.opacity)
                }
            }
            .animation(Motion.snappy, value: monitor.section)
            // Pin to the top, so the header never moves when a list is empty.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .navigationTitle("Idlemark")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Section", selection: $monitor.section) {
                        Text("Memory").tag(AppSection.memory)
                        Text("Storage").tag(AppSection.storage)
                        Text("Apps").tag(AppSection.apps)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 250)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { WindowOpener.showSettings() } label: { Label("Settings", systemImage: "gearshape") }
                        .help("Settings (⌘,)")
                }
            }
        }
        .frame(minWidth: 760, minHeight: 560)
        .background(VisibilityReporter(name: "main"))
        .onAppear {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
        .onDisappear {
            // Live in the menu bar only, without a Dock icon, until a window is opened again.
            WindowOpener.updateDockIcon(closing: "main")
        }
        .modifier(QuitConfirmation())
    }
}

/// Asks before anything is stopped.
@MainActor
private struct QuitConfirmation: ViewModifier {
    private var monitor: Monitor { .shared }

    func body(content: Content) -> some View {
        content.alert(
            title,
            isPresented: Binding(
                get: { monitor.pendingQuit != nil },
                set: { if !$0 { monitor.pendingQuit = nil } }
            ),
            presenting: monitor.pendingQuit
        ) { request in
            Button(verb(request), role: .destructive) { monitor.perform(request) }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text(message(request))
        }
    }

    private var title: String {
        guard let request = monitor.pendingQuit, let first = request.groups.first else { return "Quit?" }
        let action = verb(request)
        if request.groups.count > 1 { return "\(action) \(request.groups.count) items?" }
        return first.copies > 1
            ? "\(action) all \(first.copies) copies of \(first.name)?" : "\(action) \(first.name)?"
    }

    private func verb(_ request: QuitRequest) -> String {
        switch request.action {
        case .quit: request.groups.contains { $0.kind == .app } ? "Quit" : "Stop"
        case .forceQuit: "Force Quit"
        case .reopen: "Restart"
        }
    }

    private func message(_ request: QuitRequest) -> String {
        var lines: [String] = []
        if request.groups.count > 1 {
            lines.append(request.groups.map(\.name).formatted(.list(type: .and)) + ".")
        }
        switch request.action {
        case .forceQuit:
            lines.append("Unsaved changes will be lost.")
        case .reopen:
            lines.append("It quits and opens again. Apps with unsaved changes can ask you to save first. "
                + "Windows and tabs come back only if the app is set to restore them.")
        case .quit:
            if request.groups.contains(where: { $0.kind == .app }) {
                lines.append("Apps with unsaved changes can ask you to save first.")
            }
            if request.groups.contains(where: { $0.kind != .app }) {
                lines.append("Background processes stop right away, and anything that relies on them may stop working.")
            }
        }
        return lines.joined(separator: "\n\n")
    }
}
