import Foundation

/// Folds hundreds of processes into the apps they belong to.
public enum Grouping {
    public static func group(_ samples: [ProcessSample], apps: [RunningApp]) -> [ProcessGroup] {
        let sampleByPID = Dictionary(samples.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let appByPID = Dictionary(apps.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })

        // Bundle path → pid, preferring the app with a Dock icon if several run from one bundle.
        var pidByBundle: [String: Int32] = [:]
        for app in apps {
            guard let path = app.bundlePath else { continue }
            if pidByBundle[path] == nil || app.hasDockIcon { pidByBundle[path] = app.pid }
        }

        func owner(of sample: ProcessSample) -> Int32 {
            // 1. An app with a Dock icon always stands on its own, even when launched from a terminal.
            if let app = appByPID[sample.pid], app.hasDockIcon { return sample.pid }
            // 2. The app macOS holds responsible.
            if sample.responsiblePID != sample.pid, appByPID[sample.responsiblePID] != nil {
                return sample.responsiblePID
            }
            // 3. The app whose bundle contains this executable.
            if let bundle = outermostBundle(in: sample.path), let pid = pidByBundle[bundle] { return pid }
            // 4. A menu bar app.
            if appByPID[sample.pid] != nil { return sample.pid }
            // 5. The app that started it, directly or through a shell. Failing that, the first
            //    of the user's own programs in the chain, so `npm exec` and the server it runs stay together.
            var ancestor = sample.parentPID
            var topmost = sample.pid
            var visited: Set<Int32> = [sample.pid]
            while ancestor > 1, visited.insert(ancestor).inserted, let parent = sampleByPID[ancestor] {
                if appByPID[ancestor] != nil { return ancestor }
                if parent.isOwn, !parent.path.isEmpty, !isSystemPath(parent.path) { topmost = ancestor }
                ancestor = parent.parentPID
            }
            if topmost != sample.pid { return topmost }
            // 6. A background process that another background process is responsible for.
            if sample.responsiblePID > 1, sampleByPID[sample.responsiblePID] != nil { return sample.responsiblePID }
            return sample.pid
        }

        var members: [Int32: [ProcessSample]] = [:]
        for sample in samples {
            let direct = owner(of: sample)
            // A responsible process can itself belong to an app, so follow it one more step.
            let root = direct == sample.pid ? direct : sampleByPID[direct].map { owner(of: $0) } ?? direct
            members[root, default: []].append(sample)
        }

        let groups = members.map { pid, processes -> ProcessGroup in
            let main = sampleByPID[pid] ?? processes[0]
            let app = appByPID[pid]
            return ProcessGroup(
                id: main.id,
                name: app?.name ?? name(of: main, in: processes),
                kind: kind(of: main, app: app),
                mainPID: main.pid,
                bundleID: app?.bundleID,
                bundlePath: app?.bundlePath ?? outermostBundle(in: main.path),
                processes: processes
            )
        }
        return mergingRepeats(in: groups)
    }

    /// Ten copies of the same helper script become one row. Programs without a script are left alone:
    /// two databases or two terminal sessions can share an executable and still be different things.
    static func mergingRepeats(in groups: [ProcessGroup]) -> [ProcessGroup] {
        var result: [ProcessGroup] = []
        var repeats: [String: [ProcessGroup]] = [:]
        for group in groups {
            if group.kind == .background, group.bundlePath == nil, group.bundleID == nil,
               let root = group.roots.first, !root.script.isEmpty {
                repeats[root.path + " " + root.script, default: []].append(group)
            } else {
                result.append(group)
            }
        }
        for (key, copies) in repeats {
            let ordered = copies.sorted { $0.mainPID < $1.mainPID }
            guard ordered.count > 1 else {
                result += ordered
                continue
            }
            result.append(ProcessGroup(
                id: "repeat " + key, name: ordered[0].name, kind: .background, mainPID: ordered[0].mainPID,
                processes: ordered.flatMap(\.processes), roots: ordered.flatMap(\.roots)
            ))
        }
        return result
    }

    /// A server started by a shell script is better known by the server's name than as "bash".
    static func name(of main: ProcessSample, in processes: [ProcessSample]) -> String {
        guard ProcessGroup.shellNames.contains(main.name) else { return main.name }
        let others = processes.filter { !ProcessGroup.shellNames.contains($0.name) }
        return others.max { $0.memory < $1.memory }?.name ?? main.name
    }

    static func kind(of main: ProcessSample, app: RunningApp?) -> GroupKind {
        guard main.isOwn else { return .system }
        if let app, app.hasDockIcon { return .app }
        // With no readable path we can't tell what it is, so treat it as part of macOS.
        return main.path.isEmpty || isSystemPath(main.path) ? .system : .background
    }

    static let systemPrefixes = [
        "/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/", "/usr/lib/",
    ]

    public static func isSystemPath(_ path: String) -> Bool {
        systemPrefixes.contains { path.hasPrefix($0) }
    }

    /// `/Applications/A.app/Contents/Frameworks/B.app/Contents/MacOS/B` → `/Applications/A.app`
    public static func outermostBundle(in path: String) -> String? {
        if let range = path.range(of: ".app/") {
            return String(path[..<range.lowerBound]) + ".app"
        }
        return path.hasSuffix(".app") ? path : nil
    }
}
