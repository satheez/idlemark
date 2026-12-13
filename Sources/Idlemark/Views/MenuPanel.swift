import AppKit
import IdlemarkCore
import SwiftUI

/// The quick look that drops down from the menu bar.
@MainActor
struct MenuPanel: View {
    private var monitor: Monitor { .shared }
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: monitor.memory.pressure.symbol)
                    .foregroundStyle(monitor.memory.pressure.color)
                Text(monitor.memory.pressure.title).font(.headline)
                Spacer()
                RollingText("CPU \(Int((monitor.cpu * 100).rounded()))%").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                MemoryBar(memory: monitor.memory, showsLegend: false)
                RollingText("\(Format.bytes(monitor.memory.used)) of \(Format.installed(monitor.memory.total)) in use")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            VStack(spacing: 6) {
                ForEach(topGroups) { group in
                    HStack(spacing: 8) {
                        RowIcon(path: group.bundlePath, fallback: "terminal", size: 18)
                        Text(group.copies > 1 ? "\(group.name)  ×\(group.copies)" : group.name).lineLimit(1)
                        Spacer()
                        RollingText(Format.bytes(group.memory)).foregroundStyle(.secondary)
                    }
                }
            }
            Button {
                monitor.section = .memory
                showWindow()
                // The window has to exist before it can show a sheet.
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    monitor.showsFreeUp = true
                }
            } label: {
                Label("Free Up Memory", systemImage: "bolt.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Divider()
            HStack {
                Button("Open Idlemark") { showWindow() }
                Spacer()
                Button {
                    openSettings()
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Image(systemName: "gearshape")
                }
                .help("Settings")
                .accessibilityLabel("Settings")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .help("Quit Idlemark")
                    .accessibilityLabel("Quit Idlemark")
            }
        }
        .monospacedDigit()
        .padding(14)
        .frame(width: 300)
        .background(VisibilityReporter(name: "panel"))
    }

    private var topGroups: [ProcessGroup] {
        Array(monitor.groups.filter { $0.kind != .system }.sorted { $0.memory > $1.memory }.prefix(5))
    }

    private func showWindow() {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
