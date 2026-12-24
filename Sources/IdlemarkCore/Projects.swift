import Darwin
import Foundation

/// A folder inside a code project that a tool made and can make again.
public struct BuildFolder: Identifiable, Equatable, Sendable {
    public var path: String
    /// What brings it back.
    public var restore: String
    /// True if the project says exactly what was in it, so it comes back the same.
    public var isRepeatable: Bool
    public var size: UInt64

    public var id: String { path }

    public init(path: String, restore: String, isRepeatable: Bool = true, size: UInt64 = 0) {
        self.path = path
        self.restore = restore
        self.isRepeatable = isRepeatable
        self.size = size
    }
}

/// A code project with folders that could go until it's worked on again.
public struct CodeProject: Identifiable, Equatable, Sendable {
    public var path: String
    public var folders: [BuildFolder]
    public var lastWorkedOn: Date?
    /// A program running from inside the project, if any.
    public var usedBy: String?

    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }
    public var size: UInt64 { folders.reduce(0) { $0 + $1.size } }

    /// "npm install", or several joined with "and".
    public var restore: String {
        var steps: [String] = []
        for folder in folders where !steps.contains(folder.restore) { steps.append(folder.restore) }
        return steps.count > 2 ? steps.prefix(2).joined(separator: ", ") + " and more" : steps.joined(separator: " and ")
    }

    /// Ticked to begin with only if nobody has touched the project for a while and everything comes back the same.
    public func isSuggested(now: Date, after days: Int) -> Bool {
        guard usedBy == nil, let lastWorkedOn, folders.allSatisfy(\.isRepeatable) else { return false }
        return now.timeIntervalSince(lastWorkedOn) > Double(days) * 86_400
    }

    public init(path: String, folders: [BuildFolder], lastWorkedOn: Date? = nil, usedBy: String? = nil) {
        self.path = path
        self.folders = folders
        self.lastWorkedOn = lastWorkedOn
        self.usedBy = usedBy
    }
}

/// Recognises folders that package managers and build tools make. A name alone is never enough: the file that
/// describes what belongs in the folder has to be there too.
public enum ProjectRules {
    /// Folder names worth a closer look.
    static let names: Set<String> = [
        "node_modules", "vendor", ".venv", "venv", "target", "build", ".gradle", ".dart_tool", "Pods", ".build", ".next",
        ".nuxt", ".svelte-kit", ".angular", ".parcel-cache", ".turbo",
    ]

    /// What a folder is, or nil if it isn't clearly something a tool can make again.
    static func buildFolder(at path: String) -> BuildFolder? {
        let name = (path as NSString).lastPathComponent
        let parent = (path as NSString).deletingLastPathComponent
        guard names.contains(name), CleanupRules.isPlainFolder(path) else { return nil }
        func has(_ files: String...) -> Bool { files.contains { CleanupRules.isPlainFile(parent + "/" + $0) } }
        func holds(_ files: String...) -> Bool { files.contains { CleanupRules.isPlainFile(path + "/" + $0) } }

        switch name {
        case "node_modules":
            guard has("package.json") else { return nil }
            let isLocked = has("package-lock.json", "yarn.lock", "pnpm-lock.yaml", "bun.lock", "bun.lockb")
            let tool = has("pnpm-lock.yaml") ? "pnpm" : has("yarn.lock") ? "yarn" : has("bun.lock", "bun.lockb") ? "bun" : "npm"
            return BuildFolder(path: path, restore: tool + " install", isRepeatable: isLocked)
        case "vendor":
            guard has("composer.json"), holds("autoload.php") else { return nil }
            return BuildFolder(path: path, restore: "composer install", isRepeatable: has("composer.lock"))
        case ".venv", "venv":
            guard holds("pyvenv.cfg") else { return nil }
            return BuildFolder(
                path: path, restore: "a new Python environment",
                isRepeatable: has("requirements.txt", "uv.lock", "poetry.lock", "Pipfile.lock", "pdm.lock"))
        case "target":
            if has("Cargo.toml"), holds("CACHEDIR.TAG", ".rustc_info.json") {
                return BuildFolder(path: path, restore: "cargo build")
            }
            return has("pom.xml") ? BuildFolder(path: path, restore: "a Maven build") : nil
        case "build":
            if has("pubspec.yaml") { return BuildFolder(path: path, restore: "a Flutter build") }
            return has("build.gradle", "build.gradle.kts") ? BuildFolder(path: path, restore: "a Gradle build") : nil
        case ".gradle":
            return has("build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts")
                ? BuildFolder(path: path, restore: "a Gradle build") : nil
        case ".dart_tool":
            return has("pubspec.yaml") ? BuildFolder(path: path, restore: "flutter pub get") : nil
        case "Pods":
            return has("Podfile")
                ? BuildFolder(path: path, restore: "pod install", isRepeatable: has("Podfile.lock")) : nil
        case ".build":
            return has("Package.swift") ? BuildFolder(path: path, restore: "swift build") : nil
        default:
            return has("package.json") ? BuildFolder(path: path, restore: "the next build") : nil
        }
    }

    /// The top of the project: the closest folder above with a `.git`, or else the folder it's in.
    static func project(of folder: String, home: String) -> String {
        let parent = (folder as NSString).deletingLastPathComponent
        var current = parent
        while current.count > home.count, current.hasPrefix(home + "/") {
            if access(current + "/.git", F_OK) == 0 { return current }
            current = (current as NSString).deletingLastPathComponent
        }
        return parent
    }

    static func program(in project: String, processes: [ProcessSample]) -> String? {
        processes.first { $0.path.hasPrefix(project + "/") || $0.script.hasPrefix(project + "/") }?.name
    }
}

/// Looks for projects in the home folder.
public enum ProjectScanner {
    /// Without sizes. Returns nil if `isCancelled` turns true.
    public static func find(
        home: String, processes: [ProcessSample] = [], isCancelled: () -> Bool = { false },
        progress: (Int) -> Void = { _ in }
    ) -> [CodeProject]? {
        guard let rootCopy = strdup(home) else { return [] }
        defer { free(rootCopy) }
        var arguments: [UnsafeMutablePointer<CChar>?] = [rootCopy, nil]
        guard let stream = fts_open(&arguments, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return [] }
        defer { fts_close(stream) }

        var byProject: [String: [BuildFolder]] = [:]
        var entries = 0
        while let entry = fts_read(stream) {
            entries += 1
            if entries % 1024 == 0, isCancelled() { return nil }
            guard Int32(entry.pointee.fts_info) == FTS_D, entry.pointee.fts_level > 0,
                  let info = entry.pointee.fts_statp else { continue }
            let path = String(cString: entry.pointee.fts_path)
            let name = (path as NSString).lastPathComponent

            if ProjectRules.names.contains(name), let folder = ProjectRules.buildFolder(at: path) {
                byProject[ProjectRules.project(of: path, home: home), default: []].append(folder)
                progress(byProject.count)
                fts_set(stream, entry, FTS_SKIP)
                continue
            }
            let isOnlyInCloud = info.pointee.st_flags & UInt32(0x4000_0000) != 0
            let isLibrary = entry.pointee.fts_level == 1 && ["Library", "Applications"].contains(name)
            if isOnlyInCloud || isLibrary || name.hasPrefix(".") || name == "node_modules" || entry.pointee.fts_level > 12
                || FolderScanner.packages.contains((name as NSString).pathExtension.lowercased()) {
                fts_set(stream, entry, FTS_SKIP)
            }
        }

        return byProject.compactMap { path, folders in
            // A project may keep these in git on purpose. Then they're its own files, not leftovers.
            let index = GitIndex(project: path)
            let loose = folders.filter { !index.mayTrack($0.path) && CleanupRules.mayTrash($0.path, home: home) }
            guard !loose.isEmpty else { return nil }
            return CodeProject(
                path: path, folders: loose.sorted { $0.path < $1.path }, lastWorkedOn: lastWorkedOn(path),
                usedBy: ProjectRules.program(in: path, processes: processes))
        }
    }

    /// The newest change to the project's own files or its git history, build folders left out.
    static func lastWorkedOn(_ project: String) -> Date? {
        guard let rootCopy = strdup(project) else { return nil }
        defer { free(rootCopy) }
        var arguments: [UnsafeMutablePointer<CChar>?] = [rootCopy, nil]
        guard let stream = fts_open(&arguments, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return nil }
        defer { fts_close(stream) }

        var newest: Date?
        func note(_ date: Date?) {
            if let date, date > newest ?? .distantPast { newest = date }
        }
        note((try? FileManager.default.attributesOfItem(atPath: project + "/.git/logs/HEAD"))?[.modificationDate] as? Date)
        var files = 0
        while let entry = fts_read(stream), files < 20_000 {
            let kind = Int32(entry.pointee.fts_info)
            let path = String(cString: entry.pointee.fts_path)
            let name = (path as NSString).lastPathComponent
            if kind == FTS_D {
                if entry.pointee.fts_level > 0, name.hasPrefix(".") || ProjectRules.names.contains(name) {
                    fts_set(stream, entry, FTS_SKIP)
                }
            } else if kind == FTS_F, name != ".DS_Store" {
                files += 1
                note((try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date)
            }
        }
        return newest
    }
}

/// Just enough of git's index to tell whether a folder is part of the repository.
struct GitIndex {
    private let project: String
    private let paths: [String]
    /// There is a repository, but its index couldn't be understood. Then anything might be tracked.
    private let isUnclear: Bool

    init(project: String) {
        self.project = project
        guard let folder = Self.gitFolder(project) else {
            // No .git at all means nothing is tracked. One that can't be followed means we don't know.
            paths = []
            isUnclear = access(project + "/.git", F_OK) == 0
            return
        }
        guard let data = FileManager.default.contents(atPath: folder + "/index") else {
            paths = []
            isUnclear = access(folder + "/index", F_OK) == 0
            return
        }
        let parsed = Self.parse([UInt8](data))
        paths = parsed ?? []
        isUnclear = parsed == nil
    }

    func mayTrack(_ folder: String) -> Bool {
        if isUnclear { return true }
        guard folder.hasPrefix(project + "/") else { return true }
        let prefix = folder.dropFirst(project.count + 1) + "/"
        // The index is sorted by bytes, but it's only read once per project, so a plain search will do.
        return paths.contains { $0.hasPrefix(prefix) }
    }

    /// `.git` is a folder, or for worktrees and submodules a file that says where the folder is.
    private static func gitFolder(_ project: String) -> String? {
        let git = project + "/.git"
        if CleanupRules.isPlainFolder(git) { return git }
        guard let data = FileManager.default.contents(atPath: git), let text = String(data: data, encoding: .utf8),
              text.hasPrefix("gitdir: ") else { return nil }
        let path = text.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
        let full = path.hasPrefix("/") ? path : ((project + "/" + path) as NSString).standardizingPath
        return CleanupRules.isPlainFolder(full) ? full : nil
    }

    /// The paths in an index of version 2 or 3. Nil for anything else, including split and sparse ones.
    static func parse(_ bytes: [UInt8]) -> [String]? {
        func number(_ at: Int) -> Int { bytes[at..<(at + 4)].reduce(0) { $0 << 8 | Int($1) } }
        guard bytes.count >= 32, Array(bytes[0..<4]) == Array("DIRC".utf8), [2, 3].contains(number(4)) else { return nil }
        let count = number(8)
        var paths: [String] = []
        var at = 12
        for _ in 0..<count {
            guard at + 62 < bytes.count else { return nil }
            let isExtended = bytes[at + 60] & 0x40 != 0
            let start = at + (isExtended ? 64 : 62)
            guard start < bytes.count, let end = bytes[start...].firstIndex(of: 0) else { return nil }
            paths.append(String(decoding: bytes[start..<end], as: UTF8.self))
            // Entries are padded with one to eight zeros to a multiple of eight.
            at += ((end - at) / 8 + 1) * 8
        }
        // A split index keeps most paths in another file. A sparse one names whole folders.
        while at + 8 <= bytes.count - 20 {
            let name = Array(bytes[at..<(at + 4)])
            if name == Array("link".utf8) || name == Array("sdir".utf8) { return nil }
            at += 8 + number(at + 4)
        }
        return paths
    }
}

/// Moves build folders to the Trash.
public enum ProjectCleaner {
    /// Checks every folder again, because a project may have been opened since the list was made.
    public static func clean(
        _ projects: [CodeProject], home: String, processes: [ProcessSample] = []
    ) -> Cleaner.Outcome {
        var outcome = Cleaner.Outcome()
        for project in projects {
            guard ProjectRules.program(in: project.path, processes: processes) == nil else {
                outcome.skipped.append(project.name)
                continue
            }
            let index = GitIndex(project: project.path)
            for folder in project.folders {
                guard folder.path.hasPrefix(project.path + "/"), ProjectRules.buildFolder(at: folder.path) != nil,
                      !index.mayTrack(folder.path), CleanupRules.mayTrash(folder.path, home: home),
                      Cleaner.isReallyInside(folder.path, home: home), Cleaner.moveToTrash(folder.path)
                else {
                    outcome.skipped.append(project.name + "/" + (folder.path as NSString).lastPathComponent)
                    continue
                }
                outcome.trashed += folder.size
            }
        }
        return outcome
    }
}
