import IdlemarkCore
import ServiceManagement
import SwiftUI
import UserNotifications

/// One page, grouped by what each setting affects.
@MainActor
struct SettingsView: View {
    @AppStorage(PrefKey.showMenuBar) private var showMenuBar = true
    @AppStorage(PrefKey.menuBarStyle) private var menuBarStyle = MenuBarStyle.percent
    @AppStorage(PrefKey.refreshSeconds) private var refreshSeconds = 3
    @AppStorage(PrefKey.idleMinutes) private var idleMinutes = 30
    @AppStorage(PrefKey.minimumMegabytes) private var minimumMegabytes = 100
    @AppStorage(PrefKey.pressureAlerts) private var pressureAlerts = false

    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var neverSuggest = Prefs.neverSuggest
    @State private var problem: String?

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: { setOpensAtLogin($0) }))
                Picker("Update the list", selection: $refreshSeconds) {
                    Text("Every 2 seconds").tag(2)
                    Text("Every 3 seconds").tag(3)
                    Text("Every 5 seconds").tag(5)
                    Text("Every 10 seconds").tag(10)
                }
            }

            Section("Menu bar") {
                Toggle("Show in menu bar", isOn: $showMenuBar)
                Picker("Display", selection: $menuBarStyle) {
                    ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) }
                }
                .disabled(!showMenuBar)
                .onChange(of: menuBarStyle) { Monitor.shared.updateMenuBar() }
                Toggle("Notify me when memory runs low", isOn: Binding(get: { pressureAlerts }, set: { setAlerts($0) }))
            }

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
        .frame(width: 480, height: 560)
        .onAppear {
            neverSuggest = Prefs.neverSuggest
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
        .alert("That didn't work", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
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
