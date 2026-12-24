import AppKit
import IdlemarkCore
import SwiftUI

@MainActor
struct StorageView: View {
    @Bindable private var model = StorageModel.shared
    /// Starts empty so the ring and bar fill up as the section opens.
    @State private var hasAppeared = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Group {
                switch model.page {
                case .cleanUp: CleanUpList().transition(.opacity)
                case .duplicates: DuplicatesPage().transition(.opacity)
                case .projects: ProjectsPage().transition(.opacity)
                case .folders: FolderList().transition(.opacity)
                case .files: LargeFileList().transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .onAppear {
            model.appear()
            hasAppeared = true
        }
        .animation(Motion.snappy, value: model.page)
        .animation(Motion.snappy, value: model.notice)
        .alert(cleanupTitle, isPresented: $model.confirmsCleanup) {
            Button("Clean Up", role: .destructive) { model.clean() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(cleanupMessage)
        }
        .alert(
            "Move \(model.pendingTrash?.name ?? "this item") to the Trash?",
            isPresented: Binding(
                get: { model.pendingTrash != nil },
                set: { if !$0 { model.pendingTrash = nil } }
            ),
            presenting: model.pendingTrash
        ) { node in
            Button("Move to Trash", role: .destructive) { model.trash(node) }
            Button("Cancel", role: .cancel) {}
        } message: { node in
            Text("\(Format.disk(node.size)) in \((node.path as NSString).deletingLastPathComponent)\n\nYou can put it back until you empty the Trash.")
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Image(systemName: "internaldrive.fill")
                                .foregroundStyle(level.color)
                                .accessibilityHidden(true)
                            RollingText("\(Format.disk(model.available)) available")
                        }
                        .font(.title2.weight(.semibold))
                        Text(advice).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Palette.track
                                Palette.apps.frame(width: proxy.size.width * shownFraction)
                                    .animation(Motion.smooth, value: shownFraction)
                            }
                            .clipShape(Capsule())
                        }
                        .frame(height: 10)
                        Text("\(Format.disk(used)) used of \(Format.disk(model.total))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .card()
                }
                cleanUpButton
            }
            Picker("Show", selection: $model.page) {
                Text("Clean Up").tag(StoragePage.cleanUp)
                Text("Duplicates").tag(StoragePage.duplicates)
                Text("Projects").tag(StoragePage.projects)
                Text("Folders").tag(StoragePage.folders)
                Text("Large Files").tag(StoragePage.files)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .monospacedDigit()
        .padding(16)
    }

    /// Opens Clean Up, or asks to clean what's ticked when it's already open.
    private var cleanUpButton: some View {
        let checked = model.checkedItems.reduce(0) { $0 + $1.size }
        let caption: String = if model.isChecking {
            "Looking…"
        } else if model.page != .cleanUp {
            "See what's safe"
        } else if checked > 0 {
            "\(Format.disk(checked)) ready"
        } else {
            "Tick items below"
        }
        return RoundActionButton(
            fraction: shownFraction, color: level.color, symbol: "sparkles", title: "Clean Up", caption: caption,
            size: 150, isEnabled: !model.isCleaning,
            help: "Clean up caches, logs and old installers",
            label: "Clean Up",
            value: "\(Int((usedFraction * 100).rounded())) percent of the disk used"
                + (checked > 0 ? ", \(Format.disk(checked)) ready to clean" : "")
        ) {
            if model.page != .cleanUp {
                model.page = .cleanUp
            } else if checked > 0, !model.isChecking {
                model.confirmsCleanup = true
            }
        }
    }

    private var used: UInt64 { model.total - min(model.total, model.available) }
    private var usedFraction: Double { model.total == 0 ? 0 : Double(used) / Double(model.total) }

    private var shownFraction: Double { hasAppeared ? usedFraction : 0 }

    private var level: MemoryPressure {
        guard model.total > 0 else { return .normal }
        let free = 1 - usedFraction
        return free < 0.05 ? .critical : free < 0.12 ? .warning : .normal
    }

    private var advice: String {
        switch level {
        case .normal: "There's enough room on your disk."
        case .warning: "Space is getting tight. macOS also needs free disk space for swapped memory."
        case .critical: "Your disk is nearly full, which can slow your Mac down or stop updates."
        }
    }

    // MARK: - Footer

    @ViewBuilder
    private var footer: some View {
        let checked = model.checkedItems
        let showsAction = model.page == .cleanUp && !model.items.isEmpty
        // Duplicates and Projects have their own.
        let hasOwnFooter = model.page == .duplicates || model.page == .projects
        if !hasOwnFooter, showsAction || model.notice != nil {
            FooterBar {
                if model.isCleaning {
                    ProgressView().controlSize(.small)
                    Text("Cleaning…")
                } else if let notice = model.notice {
                    Text(notice).lineLimit(3)
                    if notice.contains("Trash") { Button("Open Trash") { model.openTrash() } }
                } else {
                    Text(checked.isEmpty
                        ? "Tick what you want to clean."
                        : "\(checked.count) selected, \(Format.disk(checked.reduce(0) { $0 + $1.size }))")
                        .monospacedDigit()
                }
                Spacer()
                if showsAction {
                    Button("Clean Up…") { model.confirmsCleanup = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(checked.isEmpty || model.isCleaning || model.isChecking)
                }
            }
        }
    }

    private var cleanupTitle: String {
        "Clean up \(Format.disk(model.checkedItems.reduce(0) { $0 + $1.size }))?"
    }

    private var cleanupMessage: String {
        let checked = model.checkedItems
        var lines = [Self.list(checked)]
        let costly = checked.filter { !$0.isSuggested && $0.method == .deleteContents }
        if !costly.isEmpty {
            lines.append("Slow or awkward to replace: " + Self.list(costly))
        }
        if checked.contains(where: { $0.method == .deleteContents }) {
            lines.append("Caches and logs are deleted for good. Apps make new caches when they need them.")
        }
        if checked.contains(where: { $0.method == .trash }) {
            lines.append("Installers go to the Trash.")
        }
        if checked.contains(where: { $0.method == .deleteFiles }) {
            lines.append("History and cookies are deleted for good. Deleting cookies signs you out of websites.")
        }
        return lines.joined(separator: "\n\n")
    }

    /// The largest few by name, so the message still fits when everything is selected.
    private static func list(_ items: [CleanupItem]) -> String {
        let shown = 6
        var names = items.prefix(shown).map(\.title)
        if items.count > shown { names.append("\(items.count - shown) more") }
        return names.formatted(.list(type: .and)) + "."
    }
}

// MARK: - Clean Up

/// One checkbox behind a "select all" checkbox.
private struct CheckSource {
    var isOn: Binding<Bool>
}

@MainActor
private struct CleanUpList: View {
    private var model: StorageModel { .shared }

    var body: some View {
        if model.items.isEmpty {
            if model.isChecking {
                ProgressView("Looking for caches…")
            } else {
                ContentUnavailableView {
                    Label("Nothing to clean", systemImage: "sparkles")
                } description: {
                    Text("No large caches, logs or installers were found.")
                } actions: {
                    Button("Check Again") { model.checkCleanup() }
                }
            }
        } else {
            VStack(spacing: 0) {
                selectionBar
                Divider()
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(CleanupCategory.allCases, id: \.rawValue) { category in
                            let items = model.items.filter { $0.category == category }
                            if !items.isEmpty {
                                title(category, items)
                                ForEach(items) { item in
                                    row(item).transition(.opacity.combined(with: .move(edge: .trailing)))
                                }
                            }
                        }
                    }
                    .padding(8)
                    .animation(Motion.smooth, value: model.items.map(\.id))
                }
            }
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 12) {
            // History and cookies have to be ticked on purpose.
            checkAll("Select all", model.items.filter { $0.category != .browsingData })
            Spacer()
            if model.isChecking { ProgressView().controlSize(.small) }
            Button("Suggested Only") { model.checkSuggested() }
                .disabled(model.isSuggestedSelection || model.isCleaning)
                .help("Tick only what comes back by itself at no real cost")
            Button { model.checkCleanup() } label: { Image(systemName: "arrow.clockwise") }
                .disabled(model.isChecking || model.isCleaning)
                .help("Check again")
                .accessibilityLabel("Check again")
        }
        .controlSize(.small)
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
    }

    /// Ticks or unticks every item that can be cleaned. Shows a dash when only some are ticked.
    private func checkAll(_ label: String, _ items: [CleanupItem]) -> some View {
        let sources = items.filter { $0.isSelectable }.map { item in
            CheckSource(isOn: Binding(
                get: { model.isChecked(item) },
                set: { model.setChecked(item, $0) }
            ))
        }
        return Toggle(label, sources: sources, isOn: \.isOn)
            .toggleStyle(.checkbox)
            .disabled(sources.isEmpty || model.isCleaning)
    }

    private func title(_ category: CleanupCategory, _ items: [CleanupItem]) -> some View {
        HStack {
            checkAll(category.title, items)
            Spacer()
            Text(Format.disk(items.reduce(0) { $0 + $1.size })).monospacedDigit()
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private func row(_ item: CleanupItem) -> some View {
        HStack(spacing: 10) {
            Toggle("Select \(item.title)", isOn: Binding(
                get: { model.isChecked(item) },
                set: { model.setChecked(item, $0) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(!item.isSelectable || model.isCleaning)
            RowIcon(path: item.appPath, fallback: symbol(item.category), size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1)
                Text(item.usedBy.map { "In use by \($0). Quit it to clean this." } ?? item.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let command = item.command {
                Button("Copy Command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                }
                .controlSize(.small)
                .help(command)
            }
            Text(Format.disk(item.size)).fontWeight(.medium).monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .help(item.path)
        .contextMenu { FinderButton(path: item.path) }
    }

    private func symbol(_ category: CleanupCategory) -> String {
        switch category {
        case .apps: "app.dashed"
        case .browsers: "globe"
        case .browsingData: "clock.arrow.circlepath"
        case .developer: "hammer"
        case .logs: "doc.text"
        case .installers: "shippingbox"
        }
    }
}

// MARK: - Folders

@MainActor
private struct FolderList: View {
    private var model: StorageModel { .shared }

    var body: some View {
        if let folder = model.folder {
            VStack(spacing: 0) {
                trail
                Divider()
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(folder.children) { node in
                            StorageRow(node: node, largest: folder.children.first?.size ?? 1, showsFolder: false)
                        }
                        if folder.unlisted > 0 {
                            note("Smaller items: \(Format.disk(folder.unlisted))")
                        }
                        if folder === model.root { rootNotes }
                    }
                    .padding(8)
                }
                // Slide the way you're going: deeper from the right, back from the left.
                .id(folder.path)
                .transition(.push(from: model.isGoingDeeper ? .trailing : .leading))
            }
            .clipped()
        } else {
            ScanPrompt()
        }
    }

    private var trail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(model.trail) { node in
                    if node !== model.root {
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }
                    Button(node.name) { model.show(folder: node) }
                        .buttonStyle(.plain)
                        .foregroundStyle(node === model.folder ? Color.primary : Color.secondary)
                        .fontWeight(node === model.folder ? .semibold : .regular)
                }
                Button { model.startScan() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Measure again")
                    .accessibilityLabel("Measure again")
                    .padding(.leading, 8)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private var rootNotes: some View {
        note("The rest of the used space is macOS itself, swapped memory and system data.")
        if model.unreadable > 0 {
            HStack {
                Text("macOS kept \(model.unreadable) folders private, so some sizes are too low.")
                Button("Allow Full Disk Access…") { model.openFullDiskAccess() }.buttonStyle(.link)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
    }
}

// MARK: - Large files

@MainActor
private struct LargeFileList: View {
    private var model: StorageModel { .shared }
    /// Set in Settings › Storage.
    @AppStorage(PrefKey.largeFileMegabytes) private var minimumMegabytes = 100

    var body: some View {
        let minimum = UInt64(max(100, minimumMegabytes)) << 20
        let files = model.largeFiles.filter { $0.size >= minimum }
        if model.scan != .done {
            ScanPrompt()
        } else if files.isEmpty {
            ContentUnavailableView(
                "No large files", systemImage: "doc",
                description: Text("Nothing in your home folder is over \(minimumMegabytes >= 1024 ? "\(minimumMegabytes / 1024) GB" : "\(minimumMegabytes) MB").")
            )
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(files) { node in
                        StorageRow(node: node, largest: files.first?.size ?? 1, showsFolder: true)
                    }
                }
                .padding(8)
            }
        }
    }
}

// MARK: - Shared pieces

@MainActor
private struct ScanPrompt: View {
    private var model: StorageModel { .shared }

    var body: some View {
        if case .scanning(let bytes) = model.scan {
            VStack(spacing: 12) {
                ProgressView()
                RollingText(bytes == 0 ? "Measuring…" : "Measured \(Format.disk(bytes)) so far")
                Button("Cancel") { model.cancelScan() }
            }
        } else {
            ContentUnavailableView {
                Label("See what takes up space", systemImage: "internaldrive")
            } description: {
                Text("Idlemark measures your home folder and Applications. macOS will ask before it can look in "
                    + "Desktop, Documents and Downloads.")
            } actions: {
                Button("Measure Folders") { model.startScan() }.buttonStyle(.borderedProminent)
            }
        }
    }
}

@MainActor
private struct StorageRow: View {
    let node: StorageNode
    let largest: UInt64
    let showsFolder: Bool
    @State private var isHovered = false

    private var model: StorageModel { .shared }

    var body: some View {
        HStack(spacing: 10) {
            RowIcon(path: node.path, fallback: "doc")
            VStack(alignment: .leading, spacing: 1) {
                Text(node.name).lineLimit(1).truncationMode(.middle)
                if showsFolder {
                    Text(shortFolder).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 12)
            Button { model.pendingTrash = node } label: {
                Image(systemName: "trash").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Move to Trash")
            .accessibilityLabel("Move \(node.name) to the Trash")
            .opacity(isHovered && model.mayTrash(node) ? 1 : 0)
            .disabled(!model.mayTrash(node))
            ShareBar(fraction: Double(node.size) / Double(max(1, largest)), width: 100)
            Text(Format.disk(node.size)).fontWeight(.medium).monospacedDigit().frame(width: 70, alignment: .trailing)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .opacity(node.isFolder ? 1 : 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            isHovered ? Palette.card : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(Motion.hover, value: isHovered)
        .contentShape(Rectangle())
        .onTapGesture { model.show(folder: node) }
        .onHover { isHovered = $0 }
        .help(node.path)
        .contextMenu {
            FinderButton(path: node.path)
            if model.mayTrash(node) {
                Button("Move to Trash…") { model.pendingTrash = node }
            }
        }
    }

    private var shortFolder: String {
        let folder = (node.path as NSString).deletingLastPathComponent
        return (folder as NSString).abbreviatingWithTildeInPath
    }
}

struct FinderButton: View {
    let path: String

    var body: some View {
        Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
    }
}
