import AppKit
import IdlemarkCore
import SwiftUI

enum SortColumn {
    case name, memory, cpu, disk
}

private enum Column {
    static let memory: CGFloat = 140
    static let cpu: CGFloat = 60
    static let disk: CGFloat = 80
    static let action: CGFloat = 84
}

@MainActor
struct ProcessListView: View {
    private var monitor: Monitor { .shared }
    @State private var sort = SortColumn.memory
    @State private var expanded: Set<String> = []
    @State private var showsSmall = false
    /// Row order at the moment the pointer entered the list. Rows hold still while you aim at one.
    @State private var heldOrder: [String: Int]?

    /// Hundreds of tiny processes add nothing, and drawing them costs CPU.
    private static let small: UInt64 = 20 << 20

    var body: some View {
        let groups = sortedGroups
        if groups.isEmpty {
            emptyState.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let hidesSmall = !showsSmall && monitor.search.isEmpty && monitor.filter != .idle && sort == .memory
            let shown = hidesSmall ? groups.filter { $0.memory >= Self.small } : groups
            VStack(spacing: 0) {
                columnHeader
                Divider()
                ScrollView {
                    LazyVStack(spacing: 2) {
                        if monitor.filter == .idle {
                            idleSections(shown)
                        } else {
                            rows(shown)
                        }
                        if shown.count < groups.count {
                            Button("Show \(groups.count - shown.count) smaller") { withAnimation(Motion.smooth) { showsSmall = true } }
                                .buttonStyle(.link)
                                .padding(8)
                        }
                    }
                    .padding(8)
                    .animation(Motion.smooth, value: shown.map(\.id))
                }
                .onHover { inside in
                    heldOrder = inside ? Self.order(of: sortedGroups) : nil
                }
                .onChange(of: monitor.filter) { heldOrder = nil }
            }
        }
    }

    // MARK: - Rows

    private func rows(_ groups: [ProcessGroup]) -> some View {
        let largest = Double(max(1, groups.map(\.memory).max() ?? 1))
        return ForEach(groups) { group in
            let isOpen = expanded.contains(group.id)
            GroupRow(
                model: RowModel(
                    group: group, status: monitor.status(of: group), largest: largest, isExpanded: isOpen,
                    isChecked: monitor.filter == .idle ? monitor.isChecked(group) : nil,
                    canQuit: monitor.canQuit(group)
                ),
                toggle: { toggle(group.id) }
            )
            .equatable()
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
            if isOpen {
                ForEach(group.processes) { process in
                    ProcessRow(process: process, group: group)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    @ViewBuilder
    private func idleSections(_ groups: [ProcessGroup]) -> some View {
        let apps = groups.filter { $0.kind == .app }
        let background = groups.filter { $0.kind != .app }
        if !apps.isEmpty {
            sectionTitle("Apps you haven't used for a while")
            rows(apps)
        }
        if !background.isEmpty {
            sectionTitle("Quiet background processes. Stop only what you recognize.")
            rows(background)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 2)
    }

    private func toggle(_ id: String) {
        withAnimation(Motion.snappy) {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
    }

    // MARK: - Filtering and sorting

    private var sortedGroups: [ProcessGroup] {
        var groups: [ProcessGroup]
        switch monitor.filter {
        case .all: groups = monitor.groups
        case .apps: groups = monitor.groups.filter { $0.kind == .app }
        case .idle: groups = monitor.suggestions
        case .background: groups = monitor.groups.filter { $0.kind != .app }
        }
        let search = monitor.search
        if !search.isEmpty {
            groups = groups.filter { group in
                group.name.localizedCaseInsensitiveContains(search)
                    || group.processes.contains { $0.name.localizedCaseInsensitiveContains(search) }
            }
        }
        groups.sort { isOrderedBefore($0, $1) }
        if let held = heldOrder {
            groups.sort { (held[$0.id] ?? Int.max, $0.id) < (held[$1.id] ?? Int.max, $1.id) }
        }
        return groups
    }

    private func isOrderedBefore(_ a: ProcessGroup, _ b: ProcessGroup) -> Bool {
        switch sort {
        case .name: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        case .memory: return a.memory > b.memory
        case .cpu: return a.cpu == b.cpu ? a.memory > b.memory : a.cpu > b.cpu
        case .disk: return a.disk == b.disk ? a.memory > b.memory : a.disk > b.disk
        }
    }

    private static func order(of groups: [ProcessGroup]) -> [String: Int] {
        Dictionary(groups.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Column header

    private var columnHeader: some View {
        HStack(spacing: 10) {
            headerButton("Name", .name).frame(maxWidth: .infinity, alignment: .leading)
            headerButton("Memory", .memory).frame(width: Column.memory, alignment: .trailing)
            headerButton("CPU", .cpu).frame(width: Column.cpu, alignment: .trailing)
                .help("100% is one full CPU core, as in Activity Monitor.")
            headerButton("Disk", .disk).frame(width: Column.disk, alignment: .trailing)
                .help("Reading and writing, including memory coming back from swap.")
            Color.clear.frame(width: Column.action, height: 1)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 6)
    }

    private func headerButton(_ title: String, _ column: SortColumn) -> some View {
        Button {
            withAnimation(Motion.smooth) { sort = column }
        } label: {
            HStack(spacing: 3) {
                Text(title)
                if sort == column {
                    Image(systemName: column == .name ? "chevron.up" : "chevron.down").imageScale(.small)
                }
            }
            .font(.caption.weight(sort == column ? .semibold : .regular))
            .foregroundStyle(sort == column ? Color.primary : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort by \(title)")
    }

    // MARK: - Empty

    @ViewBuilder
    private var emptyState: some View {
        if !monitor.search.isEmpty {
            ContentUnavailableView.search(text: monitor.search)
        } else if monitor.filter == .idle {
            ContentUnavailableView {
                Label("Nothing idle right now", systemImage: "moon.zzz")
            } description: {
                Text(idleExplanation)
            } actions: {
                Button("Other Ways to Free Memory") { monitor.showsFreeUp = true }
            }
        } else {
            ContentUnavailableView("Nothing to show", systemImage: "list.bullet")
        }
    }

    private var idleExplanation: String {
        let threshold = TimeInterval(Prefs.idleMinutes * 60)
        let watched = Date().timeIntervalSince(monitor.startedAt)
        let rule = "Apps appear here after \(Format.duration(threshold)) without being used or doing any work."
        return watched < threshold
            ? rule + " Idlemark has been watching for \(Format.duration(watched))."
            : rule
    }
}

// MARK: - An app

/// Exactly what a row shows. If none of it changed, the row isn't drawn again.
struct RowModel: Equatable, Sendable {
    enum Dot: Sendable { case inUse, working, quiet, idle, system }

    var id: String
    var name: String
    var caption: String
    var dot: Dot
    var memory: String
    /// Share of the largest row, in steps of 2% so tiny changes don't cause a redraw.
    var share: Int
    var cpu: String
    var disk: String
    var iconPath: String?
    var isSystem: Bool
    var isExpandable: Bool
    var isExpanded: Bool
    /// Nil where there is no checkbox.
    var isChecked: Bool?
    var canQuit: Bool
    /// Apps say Quit; helpers and background processes say Stop.
    var isApp: Bool
    /// Idle or left behind: the button stands out.
    var isSuggested: Bool

    init(
        group: ProcessGroup, status: ActivityStatus?, largest: Double, isExpanded: Bool, isChecked: Bool?, canQuit: Bool
    ) {
        id = group.id
        name = group.copies > 1 ? "\(group.name)  ×\(group.copies)" : group.name
        memory = Format.bytes(group.memory)
        share = Int((Double(group.memory) / largest * 50).rounded())
        cpu = Format.cpu(group.cpu)
        disk = Format.rate(group.disk)
        iconPath = group.bundlePath
        isSystem = group.kind == .system
        isExpandable = group.processes.count > 1
        self.isExpanded = isExpanded
        self.isChecked = isChecked
        self.canQuit = canQuit
        isApp = group.kind == .app
        isSuggested = group.isLeftBehind || (status?.isIdle ?? false)

        var parts: [String] = []
        switch status {
        case .inUse:
            dot = .inUse
            parts.append("In use")
        case .working:
            dot = .working
            parts.append("Working")
        case .quiet(let seconds):
            dot = .quiet
            parts.append(seconds < 60 ? "Recently active" : "Quiet for \(Format.duration(seconds))")
        case .idle(let seconds):
            dot = .idle
            parts.append("Idle for \(Format.duration(seconds))")
        case nil:
            dot = .system
            parts.append("Part of macOS")
        }
        if group.isLeftBehind { parts.append("left behind") }
        if group.hostsTools { parts.append("running other programs") }
        if group.processes.count > 1 { parts.append("\(group.processes.count) processes") }
        caption = parts.joined(separator: " · ")
    }
}

@MainActor
private struct GroupRow: View, Equatable {
    let model: RowModel
    let toggle: () -> Void
    @State private var isHovered = false

    private var monitor: Monitor { .shared }
    /// The current reading, since this row may have been drawn a while ago.
    private var group: ProcessGroup? { monitor.group(id: model.id) }

    nonisolated static func == (a: GroupRow, b: GroupRow) -> Bool { a.model == b.model }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                if let isChecked = model.isChecked {
                    Toggle("Select \(model.name)", isOn: Binding(
                        get: { isChecked },
                        set: { value in if let group { monitor.setChecked(group, value) } }
                    ))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                }
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(model.isExpanded ? 90 : 0))
                    .frame(width: 12)
                    .opacity(model.isExpandable ? 1 : 0)
                RowIcon(path: model.iconPath, fallback: model.isSystem ? "gearshape" : "terminal")
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.name).lineLimit(1)
                    HStack(spacing: 5) {
                        Circle().fill(dotColor).frame(width: 6, height: 6)
                        Text(model.caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                ShareBar(fraction: Double(model.share) / 50)
                RollingText(model.memory).fontWeight(.medium).frame(width: 64, alignment: .trailing)
            }
            .frame(width: Column.memory, alignment: .trailing)
            Text(model.cpu).foregroundStyle(.secondary).frame(width: Column.cpu, alignment: .trailing)
            Text(model.disk).foregroundStyle(.secondary).frame(width: Column.disk, alignment: .trailing)
            quitButton.frame(width: Column.action)
        }
        .monospacedDigit()
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            isHovered || model.isExpanded ? Palette.card : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .animation(Motion.hover, value: isHovered)
        .contentShape(Rectangle())
        .onTapGesture { if model.isExpandable { toggle() } }
        .onHover { isHovered = $0 }
        .contextMenu { menu }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: model.isExpanded ? "Hide processes" : "Show processes") { toggle() }
    }

    private var dotColor: Color {
        switch model.dot {
        case .inUse: .green
        case .working: Palette.apps
        case .quiet, .system: .secondary.opacity(0.6)
        case .idle: .orange
        }
    }

    private var quitButton: some View {
        let title = model.isApp ? "Quit" : "Stop"
        return Button { if let group { monitor.requestQuit([group]) } } label: {
            Label(title, systemImage: "xmark")
        }
        .buttonStyle(RowActionStyle(isSuggested: model.isSuggested))
        .help("\(title) \(model.name)")
        .accessibilityLabel("\(title) \(model.name)")
        .opacity(model.canQuit ? 1 : 0)
        .disabled(!model.canQuit)
    }

    @ViewBuilder
    private var menu: some View {
        if let group {
            if model.canQuit {
                Button(group.kind == .app ? "Quit" : "Stop…") { monitor.requestQuit([group]) }
                if group.kind == .app {
                    Button("Restart…") { monitor.requestQuit([group], action: .reopen) }
                }
                Button("Force Quit…") { monitor.requestQuit([group], action: .forceQuit) }
                Divider()
                Button("Never Suggest Quitting") { monitor.neverSuggest(group) }
            }
            if let path = group.bundlePath ?? group.roots.first.map({ $0.script.hasPrefix("/") ? $0.script : $0.path }),
               !path.isEmpty {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
        }
    }
}

// MARK: - One process inside an app

@MainActor
private struct ProcessRow: View {
    let process: ProcessSample
    let group: ProcessGroup

    private var canStop: Bool {
        // Stopping an app's main process is quitting the app, which has its own button.
        Monitor.shared.canQuit(group) && process.isOwn && (group.copies > 1 || process.pid != group.mainPID)
    }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Text(process.name).lineLimit(1)
                Text(verbatim: "\(process.pid)").foregroundStyle(.tertiary)
            }
            .padding(.leading, 54)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(Format.bytes(process.memory)).frame(width: Column.memory, alignment: .trailing)
            Text(Format.cpu(process.cpu)).frame(width: Column.cpu, alignment: .trailing)
            Text(Format.rate(process.disk)).frame(width: Column.disk, alignment: .trailing)
            Button { Monitor.shared.requestStop(process, in: group) } label: {
                Label("Stop", systemImage: "xmark")
            }
            .buttonStyle(RowActionStyle(isSuggested: false, isCompact: true))
            .help("Stop this process")
            .accessibilityLabel("Stop \(process.name)")
            .opacity(canStop ? 1 : 0)
            .disabled(!canStop)
            .frame(width: Column.action)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .help(process.script.isEmpty ? process.path : process.script)
        .contextMenu {
            if canStop {
                Button("Stop Process…") { Monitor.shared.requestStop(process, in: group) }
            }
            Button("Copy Process ID") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("\(process.pid)", forType: .string)
            }
        }
    }
}

/// A row's Quit or Stop button: big enough to hit without aiming, labelled so it's clear what it does.
struct RowActionStyle: ButtonStyle {
    var isSuggested: Bool
    var isCompact = false

    func makeBody(configuration: Configuration) -> some View {
        RowActionBody(
            label: configuration.label, isPressed: configuration.isPressed, isSuggested: isSuggested,
            isCompact: isCompact)
    }
}

@MainActor
private struct RowActionBody<Content: View>: View {
    let label: Content
    let isPressed: Bool
    let isSuggested: Bool
    let isCompact: Bool
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        label
            .labelStyle(.titleAndIcon)
            .font(isCompact ? .caption.weight(.semibold) : .callout.weight(.semibold))
            .imageScale(.small)
            .foregroundStyle(isSuggested ? Color.orange : Color.primary)
            .frame(minWidth: isCompact ? 60 : 72, minHeight: isCompact ? 22 : 28)
            .padding(.horizontal, 6)
            .background(fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isSuggested ? Color.orange.opacity(0.45) : Color.secondary.opacity(0.25))
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .scaleEffect(isPressed ? 0.96 : 1)
            .animation(Motion.hover, value: isHovered)
            .onHover { isHovered = $0 && isEnabled }
    }

    private var fill: Color {
        let base = isSuggested ? Color.orange : Color.secondary
        return base.opacity(isPressed ? 0.3 : isHovered ? 0.22 : isSuggested ? 0.14 : 0.1)
    }
}
