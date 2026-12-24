import AppKit
import IdlemarkCore
import SwiftUI

/// Everything one app would take with it, with a tick for each part.
@MainActor
struct UninstallView: View {
    let app: InstalledApp
    @Environment(\.dismiss) private var dismiss

    private var model: AppsModel { .shared }
    private var isBusy: Bool { model.phase == .quitting || model.phase == .moving }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    appRow
                    if model.isLooking {
                        ProgressView("Looking for its files…").frame(maxWidth: .infinity).padding(24)
                    } else {
                        ForEach(model.files) { row($0) }
                        notes
                    }
                }
                .padding(12)
            }
            Divider()
            footer
        }
        .frame(width: 560, height: 600)
        .interactiveDismissDisabled(isBusy)
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 6) {
            RowIcon(path: app.path, fallback: "app.dashed", size: 64)
            Text("Uninstall \(app.name)").font(.title2.weight(.semibold))
            RollingText("\(Format.disk(model.uninstallSize)) goes to the Trash").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
    }

    // MARK: - List

    private var appRow: some View {
        line(title: "The app", detail: app.path, icon: app.path, size: app.size) {
            Toggle("The app", isOn: .constant(true)).toggleStyle(.checkbox).labelsHidden().disabled(true)
        }
    }

    private func row(_ file: LeftoverFile) -> some View {
        line(
            title: file.place.title,
            detail: (file.path as NSString).abbreviatingWithTildeInPath + (file.isMatchedByName ? " · found by name" : ""),
            icon: nil, size: file.size
        ) {
            Toggle("Select \(file.place.title)", isOn: Binding(
                get: { model.isChecked(file) },
                set: { value in withAnimation(Motion.snappy) { model.setChecked(file, value) } }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(isBusy)
        }
        .help(file.path)
        .contextMenu { FinderButton(path: file.path) }
    }

    private func line<Check: View>(
        title: String, detail: String, icon: String?, size: UInt64, @ViewBuilder check: () -> Check
    ) -> some View {
        HStack(spacing: 10) {
            check()
            RowIcon(path: icon, fallback: "folder", size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 12)
            Text(Format.disk(size)).fontWeight(.medium).monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    // MARK: - Notes

    @ViewBuilder
    private var notes: some View {
        if model.files.contains(where: { $0.place.holdsAppData && model.isChecked($0) }) {
            note("externaldrive", "App data can include things you made, such as databases or projects. "
                + "Untick it to keep it.")
        }
        if app.isFromApple {
            note("apple.logo", "Apple's apps share files with macOS, so only the app itself is moved.")
        }
        if app.bundleID?.lowercased().hasPrefix("com.adobe.") ?? false {
            note("exclamationmark.triangle", "Adobe's apps share parts with each other. Its own uninstaller does a cleaner job.")
        }
        if let name = app.homebrewName {
            let command = "brew uninstall --cask \(name)"
            note("terminal", "Homebrew installed this and will still list it. You can uninstall it there instead.",
                 action: "Copy Command") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            }
            .help(command)
        }
        if !model.systemFiles.isEmpty {
            note("lock", "It also put files in the Mac's shared Library. Removing those needs an administrator, "
                + "so Idlemark leaves that to you.", action: "Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting(model.systemFiles.map { URL(fileURLWithPath: $0) })
            }
        }
    }

    private func note(
        _ symbol: String, _ text: String, action: String? = nil, perform: @escaping () -> Void = {}
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let action { Button(action, action: perform).controlSize(.small) }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if case .failed(let reason) = model.phase {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                    Text(reason).fixedSize(horizontal: false, vertical: true)
                }
                if reason.contains("App Management") {
                    HStack {
                        Button("Open App Management…") { model.openAppManagement() }
                        FinderButton(path: app.path)
                    }
                    .controlSize(.small)
                }
            }
            HStack(spacing: 12) {
                switch model.phase {
                case .quitting:
                    ProgressView().controlSize(.small)
                    Text("Waiting for \(app.name) to quit…").foregroundStyle(.secondary)
                case .moving:
                    ProgressView().controlSize(.small)
                    Text("Moving to the Trash…").foregroundStyle(.secondary)
                default:
                    Text("You can put it back until you empty the Trash.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(isBusy)
                Button("Move to Trash") { model.uninstall() }
                    .buttonStyle(.borderedProminent)
                    .disabled(isBusy || model.isLooking)
            }
        }
        .padding(16)
    }
}
