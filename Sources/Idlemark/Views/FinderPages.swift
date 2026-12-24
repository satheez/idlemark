import AppKit
import IdlemarkCore
import SwiftUI

// Storage › Duplicates and Storage › Projects. Both search only when asked, because reading files takes a while.

/// Explains a search and starts it, or shows how far it has got.
@MainActor
private struct SearchPrompt: View {
    let state: SearchState
    let title: String
    let symbol: String
    let explanation: String
    let button: String
    let start: () -> Void
    let cancel: () -> Void

    var body: some View {
        if case .searching(let progress) = state {
            VStack(spacing: 12) {
                ProgressView()
                RollingText(progress)
                Button("Cancel", action: cancel)
            }
        } else {
            ContentUnavailableView {
                Label(title, systemImage: symbol)
            } description: {
                Text(explanation)
            } actions: {
                Button(button, action: start).buttonStyle(.borderedProminent)
            }
        }
    }
}

/// The bar above a list: what to tick at once, and search again.
@MainActor
private struct ListBar<Content: View>: View {
    let refresh: () -> Void
    let isBusy: Bool
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                content
                Spacer()
                Button(action: refresh) { Image(systemName: "arrow.clockwise") }
                    .help("Search again")
                    .accessibilityLabel("Search again")
            }
            .controlSize(.small)
            .disabled(isBusy)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            Divider()
        }
    }
}

/// The bar below a list: what's ticked, or what just happened.
@MainActor
private struct TrashFooter: View {
    let isBusy: Bool
    let notice: String?
    let count: Int
    let size: UInt64
    let hint: String
    let showsAction: Bool
    let action: () -> Void

    var body: some View {
        if showsAction || notice != nil {
            FooterBar {
                if isBusy {
                    ProgressView().controlSize(.small)
                    Text("Moving to the Trash…")
                } else if let notice {
                    Text(notice).lineLimit(3)
                    if notice.contains("Trash") { Button("Open Trash") { StorageModel.shared.openTrash() } }
                } else {
                    Text(count == 0 ? hint : "\(count) selected, \(Format.disk(size))").monospacedDigit()
                }
                Spacer()
                if showsAction {
                    Button("Move to Trash…", action: action)
                        .buttonStyle(.borderedProminent)
                        .disabled(count == 0 || isBusy)
                }
            }
        }
    }
}

// MARK: - Duplicates

@MainActor
struct DuplicatesPage: View {
    @Bindable private var model = DuplicatesModel.shared

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if model.state != .done {
                    SearchPrompt(
                        state: model.state, title: "Find identical files", symbol: "doc.on.doc",
                        explanation: "Idlemark compares files in Desktop, Documents, Downloads, Movies, Music and Pictures, "
                            + "byte by byte. macOS asks before it can look there. Apps, photo libraries and code are skipped.",
                        button: "Find Duplicates", start: { model.search() }, cancel: { model.cancel() })
                } else if model.groups.isEmpty {
                    ContentUnavailableView {
                        Label("No duplicates", systemImage: "checkmark.circle")
                    } description: {
                        Text("No two files over \(Prefs.duplicateMegabytes) MB are the same.")
                    } actions: {
                        Button("Search Again") { model.search() }
                    }
                } else {
                    list
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            TrashFooter(
                isBusy: model.isRemoving, notice: model.notice, count: model.chosen.count, size: model.chosenSize,
                hint: "Tick the copies you don't need. One of each always stays.",
                showsAction: model.state == .done && !model.groups.isEmpty, action: { model.confirmsRemoval = true })
        }
        .animation(Motion.snappy, value: model.state)
        .animation(Motion.snappy, value: model.notice)
        .alert(
            "Move \(model.chosen.count == 1 ? "1 copy" : "\(model.chosen.count) copies") to the Trash?",
            isPresented: $model.confirmsRemoval
        ) {
            Button("Move to Trash", role: .destructive) { model.remove() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("One copy of every file stays. Each is compared with it once more before it's moved.")
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ListBar(refresh: { model.search() }, isBusy: model.isRemoving) {
                Button("Tick Extra Copies") { model.chooseExtras() }
                    .help("Ticks every copy except the one that looks most like the original")
                Button("Untick All") { model.chooseNone() }.disabled(model.chosen.isEmpty)
                Text("\(Format.disk(model.groups.reduce(0) { $0 + $1.extra })) in extra copies")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(model.groups) { group($0) }
                }
                .padding(16)
            }
        }
    }

    private func group(_ group: DuplicateGroup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                RowIcon(path: group.files.first?.path, fallback: "doc", size: 26)
                Text(((group.files.first?.path ?? "") as NSString).lastPathComponent)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text("\(group.files.count) × \(Format.disk(group.size))").foregroundStyle(.secondary).monospacedDigit()
            }
            ForEach(group.files) { row($0, in: group) }
        }
        .card()
    }

    private func row(_ file: DuplicateFile, in group: DuplicateGroup) -> some View {
        let isChosen = model.chosen.contains(file.path)
        let isLast = !model.canChoose(file, in: group)
        return HStack(spacing: 8) {
            Toggle("Select \((file.path as NSString).lastPathComponent)", isOn: Binding(
                get: { isChosen }, set: { model.setChosen(file, in: group, $0) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(isLast || model.isRemoving)
            .help(isLast ? "One copy always stays" : "")
            Text((file.path as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1)
                .truncationMode(.middle)
                .strikethrough(isChosen)
                .foregroundStyle(isChosen ? .secondary : .primary)
            Spacer(minLength: 12)
            Text(isLast ? "stays" : file.created.formatted(date: .abbreviated, time: .omitted))
                .font(.caption)
                .foregroundStyle(isLast ? Color.green : Color.secondary)
        }
        .font(.callout)
        .padding(.leading, 2)
        .contentShape(Rectangle())
        .help(file.path)
        .contextMenu { FinderButton(path: file.path) }
    }
}

// MARK: - Projects

@MainActor
struct ProjectsPage: View {
    @Bindable private var model = ProjectsModel.shared
    /// Set in Settings › Storage.
    @AppStorage(PrefKey.projectDays) private var projectDays = 90

    var body: some View {
        let checked = model.checked
        VStack(spacing: 0) {
            Group {
                if model.state != .done {
                    SearchPrompt(
                        state: model.state, title: "Find what old projects can do without", symbol: "hammer",
                        explanation: "node_modules, vendor, Pods, Python environments and build folders come back with one "
                            + "command. Idlemark finds them in your home folder and skips anything kept in git.",
                        button: "Find Projects", start: { model.search() }, cancel: { model.cancel() })
                } else if model.projects.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing to clear", systemImage: "checkmark.circle")
                    } description: {
                        Text("No project has large folders that a tool can make again.")
                    } actions: {
                        Button("Search Again") { model.search() }
                    }
                } else {
                    list
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            TrashFooter(
                isBusy: model.isCleaning, notice: model.notice, count: checked.count,
                size: checked.reduce(0) { $0 + $1.size }, hint: "Tick the projects you aren't working on.",
                showsAction: model.state == .done && !model.projects.isEmpty, action: { model.confirmsCleaning = true })
        }
        .animation(Motion.snappy, value: model.state)
        .animation(Motion.snappy, value: model.notice)
        .alert(
            "Clear build folders of \(checked.count == 1 ? checked[0].name : "\(checked.count) projects")?",
            isPresented: $model.confirmsCleaning
        ) {
            Button("Move to Trash", role: .destructive) { model.clean() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your code stays. When you work on one of these again, the step shown under its name brings them back.")
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ListBar(refresh: { model.search() }, isBusy: model.isCleaning) {
                Text("Projects untouched for \(age) start ticked.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(model.projects) { row($0) }
                }
                .padding(8)
                .animation(Motion.smooth, value: model.projects.map(\.id))
            }
        }
    }

    private func row(_ project: CodeProject) -> some View {
        HStack(spacing: 10) {
            Toggle("Select \(project.name)", isOn: Binding(
                get: { model.isChecked(project) },
                set: { model.setChecked(project, $0) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(project.usedBy != nil || model.isCleaning)
            RowIcon(path: project.path, fallback: "folder", size: 26)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(project.name).lineLimit(1)
                    Text(names(project)).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
                }
                Text(caption(project)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            ShareBar(fraction: Double(project.size) / Double(max(1, model.projects.first?.size ?? 1)))
            Text(Format.disk(project.size)).fontWeight(.medium).monospacedDigit().frame(width: 70, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .help(project.folders.map(\.path).joined(separator: "\n"))
        .contextMenu {
            FinderButton(path: project.path)
        }
    }

    private var age: String {
        switch projectDays {
        case ..<60: "a month"
        case 365...: "a year"
        default: "\(projectDays / 30) months"
        }
    }

    private func names(_ project: CodeProject) -> String {
        var names: [String] = []
        for folder in project.folders {
            let name = (folder.path as NSString).lastPathComponent
            if !names.contains(name) { names.append(name) }
        }
        return names.joined(separator: ", ")
    }

    private func caption(_ project: CodeProject) -> String {
        if let program = project.usedBy { return "In use by \(program). Stop it to clear this." }
        let worked = project.lastWorkedOn.map { "Last worked on \($0.formatted(.relative(presentation: .named)))" }
        return [worked, "comes back with \(project.restore)"].compactMap { $0 }.joined(separator: " · ")
    }
}
