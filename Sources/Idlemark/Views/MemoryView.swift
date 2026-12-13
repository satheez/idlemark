import IdlemarkCore
import SwiftUI

@MainActor
struct MemoryView: View {
    @Bindable private var monitor = Monitor.shared

    var body: some View {
        VStack(spacing: 0) {
            MemoryHeader()
            filterPicker
            if monitor.isReady {
                ProcessListView()
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            footer
        }
        .animation(Motion.snappy, value: monitor.notice)
        .animation(Motion.snappy, value: monitor.filter)
        .searchable(text: $monitor.search, prompt: "Find an app or process")
        .sheet(isPresented: $monitor.showsFreeUp) { FreeUpView() }
    }

    private var filterPicker: some View {
        Picker("Show", selection: $monitor.filter) {
            Text("All").tag(ListFilter.all)
            Text("Apps").tag(ListFilter.apps)
            Text(monitor.suggestions.isEmpty ? "Idle" : "Idle (\(monitor.suggestions.count))").tag(ListFilter.idle)
            Text("Background").tag(ListFilter.background)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var footer: some View {
        let checked = monitor.checkedSuggestions
        let showsAction = monitor.filter == .idle && !monitor.suggestions.isEmpty
        if showsAction || monitor.notice != nil {
            FooterBar {
                if let notice = monitor.notice {
                    Text(notice).lineLimit(2)
                } else if checked.isEmpty {
                    Text("Tick what you want to quit.").foregroundStyle(.secondary)
                } else {
                    Text("\(checked.count) selected, using \(Format.bytes(checked.reduce(0) { $0 + $1.memory }))")
                        .monospacedDigit()
                }
                Spacer()
                if showsAction {
                    Button("Quit Selected…") { monitor.requestQuit(checked) }
                        .buttonStyle(.borderedProminent)
                        .disabled(checked.isEmpty)
                }
            }
        }
    }
}

/// Kept separate so its once-a-second updates don't touch the list below.
@MainActor
private struct MemoryHeader: View {
    private var monitor: Monitor { .shared }

    var body: some View {
        let memory = monitor.memory
        let history = monitor.history
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                GaugeRing(fraction: memory.usedFraction, color: memory.pressure.color)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: memory.pressure.symbol)
                            .foregroundStyle(memory.pressure.color)
                            .contentTransition(.symbolEffect(.replace))
                            .accessibilityHidden(true)
                        Text(memory.pressure.title).contentTransition(.opacity)
                    }
                    .font(.title2.weight(.semibold))
                    Text(explanation(memory)).foregroundStyle(.secondary).contentTransition(.opacity)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .animation(Motion.smooth, value: memory.pressure)
                Spacer(minLength: 16)
                Button { monitor.showsFreeUp = true } label: {
                    Label("Free Up Memory", systemImage: "bolt.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            MemoryBar(memory: memory).card()
            HStack(spacing: 10) {
                StatTile(
                    label: "Memory in use",
                    value: "\(Format.bytes(memory.used)) of \(Format.installed(memory.total))",
                    history: history.memory, color: Palette.apps,
                    help: "Apps, macOS and compressed memory together.")
                StatTile(
                    label: "Swapped to disk", value: Format.bytes(memory.swapUsed),
                    history: swapShares(history.swap, total: memory.total), color: Palette.system,
                    help: "Memory that didn't fit and was moved to the disk, which is much slower.")
                StatTile(
                    label: "CPU", value: "\(Int((monitor.cpu * 100).rounded()))%",
                    history: history.cpu, color: Palette.compressed,
                    help: "Share of all processor cores in use.")
            }
        }
        .padding(16)
    }

    /// Measured against installed memory, or against the highest reading once swap has outgrown that.
    private func swapShares(_ values: [Double], total: UInt64) -> [Double] {
        let top = max(Double(total), (values.max() ?? 0) * 1.1, 1)
        return values.map { $0 / top }
    }

    private func explanation(_ memory: MemoryStats) -> String {
        let heavySwap = memory.total > 0 && memory.swapUsed > memory.total / 4
        switch (memory.pressure, heavySwap) {
        case (.normal, false): return "There's enough room for everything that's open."
        case (.normal, true): return "It's coping, but some of what's open had to be moved to the disk."
        case (_, true): return "More is open than fits, so your Mac is using the slower disk as memory."
        case (_, false): return "macOS is squeezing memory to keep up."
        }
    }
}
