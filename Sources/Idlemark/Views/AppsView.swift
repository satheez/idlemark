import AppKit
import IdlemarkCore
import SwiftUI

/// The Apps section: what's installed, what deleted apps left behind, and what starts by itself.
@MainActor
struct AppsView: View {
    @Bindable private var model = AppsModel.shared
    @Bindable private var startup = StartupModel.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Group {
                switch model.page {
                case .installed: InstalledList().transition(.opacity)
                case .leftovers: LeftoverList().transition(.opacity)
                case .startup: StartupList().transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .searchable(text: $model.search, prompt: "Find an app")
        .onAppear { model.appear() }
        .animation(Motion.snappy, value: model.page)
        .animation(Motion.snappy, value: model.notice)
        .animation(Motion.snappy, value: startup.notice)
        .sheet(item: $model.target) { UninstallView(app: $0) }
        .alert(clearTitle, isPresented: $model.confirmsClearing) {
            Button("Move to Trash", role: .destructive) { model.clearLeftovers() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can put them back until you empty the Trash. If an app you deleted is ever installed again, "
                + "it starts fresh.")
        }
        .alert(
            "Remove \(startup.pendingRemoval?.title ?? "this item")?",
            isPresented: Binding(
                get: { startup.pendingRemoval != nil }, set: { if !$0 { startup.pendingRemoval = nil } }),
            presenting: startup.pendingRemoval
        ) { item in
            Button("Move to Trash", role: .destructive) { startup.remove(item) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("Its startup file goes to the Trash, so macOS stops trying to start it.\n\n\(item.plist)")
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: symbol).foregroundStyle(Palette.apps).accessibilityHidden(true)
                        RollingText(title)
                    }
                    .font(.title2.weight(.semibold))
                    Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if model.page == .installed {
                    if model.isMeasuring { ProgressView().controlSize(.small).help("Measuring apps") }
                    Picker("Sort by", selection: $model.order) {
                        ForEach(AppOrder.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            Picker("Show", selection: $model.page) {
                Text("Installed").tag(AppsPage.installed)
                Text("Leftovers").tag(AppsPage.leftovers)
                Text("Startup Items").tag(AppsPage.startup)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .monospacedDigit()
        .padding(16)
    }

    private var symbol: String {
        switch model.page {
        case .installed: "square.grid.2x2.fill"
        case .leftovers: "shippingbox.fill"
        case .startup: "power"
        }
    }

    private var title: String {
        switch model.page {
        case .installed:
            let size = model.apps.reduce(0) { $0 + $1.size }
            return model.apps.isEmpty ? "Apps" : "\(model.apps.count) apps, \(Format.disk(size))"
        case .leftovers:
            let size = model.leftovers.reduce(0) { $0 + $1.size }
            return model.leftovers.isEmpty ? "Leftovers" : "\(Format.disk(size)) left behind"
        case .startup:
            return startup.items.isEmpty ? "Startup items" : "\(startup.items.filter(\.isOn).count) start by themselves"
        }
    }

    private var subtitle: String {
        switch model.page {
        case .installed: "Uninstalling an app also finds the files it keeps elsewhere."
        case .leftovers: "Files from apps that aren't on this Mac any more."
        case .startup: "Helpers that apps and tools added, so they run without being opened."
        }
    }

    // MARK: - Footer

    @ViewBuilder
    private var footer: some View {
        let notice = model.page == .startup ? startup.notice : model.notice
        let checked = model.checkedLeftovers
        let showsAction = model.page == .leftovers && !model.leftovers.isEmpty
        if showsAction || notice != nil {
            FooterBar {
                if model.isClearing {
                    ProgressView().controlSize(.small)
                    Text("Moving to the Trash…")
                } else if let notice {
                    Text(notice).lineLimit(3)
                    if notice.contains("Trash") { Button("Open Trash") { StorageModel.shared.openTrash() } }
                } else {
                    Text(checked.isEmpty
                        ? "Tick what you want to remove."
                        : "\(checked.count) selected, \(Format.disk(checked.reduce(0) { $0 + $1.size }))")
                        .monospacedDigit()
                }
                Spacer()
                if showsAction {
                    Button("Move to Trash…") { model.confirmsClearing = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(checked.isEmpty || model.isClearing || model.isChecking)
                }
            }
        }
    }

    private var clearTitle: String {
        let checked = model.checkedLeftovers
        return "Move \(checked.count == 1 ? checked[0].title : "\(checked.count) leftovers") to the Trash?"
    }
}

// MARK: - Installed

@MainActor
private struct InstalledList: View {
    private var model: AppsModel { .shared }

    var body: some View {
        let apps = model.shownApps
        if model.apps.isEmpty {
            if model.isLoading {
                ProgressView("Looking for apps…")
            } else {
                ContentUnavailableView {
                    Label("No apps found", systemImage: "square.grid.2x2")
                } description: {
                    Text("Idlemark looks in Applications, and in the Applications folder in your home folder.")
                } actions: {
                    Button("Look Again") { model.reload() }
                }
            }
        } else if apps.isEmpty {
            ContentUnavailableView.search(text: model.search)
        } else {
            let largest = apps.map(\.size).max() ?? 1
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(apps) { AppRow(app: $0, largest: largest) }
                }
                .padding(8)
                .animation(Motion.smooth, value: apps.map(\.id))
            }
        }
    }
}

@MainActor
private struct AppRow: View {
    let app: InstalledApp
    let largest: UInt64
    @State private var isHovered = false

    private var model: AppsModel { .shared }

    /// Not opened for half a year: the button stands out.
    private var isUnused: Bool { app.lastUsed.map { Date().timeIntervalSince($0) > 180 * 86_400 } ?? false }

    var body: some View {
        HStack(spacing: 10) {
            RowIcon(path: app.path, fallback: "app.dashed", size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).lineLimit(1)
                Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            ShareBar(fraction: Double(app.size) / Double(max(1, largest)))
            Text(app.size == 0 ? "–" : Format.disk(app.size))
                .fontWeight(.medium)
                .frame(width: 70, alignment: .trailing)
            Button { model.prepare(app) } label: { Label("Uninstall", systemImage: "trash") }
                .buttonStyle(RowActionStyle(isSuggested: isUnused))
                .help("Uninstall \(app.name)")
                .accessibilityLabel("Uninstall \(app.name)")
        }
        .monospacedDigit()
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isHovered ? Palette.card : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(Motion.hover, value: isHovered)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .help(app.path)
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(URL(fileURLWithPath: app.path)) }
            FinderButton(path: app.path)
            Divider()
            Button("Uninstall…") { model.prepare(app) }
        }
    }

    private var caption: String {
        var parts: [String] = []
        if let version = app.version { parts.append("Version \(version)") }
        if let date = app.lastUsed { parts.append("opened \(date.formatted(.relative(presentation: .named)))") }
        if app.homebrewName != nil { parts.append("from Homebrew") }
        if app.isFromApple { parts.append("by Apple") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Leftovers

@MainActor
private struct LeftoverList: View {
    private var model: AppsModel { .shared }

    var body: some View {
        Group {
            if model.leftovers.isEmpty {
                if model.isChecking {
                    ProgressView("Looking for leftovers…")
                } else {
                    ContentUnavailableView {
                        Label("No leftovers", systemImage: "sparkles")
                    } description: {
                        Text("Nothing over 500 KB was left by apps you've deleted.")
                    } actions: {
                        Button("Check Again") { model.checkLeftovers() }
                    }
                }
            } else {
                let leftovers = model.shownLeftovers
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(leftovers) { row($0) }
                        note
                    }
                    .padding(8)
                    .animation(Motion.smooth, value: leftovers.map(\.id))
                }
            }
        }
        .onAppear { if !model.hasChecked { model.checkLeftovers() } }
    }

    private func row(_ leftover: Leftover) -> some View {
        HStack(spacing: 10) {
            Toggle("Select \(leftover.title)", isOn: Binding(
                get: { model.isChecked(leftover) },
                set: { model.setChecked(leftover, $0) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(model.isClearing)
            RowIcon(path: nil, fallback: "app.dashed", size: 26)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(leftover.title).lineLimit(1)
                    Text(leftover.identifier).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
                }
                Text(caption(leftover)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            Text(Format.disk(leftover.size)).fontWeight(.medium).monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .help(leftover.files.map(\.path).joined(separator: "\n"))
        .contextMenu {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting(leftover.files.map { URL(fileURLWithPath: $0.path) })
            }
        }
    }

    private func caption(_ leftover: Leftover) -> String {
        var parts = [leftover.files.count == 1 ? "1 item" : "\(leftover.files.count) items"]
        if let date = leftover.lastChanged {
            parts.append("last changed \(date.formatted(.relative(presentation: .named)))")
        }
        if leftover.mayHoldDocuments { parts.append("may hold documents, so check first") }
        if leftover.sharesMaker { parts.append("another app from this maker is installed") }
        return parts.joined(separator: " · ")
    }

    private var note: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Only old leftovers that nothing else could be using start ticked. macOS hides some folders without "
                + "Full Disk Access.")
            Button("Allow Full Disk Access…") { StorageModel.shared.openFullDiskAccess() }.buttonStyle(.link)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Startup items

@MainActor
private struct StartupList: View {
    private var model: StartupModel { .shared }
    private var search: String { AppsModel.shared.search }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                section("Yours", .user)
                section("For everyone who uses this Mac", .everyone)
                section("Run by macOS for an app. Changing these needs an administrator.", .system)
                loginItems
            }
            .padding(8)
            .animation(Motion.smooth, value: model.items.map(\.id))
        }
        .overlay { if model.isLoading, model.items.isEmpty { ProgressView() } }
        .onAppear { model.reload() }
    }

    @ViewBuilder
    private func section(_ title: String, _ scope: StartupItem.Scope) -> some View {
        let items = model.items.filter { $0.scope == scope }
            .filter { search.isEmpty || ($0.title + " " + $0.label).localizedCaseInsensitiveContains(search) }
        if !items.isEmpty {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 2)
            ForEach(items) { row($0) }
        }
    }

    private func row(_ item: StartupItem) -> some View {
        HStack(spacing: 10) {
            RowIcon(path: item.appPath, fallback: item.scope == .system ? "gearshape" : "terminal")
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(dot(item)).frame(width: 6, height: 6)
                    Text(caption(item)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            if item.isProgramMissing, item.scope == .user {
                Button { model.pendingRemoval = item } label: { Label("Remove", systemImage: "trash") }
                    .buttonStyle(RowActionStyle(isSuggested: true))
                    .accessibilityLabel("Remove \(item.title)")
            }
            if model.changing.contains(item.id) { ProgressView().controlSize(.small) }
            if item.scope != .system {
                Toggle("Start \(item.title) by itself", isOn: Binding(
                    get: { item.isOn }, set: { model.setOn(item, $0) }
                ))
                .settingsSwitch()
                .disabled(model.changing.contains(item.id))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .help(item.label + "\n" + (item.script ?? item.program ?? item.plist))
        .contextMenu {
            FinderButton(path: item.plist)
            if item.scope == .user { Button("Remove…") { model.pendingRemoval = item } }
        }
    }

    private func dot(_ item: StartupItem) -> Color {
        if item.isProgramMissing { return .orange }
        return item.isRunning ? .green : .secondary.opacity(0.6)
    }

    private func caption(_ item: StartupItem) -> String {
        if item.isProgramMissing { return "Its program is gone, so it can't start" }
        let timing: String = switch item.timing {
        case .alwaysRunning: "Kept running"
        case .atLogin: item.scope == .system ? "Starts with the Mac" : "Starts at login"
        case .every(let seconds): "Runs every \(Format.duration(seconds))"
        case .scheduled: "Runs on a schedule"
        case .onDemand: "Starts when something needs it"
        }
        if !item.isOn { return "Off · " + timing.prefix(1).lowercased() + String(timing.dropFirst()) }
        return item.isRunning ? timing + " · running now" : timing
    }

    /// Apps can also register with macOS directly. Only System Settings can list those.
    private var loginItems: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Apps can also add themselves to macOS's own list, which only System Settings can show.")
            Button("Open Login Items…") { model.openLoginItems() }.buttonStyle(.link)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
