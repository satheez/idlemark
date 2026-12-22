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
        Form {
            Section("Startup") {
                Toggle(isOn: Binding(get: { opensAtLogin }, set: { setOpensAtLogin($0) })) {
                    Text("Open at login")
                    Text("Idlemark starts quietly in the menu bar.")
                }
            }

            Section("Look") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: appearance) { _, choice in choice.apply() }
            }

            Section {
                LabeledContent("Free Up Memory") { KeyCaps(text: "⇧⌘F") }
                Toggle(isOn: $globalShortcut) {
                    Text("Free Up from any app with \(GlobalShortcut.display)")
                    Text("Works even when Idlemark isn't in front.")
                }
                .onChange(of: globalShortcut) { GlobalShortcut.update() }
            } header: {
                Text("Shortcuts")
            }

            Section {
                Picker("Refresh the list every", selection: $refreshSeconds) {
                    Text("2 seconds").tag(2)
                    Text("3 seconds").tag(3)
                    Text("5 seconds").tag(5)
                    Text("10 seconds").tag(10)
                }
                Picker("When no window is showing", selection: $hiddenRefreshSeconds) {
                    Text("Every 30 seconds").tag(30)
                    Text("Every minute").tag(60)
                    Text("Every 5 minutes").tag(300)
                }
            } header: {
                Text("Updates")
            } footer: {
                Text("Slower checks while Idlemark is out of sight use almost no CPU. The menu bar has its own timing.")
            }
        }
        .formStyle(.grouped)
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

/// A keyboard shortcut drawn like keys.
struct KeyCaps: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.track))
    }
}

// MARK: - Memory

@MainActor
struct MemorySettings: View {
    @AppStorage(PrefKey.idleMinutes) private var idleMinutes = 30
    @AppStorage(PrefKey.minimumMegabytes) private var minimumMegabytes = 100
    @State private var neverSuggest = Prefs.neverSuggest

    var body: some View {
        Form {
            Section {
                Picker("Call an app idle after", selection: $idleMinutes) {
                    Text("5 minutes").tag(5)
                    Text("15 minutes").tag(15)
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                    Text("2 hours").tag(120)
                }
                Picker("Ignore apps smaller than", selection: $minimumMegabytes) {
                    Text("50 MB").tag(50)
                    Text("100 MB").tag(100)
                    Text("250 MB").tag(250)
                    Text("500 MB").tag(500)
                }
            } header: {
                Text("Idle apps")
            } footer: {
                Text("Apps that are playing, in a call, downloading or computing don't count as idle.")
            }

            Section("Never suggest quitting") {
                if neverSuggest.isEmpty {
                    Text("Right-click an app in the list to add it here.").foregroundStyle(.secondary)
                }
                ForEach(neverSuggest.sorted { $0.value < $1.value }, id: \.key) { key, name in
                    LabeledContent(name) {
                        Button("Remove") {
                            Monitor.shared.allowSuggesting(key: key)
                            neverSuggest = Prefs.neverSuggest
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { neverSuggest = Prefs.neverSuggest }
    }
}

// MARK: - Storage

@MainActor
struct StorageSettings: View {
    @AppStorage(PrefKey.largeFileMegabytes) private var largeFileMegabytes = 100

    var body: some View {
        Form {
            Section {
                Picker("List files bigger than", selection: $largeFileMegabytes) {
                    Text("100 MB").tag(100)
                    Text("250 MB").tag(250)
                    Text("500 MB").tag(500)
                    Text("1 GB").tag(1024)
                }
            } header: {
                Text("Large Files")
            }

            Section("Clean Up") {
                Label("Offers only caches and files that apps can make again.", systemImage: "checkmark.shield")
                Label("Skips anything an open app is using.", systemImage: "lock")
                Label("Empties caches in place and moves everything else to the Trash.", systemImage: "trash")
            }
            .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

// MARK: - Notifications

@MainActor
struct NotificationSettings: View {
    @AppStorage(PrefKey.pressureAlerts) private var pressureAlerts = false
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { pressureAlerts }, set: { setAlerts($0) })) {
                    Text("When memory runs low")
                    Text("Only while no Idlemark window is showing, and at most every 15 minutes.")
                }
            } header: {
                Text("Tell me")
            }
        }
        .formStyle(.grouped)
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
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text("Idlemark").font(.title.weight(.semibold))
            Text(version).foregroundStyle(.secondary)
            Text("See what's using your Mac's memory and storage, and get it back.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            HStack(spacing: 16) {
                Link("Website", destination: URL(string: "https://satheez.dev/apps/")!)
                Link("Source code", destination: URL(string: "https://github.com/satheez/idlemark")!)
                Link("Report a problem", destination: URL(string: "https://github.com/satheez/idlemark/issues")!)
            }
            .padding(.top, 8)
            Text("Free and open source under the MIT License.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 8)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
