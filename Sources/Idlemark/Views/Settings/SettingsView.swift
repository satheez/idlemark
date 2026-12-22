import AppKit
import IdlemarkCore
import Observation
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, menuBar, memory, storage, notifications, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .menuBar: "Menu Bar"
        case .memory: "Memory"
        case .storage: "Storage"
        case .notifications: "Notifications"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .menuBar: "menubar.rectangle"
        case .memory: "memorychip.fill"
        case .storage: "internaldrive.fill"
        case .notifications: "bell.badge.fill"
        case .about: "info.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general, .about: Color(white: 0.45)
        case .menuBar: Color(red: 0.18, green: 0.48, blue: 0.90)
        case .memory: Color(red: 0.91, green: 0.40, blue: 0.14)
        case .storage: Color(red: 0.0, green: 0.62, blue: 0.53)
        case .notifications: Color(red: 0.90, green: 0.28, blue: 0.30)
        }
    }
}

@Observable
@MainActor
final class SettingsState {
    static let shared = SettingsState()
    var page = SettingsPage.general
    private init() {}
}

/// Settings, one page per topic, chosen in the sidebar.
@MainActor
struct SettingsView: View {
    @Bindable private var state = SettingsState.shared

    var body: some View {
        HStack(spacing: 0) {
            List(SettingsPage.allCases, selection: Binding(
                get: { state.page },
                set: { if let page = $0 { state.page = page } }
            )) { page in
                Label {
                    Text(page.title)
                } icon: {
                    SettingsIcon(symbol: page.symbol, tint: page.tint)
                }
                .tag(page)
            }
            .listStyle(.sidebar)
            .frame(width: 200)
            Divider()
            Group {
                switch state.page {
                case .general: GeneralSettings()
                case .menuBar: MenuBarSettings()
                case .memory: MemorySettings()
                case .storage: StorageSettings()
                case .notifications: NotificationSettings()
                case .about: AboutSettings()
                }
            }
            // Never wider than the space beside the sidebar, so a wide page can't push the sidebar aside.
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .navigationTitle(state.page.title)
        .frame(width: 980, height: 740)
        .background(VisibilityReporter(name: "settings"))
        .onAppear {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
        .onDisappear { WindowOpener.updateDockIcon(closing: "settings") }
    }
}

/// A white symbol on a small colored tile, like System Settings.
struct SettingsIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Shows a message when something macOS controls couldn't be changed.
struct ProblemAlert: ViewModifier {
    @Binding var problem: String?

    func body(content: Content) -> some View {
        content.alert("That didn't work", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
    }
}
