import AppKit
import IdlemarkCore
import SwiftUI

/// The panel that drops down from the menu bar.
@MainActor
struct MenuPanel: View {
    private var monitor: Monitor { .shared }
    private let close: () -> Void

    init(close: @escaping () -> Void = {}) {
        self.close = close
    }

    var body: some View {
        let memory = monitor.memory
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: memory.pressure.symbol)
                    .foregroundStyle(memory.pressure.color)
                    .accessibilityHidden(true)
                Text(memory.pressure.title).font(.headline)
                Spacer()
                RollingText("CPU \(Int((monitor.cpu * 100).rounded()))%").foregroundStyle(.secondary)
            }

            VStack(spacing: 8) {
                FreeUpButton(
                    fraction: memory.usedFraction, color: memory.pressure.color, ready: monitor.readyToFree, size: 156
                ) {
                    close()
                    WindowOpener.showFreeUp()
                }
                RollingText(summary(memory))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)

            Divider()
            Text("Using the most").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            VStack(spacing: 8) {
                ForEach(topGroups) { group in
                    HStack(spacing: 8) {
                        RowIcon(path: group.bundlePath, fallback: "terminal", size: 20)
                        Text(group.copies > 1 ? "\(group.name)  ×\(group.copies)" : group.name).lineLimit(1)
                        Spacer()
                        RollingText(Format.bytes(group.memory)).foregroundStyle(.secondary)
                    }
                }
            }

            Divider()
            HStack(spacing: 4) {
                Button("Open Idlemark") {
                    close()
                    WindowOpener.showMain()
                }
                Spacer()
                Button {
                    close()
                    WindowOpener.showSettings()
                } label: {
                    Image(systemName: "gearshape").frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help("Settings")
                .accessibilityLabel("Settings")
                Button { NSApp.terminate(nil) } label: {
                    Image(systemName: "power").frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help("Quit Idlemark")
                .accessibilityLabel("Quit Idlemark")
            }
        }
        .monospacedDigit()
        .padding(16)
        .frame(width: 320)
        .background(VisibilityReporter(name: "panel"))
    }

    private func summary(_ memory: MemoryStats) -> String {
        let used = "\(Format.bytes(memory.used)) of \(Format.installed(memory.total)) in use"
        return memory.swapUsed > 0 ? used + " · \(Format.bytes(memory.swapUsed)) swapped" : used
    }

    private var topGroups: [ProcessGroup] {
        Array(monitor.groups.filter { $0.kind != .system }.sorted { $0.memory > $1.memory }.prefix(5))
    }
}
