import Foundation
import IdlemarkCore

enum PrefKey {
    static let showMenuBar = "showMenuBar"
    static let menuBarStyle = "menuBarStyle"
    static let refreshSeconds = "refreshSeconds"
    static let idleMinutes = "idleMinutes"
    static let minimumMegabytes = "minimumMegabytes"
    static let neverSuggest = "neverSuggest"
    static let pressureAlerts = "pressureAlerts"
}

enum MenuBarStyle: String, CaseIterable, Identifiable {
    case icon, percent, amount
    var id: String { rawValue }
    var title: String {
        switch self {
        case .icon: "Icon only"
        case .percent: "Memory used, %"
        case .amount: "Memory used, GB"
        }
    }
}

enum Prefs {
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            PrefKey.showMenuBar: true,
            PrefKey.menuBarStyle: MenuBarStyle.percent.rawValue,
            PrefKey.refreshSeconds: 3,
            PrefKey.idleMinutes: 30,
            PrefKey.minimumMegabytes: 100,
            PrefKey.pressureAlerts: false,
        ])
    }

    static var showMenuBar: Bool { UserDefaults.standard.bool(forKey: PrefKey.showMenuBar) }
    static var pressureAlerts: Bool { UserDefaults.standard.bool(forKey: PrefKey.pressureAlerts) }
    static var refreshSeconds: Int { max(1, UserDefaults.standard.integer(forKey: PrefKey.refreshSeconds)) }
    static var idleMinutes: Int { max(1, UserDefaults.standard.integer(forKey: PrefKey.idleMinutes)) }
    static var menuBarStyle: MenuBarStyle {
        UserDefaults.standard.string(forKey: PrefKey.menuBarStyle).flatMap { MenuBarStyle(rawValue: $0) } ?? .percent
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
