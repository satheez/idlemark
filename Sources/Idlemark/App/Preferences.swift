import AppKit
import IdlemarkCore

enum PrefKey {
    static let showMenuBar = "showMenuBar"
    /// Idlemark 1.0's single menu bar choice. Read once, to carry it over.
    static let legacyMenuBarStyle = "menuBarStyle"
    static let menuBarLayout = "menuBarLayout"
    static let refreshSeconds = "refreshSeconds"
    static let hiddenRefreshSeconds = "hiddenRefreshSeconds"
    static let idleMinutes = "idleMinutes"
    static let minimumMegabytes = "minimumMegabytes"
    static let neverSuggest = "neverSuggest"
    static let pressureAlerts = "pressureAlerts"
    static let appearance = "appearance"
    static let globalShortcut = "globalShortcut"
    static let largeFileMegabytes = "largeFileMegabytes"
    static let duplicateMegabytes = "duplicateMegabytes"
    static let projectDays = "projectDays"
}

enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Match system"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    @MainActor
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

enum Prefs {
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            PrefKey.showMenuBar: true,
            PrefKey.refreshSeconds: 3,
            PrefKey.hiddenRefreshSeconds: 30,
            PrefKey.idleMinutes: 30,
            PrefKey.minimumMegabytes: 100,
            PrefKey.pressureAlerts: false,
            PrefKey.appearance: AppearanceChoice.system.rawValue,
            PrefKey.globalShortcut: false,
            PrefKey.largeFileMegabytes: 100,
            PrefKey.duplicateMegabytes: 1,
            PrefKey.projectDays: 90,
        ])
    }

    static var showMenuBar: Bool { UserDefaults.standard.bool(forKey: PrefKey.showMenuBar) }
    static var pressureAlerts: Bool { UserDefaults.standard.bool(forKey: PrefKey.pressureAlerts) }
    static var refreshSeconds: Int { max(1, UserDefaults.standard.integer(forKey: PrefKey.refreshSeconds)) }
    static var hiddenRefreshSeconds: Int { max(10, UserDefaults.standard.integer(forKey: PrefKey.hiddenRefreshSeconds)) }
    static var idleMinutes: Int { max(1, UserDefaults.standard.integer(forKey: PrefKey.idleMinutes)) }
    static var duplicateMegabytes: Int { max(1, UserDefaults.standard.integer(forKey: PrefKey.duplicateMegabytes)) }
    static var projectDays: Int { max(7, UserDefaults.standard.integer(forKey: PrefKey.projectDays)) }
    static var globalShortcut: Bool { UserDefaults.standard.bool(forKey: PrefKey.globalShortcut) }

    static var appearance: AppearanceChoice {
        UserDefaults.standard.string(forKey: PrefKey.appearance).flatMap(AppearanceChoice.init) ?? .system
    }

    static var menuBarLayout: MenuBarLayout {
        get {
            if let layout = MenuBarLayout.decode(UserDefaults.standard.data(forKey: PrefKey.menuBarLayout)) {
                return layout
            }
            return MenuBarLayout.migrating(legacyStyle: UserDefaults.standard.string(forKey: PrefKey.legacyMenuBarStyle))
        }
        set { UserDefaults.standard.set(newValue.encoded(), forKey: PrefKey.menuBarLayout) }
    }

    /// Rule key → name shown in Settings.
    static var neverSuggest: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: PrefKey.neverSuggest) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: PrefKey.neverSuggest) }
    }

    /// Finder always runs, and Idlemark shouldn't suggest itself.
    static let untouchable: Set<String> = [
        "com.apple.finder", Bundle.main.bundleIdentifier ?? "dev.satheez.idlemark",
    ]

    static var idlePolicy: IdlePolicy {
        IdlePolicy(
            idleAfter: TimeInterval(idleMinutes * 60),
            minimumMemory: UInt64(max(0, UserDefaults.standard.integer(forKey: PrefKey.minimumMegabytes))) << 20,
            protectedKeys: untouchable.union(neverSuggest.keys)
        )
    }
}
