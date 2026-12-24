import AppKit
import IdlemarkCore
import ServiceManagement
import SwiftUI
import UserNotifications

// MARK: - General

@MainActor
struct GeneralSettings: View {
    @AppStorage(PrefKey.appearance) private var appearance = AppearanceChoice.system
    @AppStorage(PrefKey.refreshSeconds) private var refreshSeconds = 3
    @AppStorage(PrefKey.hiddenRefreshSeconds) private var hiddenRefreshSeconds = 30
    @AppStorage(PrefKey.globalShortcut) private var globalShortcut = false
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        SettingsPageView(page: .general, subtitle: "How Idlemark starts, looks and keeps up to date.") {
            SettingsCard(title: "Startup") {
                SettingsRow(
                    symbol: "power", tint: Color(red: 0.2, green: 0.6, blue: 0.35), title: "Open at login",
                    detail: "Idlemark starts quietly in the menu bar."
                ) {
                    Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: { setOpensAtLogin($0) }))
                        .settingsSwitch()
                }
            }

            SettingsCard(title: "Appearance") {
                SettingsRow(symbol: "circle.lefthalf.filled", tint: Color(red: 0.35, green: 0.35, blue: 0.7),
                            title: "Theme") {
                    ChoiceChips(
                        selection: $appearance,
                        options: AppearanceChoice.allCases.map { ($0, $0.shortTitle) },
                        symbols: [.system: "laptopcomputer", .light: "sun.max", .dark: "moon"])
                }
            }
            .onChange(of: appearance) { _, choice in choice.apply() }

            SettingsCard(title: "Shortcuts") {
                SettingsRow(symbol: "bolt.fill", tint: Palette.apps, title: "Free Up Memory",
                            detail: "In Idlemark, or from its menu.") {
                    KeyCaps(text: "⇧⌘F", spoken: "Shift Command F")
                }
                RowDivider()
                SettingsRow(
                    symbol: "globe", tint: Color(red: 0.0, green: 0.55, blue: 0.75), title: "Free Up from any app",
                    detail: "\(GlobalShortcut.display) works even when Idlemark isn't in front, and takes those keys from other apps."
                ) {
                    Toggle("Free Up from any app", isOn: $globalShortcut).settingsSwitch()
                }
            }
            .onChange(of: globalShortcut) { GlobalShortcut.update() }

            SettingsCard(
                title: "Updates",
                footer: "Slower checks while Idlemark is out of sight use almost no CPU. The menu bar figures have their own timing, under Menu Bar."
            ) {
                SettingsRow(symbol: "arrow.clockwise", tint: Color(red: 0.0, green: 0.62, blue: 0.53),
                            title: "Refresh the list every") {
                    Picker("Refresh the list every", selection: $refreshSeconds) {
                        Text("2 seconds").tag(2)
                        Text("3 seconds").tag(3)
                        Text("5 seconds").tag(5)
                        Text("10 seconds").tag(10)
                    }
                    .settingsMenu()
                }
                RowDivider()
                SettingsRow(symbol: "eye.slash", tint: Color(white: 0.45), title: "When no window is showing") {
                    Picker("When no window is showing", selection: $hiddenRefreshSeconds) {
                        Text("Every 30 seconds").tag(30)
                        Text("Every minute").tag(60)
                        Text("Every 5 minutes").tag(300)
                    }
                    .settingsMenu()
                }
            }
        }
        .onAppear { opensAtLogin = SMAppService.mainApp.status == .enabled }
        .modifier(ProblemAlert(problem: $problem))
    }

    private func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            problem = "macOS couldn't change the login item: \(error.localizedDescription)"
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
        if on, SMAppService.mainApp.status == .requiresApproval {
            problem = "Allow Idlemark in System Settings › General › Login Items."
        }
    }
}

extension AppearanceChoice {
    /// For the pill buttons in Settings.
    var shortTitle: String {
        switch self {
        case .system: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// A keyboard shortcut drawn like keys.
struct KeyCaps: View {
    let text: String
    var spoken: String?

    var body: some View {
        Text(text)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.track))
            .accessibilityLabel(spoken ?? text)
    }
}

// MARK: - Memory

@MainActor
struct MemorySettings: View {
    @AppStorage(PrefKey.idleMinutes) private var idleMinutes = 30
    @AppStorage(PrefKey.minimumMegabytes) private var minimumMegabytes = 100
    @State private var neverSuggest = Prefs.neverSuggest

    var body: some View {
        SettingsPageView(page: .memory, subtitle: "When an app counts as idle, and which apps are never suggested.") {
            SettingsCard(
                title: "Idle apps",
                footer: "Apps that are playing sound, in a call, downloading or computing never count as idle."
            ) {
                SettingsRow(symbol: "moon.zzz.fill", tint: Color(red: 0.35, green: 0.35, blue: 0.7),
                            title: "Call an app idle after", detail: "Time since you last used it.") {
                    Picker("Call an app idle after", selection: $idleMinutes) {
                        Text("5 minutes").tag(5)
                        Text("15 minutes").tag(15)
                        Text("30 minutes").tag(30)
                        Text("1 hour").tag(60)
                        Text("2 hours").tag(120)
                    }
                    .settingsMenu()
                }
                RowDivider()
                SettingsRow(symbol: "scalemass.fill", tint: Color(red: 0.69, green: 0.48, blue: 0.17),
                            title: "Ignore apps smaller than", detail: "Small apps give back too little to matter.") {
                    Picker("Ignore apps smaller than", selection: $minimumMegabytes) {
                        Text("50 MB").tag(50)
                        Text("100 MB").tag(100)
                        Text("250 MB").tag(250)
                        Text("500 MB").tag(500)
                    }
                    .settingsMenu()
                }
            }

            SettingsCard(title: "Never suggest quitting") {
                if neverSuggest.isEmpty {
                    SettingsRow(
                        symbol: "hand.raised.fill", tint: Color(red: 0.90, green: 0.28, blue: 0.30), title: "No apps yet",
                        detail: "Right-click an app in the list and choose Never Suggest Quitting.")
                }
                ForEach(entries) { entry in
                    if entry.id != entries.first?.id { RowDivider() }
                    HStack(spacing: 12) {
                        RowIcon(path: Self.appPath(entry.id), fallback: "terminal", size: 26)
                        Text(entry.name)
                        Spacer()
                        Button("Remove") {
                            Monitor.shared.allowSuggesting(key: entry.id)
                            withAnimation(Motion.snappy) { neverSuggest = Prefs.neverSuggest }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
        .onAppear { neverSuggest = Prefs.neverSuggest }
    }

    private struct Entry: Identifiable {
        /// The rule key: a bundle identifier, or a program's path.
        let id: String
        let name: String
    }

    private var entries: [Entry] {
        neverSuggest.map { Entry(id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Rules for apps are keyed by bundle identifier; others by their program's path.
    private static func appPath(_ key: String) -> String? {
        if key.hasPrefix("/") { return key.components(separatedBy: " ").first }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: key)?.path
    }
}

// MARK: - Storage

@MainActor
struct StorageSettings: View {
    @AppStorage(PrefKey.largeFileMegabytes) private var largeFileMegabytes = 100
    @AppStorage(PrefKey.duplicateMegabytes) private var duplicateMegabytes = 1
    @AppStorage(PrefKey.projectDays) private var projectDays = 90

    var body: some View {
        SettingsPageView(page: .storage, subtitle: "What the Storage tab lists, and how Clean Up treats your files.") {
            SettingsCard(title: "Lists") {
                SettingsRow(symbol: "doc.fill", tint: Color(red: 0.0, green: 0.55, blue: 0.75),
                            title: "List files bigger than", detail: "In your home folder.") {
                    Picker("List files bigger than", selection: $largeFileMegabytes) {
                        Text("100 MB").tag(100)
                        Text("250 MB").tag(250)
                        Text("500 MB").tag(500)
                        Text("1 GB").tag(1024)
                    }
                    .settingsMenu()
                }
                RowDivider()
                SettingsRow(symbol: "doc.on.doc.fill", tint: Color(red: 0.56, green: 0.36, blue: 0.84),
                            title: "Compare files bigger than", detail: "When looking for duplicates.") {
                    Picker("Compare files bigger than", selection: $duplicateMegabytes) {
                        Text("1 MB").tag(1)
                        Text("10 MB").tag(10)
                        Text("50 MB").tag(50)
                    }
                    .settingsMenu()
                }
                RowDivider()
                SettingsRow(symbol: "hammer.fill", tint: Color(red: 0.91, green: 0.40, blue: 0.14),
                            title: "Call a project old after", detail: "Then its build folders start ticked.") {
                    Picker("Call a project old after", selection: $projectDays) {
                        Text("1 month").tag(30)
                        Text("3 months").tag(90)
                        Text("6 months").tag(180)
                        Text("1 year").tag(365)
                    }
                    .settingsMenu()
                }
            }

            SettingsCard(title: "How Clean Up works") {
                SettingsRow(symbol: "checkmark.shield.fill", tint: Color(red: 0.2, green: 0.6, blue: 0.35),
                            title: "Only what apps can make again",
                            detail: "Caches, logs and leftover installers. Never your documents.")
                RowDivider()
                SettingsRow(symbol: "lock.fill", tint: Color(red: 0.69, green: 0.48, blue: 0.17),
                            title: "Skips anything in use",
                            detail: "Items an open app is using are left alone until it quits.")
                RowDivider()
                SettingsRow(symbol: "trash.fill", tint: Color(white: 0.45), title: "Everything else goes to the Trash",
                            detail: "Only caches, logs, history and cookies are deleted right away. Apps, leftovers, duplicates, build folders and installers can be put back.")
            }
        }
    }
}

// MARK: - Notifications

@MainActor
struct NotificationSettings: View {
    @AppStorage(PrefKey.pressureAlerts) private var pressureAlerts = false
    @State private var problem: String?

    var body: some View {
        SettingsPageView(page: .notifications, subtitle: "When Idlemark should get your attention.") {
            SettingsCard(footer: "macOS asks for permission the first time you switch this on.") {
                SettingsRow(
                    symbol: "memorychip.fill", tint: Color(red: 0.91, green: 0.40, blue: 0.14),
                    title: "When memory runs low",
                    detail: "Only while no Idlemark window is showing, and at most every 15 minutes."
                ) {
                    Toggle("When memory runs low", isOn: Binding(get: { pressureAlerts }, set: { setAlerts($0) }))
                        .settingsSwitch()
                }
            }
        }
        .modifier(ProblemAlert(problem: $problem))
    }

    private func setAlerts(_ on: Bool) {
        guard on else { pressureAlerts = false; return }
        Task {
            let granted = (try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound])) ?? false
            pressureAlerts = granted
            if !granted { problem = "Allow notifications for Idlemark in System Settings › Notifications." }
        }
    }
}

// MARK: - About

@MainActor
struct AboutSettings: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        SettingsPageView(page: .about, subtitle: "Free and open source.") {
            HStack(spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 88, height: 88)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Idlemark").font(.title.weight(.semibold))
                    Text(version).foregroundStyle(.secondary).textSelection(.enabled)
                    Text("Memory, storage and apps: see what's using your Mac, and get it back.")
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .settingsPanel()

            SettingsCard(title: "Links", footer: "Idlemark is released under the MIT License.") {
                linkRow("Website", detail: "satheez.dev/apps", symbol: "globe", tint: Palette.apps,
                        url: "https://satheez.dev/apps/")
                RowDivider()
                linkRow("What's new", detail: "Release notes for every version", symbol: "sparkles",
                        tint: Color(red: 0.56, green: 0.36, blue: 0.84),
                        url: "https://github.com/satheez/idlemark/releases")
                RowDivider()
                linkRow("Source code", detail: "github.com/satheez/idlemark",
                        symbol: "chevron.left.forwardslash.chevron.right", tint: Color(white: 0.35),
                        url: "https://github.com/satheez/idlemark")
                RowDivider()
                linkRow("Report a problem", detail: "Open an issue on GitHub", symbol: "exclamationmark.bubble.fill",
                        tint: Color(red: 0.90, green: 0.28, blue: 0.30),
                        url: "https://github.com/satheez/idlemark/issues")
            }
        }
    }

    private func linkRow(_ title: String, detail: String, symbol: String, tint: Color, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            SettingsRow(symbol: symbol, tint: tint, title: title, detail: detail) {
                Image(systemName: "arrow.up.right").foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
}
