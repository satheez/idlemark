import Darwin
import Foundation

/// One of several identical files.
public struct DuplicateFile: Identifiable, Equatable, Sendable {
    public var path: String
    public var created: Date

    public var id: String { path }

    public init(path: String, created: Date) {
        self.path = path
        self.created = created
    }
}

/// Files with exactly the same contents.
public struct DuplicateGroup: Identifiable, Equatable, Sendable {
    /// The one worth keeping comes first.
    public var files: [DuplicateFile]
    public var size: UInt64

    public var id: String { files.first?.path ?? "" }
    /// What removing every extra copy would give back.
    public var extra: UInt64 { size * UInt64(max(0, files.count - 1)) }

    public init(files: [DuplicateFile], size: UInt64) {
        self.files = files.sorted(by: Self.isBetter)
        self.size = size
    }

    /// Which copy looks like the original: not in Downloads, not named "copy" or "(1)", then the oldest.
    static func isBetter(_ a: DuplicateFile, _ b: DuplicateFile) -> Bool {
        func rank(_ file: DuplicateFile) -> Int {
            (file.path.contains("/Downloads/") ? 1 : 0) + (looksLikeCopy(file.path) ? 2 : 0)
        }
        let ranks = (rank(a), rank(b))
        if ranks.0 != ranks.1 { return ranks.0 < ranks.1 }
        return a.created != b.created ? a.created < b.created : a.path < b.path
    }

    /// "Report copy.pdf", "Report copy 2.pdf", "Report (1).pdf", "Report 2.pdf" when macOS numbered it.
    static func looksLikeCopy(_ path: String) -> Bool {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
        return name.range(of: #"( copy( \d+)?| ?\(\d+\)| \d)$"#, options: .regularExpression) != nil
    }
}

/// Finds files with the same contents: same size first, then a quick look at both ends, then every byte.
public enum DuplicateFinder {
    public enum Stage: Equatable, Sendable {
        case listing(files: Int)
        case comparing(done: Int, of: Int)
    }

    /// The folders people keep their own files in. Code, apps and the Library are full of copies that must stay.
    public static let folders = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures"]

    private static let skippedFolders: Set<String> = ["node_modules", "vendor", "Pods", "target", "build", "DerivedData"]

    private struct Candidate {
        var path: String
        var size: UInt64
        var created: Date
    }

    /// Returns nil if `isCancelled` turns true.
    public static func find(
        in roots: [String], minimumSize: UInt64, isCancelled: () -> Bool = { false },
        progress: (Stage) -> Void = { _ in }
    ) -> [DuplicateGroup]? {
        var bySize: [UInt64: [Candidate]] = [:]
        var seen: Set<String> = []
        var count = 0
        for root in roots where CleanupRules.isPlainFolder(root) {
            let finished = list(root, minimumSize: max(1, minimumSize), isCancelled: isCancelled) { candidate, identity in
                // Two names for one file on disk aren't copies: removing one gives nothing back.
                guard seen.insert(identity).inserted else { return }
                bySize[candidate.size, default: []].append(candidate)
                count += 1
                if count % 500 == 0 { progress(.listing(files: count)) }
            }
            if !finished { return nil }
        }

        let sameSize = bySize.values.filter { $0.count > 1 }
        let total = sameSize.reduce(0) { $0 + $1.count }
        var done = 0
        var groups: [DuplicateGroup] = []
        for candidates in sameSize {
            var byEnds: [UInt64: [Candidate]] = [:]
            for candidate in candidates {
                if isCancelled() { return nil }
                if let ends = fingerprint(candidate.path, size: candidate.size) { byEnds[ends, default: []].append(candidate) }
            }
            for matches in byEnds.values where matches.count > 1 {
                guard let classes = identical(matches, isCancelled: isCancelled) else { return nil }
                for same in classes where same.count > 1 {
                    groups.append(DuplicateGroup(
                        files: same.map { DuplicateFile(path: $0.path, created: $0.created) }, size: same[0].size))
                }
            }
            done += candidates.count
            progress(.comparing(done: done, of: total))
        }
        return groups.sorted { ($0.extra, $1.id) > ($1.extra, $0.id) }
    }

    private static func list(
        _ root: String, minimumSize: UInt64, isCancelled: () -> Bool, found: (Candidate, String) -> Void
    ) -> Bool {
        guard let rootCopy = strdup(root) else { return true }
        defer { free(rootCopy) }
        var arguments: [UnsafeMutablePointer<CChar>?] = [rootCopy, nil]
        guard let stream = fts_open(&arguments, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return true }
        defer { fts_close(stream) }

        var entries = 0
        while let entry = fts_read(stream) {
            entries += 1
            if entries % 1024 == 0, isCancelled() { return false }
            guard let info = entry.pointee.fts_statp else { continue }
            let kind = Int32(entry.pointee.fts_info)
            guard kind == FTS_D || kind == FTS_F else { continue }
            let path = String(cString: entry.pointee.fts_path)
            let name = (path as NSString).lastPathComponent
            // SF_DATALESS: only in iCloud. Reading it would make macOS download it.
            let isOnlyInCloud = info.pointee.st_flags & UInt32(0x4000_0000) != 0

            if kind == FTS_D {
                guard entry.pointee.fts_level > 0 else { continue }
                if isOnlyInCloud || name.hasPrefix(".") || skippedFolders.contains(name)
                    || FolderScanner.packages.contains((name as NSString).pathExtension.lowercased())
                    || access(path + "/.git", F_OK) == 0 {
                    fts_set(stream, entry, FTS_SKIP)
                }
                continue
            }
            let size = UInt64(max(0, info.pointee.st_size))
            guard size >= minimumSize, !name.hasPrefix("."), !isOnlyInCloud else { continue }
            let created = (try? FileManager.default.attributesOfItem(atPath: path))?[.creationDate] as? Date
            found(Candidate(path: path, size: size, created: created ?? .distantPast),
                  "\(info.pointee.st_dev)-\(info.pointee.st_ino)")
        }
        return true
    }

    /// A number made from the first and last 16 KB. Only used to rule files out.
    private static func fingerprint(_ path: String, size: UInt64) -> UInt64? {
        let file = open(path, O_RDONLY | O_NOFOLLOW)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        var buffer = [UInt8](repeating: 0, count: 16 << 10)
        for offset in size > UInt64(buffer.count) ? [0, size - UInt64(buffer.count)] : [0] {
            let read = pread(file, &buffer, buffer.count, off_t(offset))
            guard read > 0 else { return nil }
            for index in 0..<read { hash = (hash ^ UInt64(buffer[index])) &* 0x100_0000_01b3 }
        }
        return hash
    }

    /// Sorts files into classes with the same bytes.
    private static func identical(_ candidates: [Candidate], isCancelled: () -> Bool) -> [[Candidate]]? {
        var classes: [[Candidate]] = []
        for candidate in candidates {
            var isPlaced = false
            for index in classes.indices {
                switch sameContents(candidate.path, classes[index][0].path, isCancelled: isCancelled) {
                case nil where isCancelled(): return nil
                case true?:
                    classes[index].append(candidate)
                    isPlaced = true
                default: continue
                }
                break
            }
            if !isPlaced { classes.append([candidate]) }
        }
        return classes
    }

    /// Compares every byte. Nil if either file can't be read, or if `isCancelled` turns true.
    static func sameContents(_ a: String, _ b: String, isCancelled: () -> Bool = { false }) -> Bool? {
        let first = open(a, O_RDONLY | O_NOFOLLOW)
        guard first >= 0 else { return nil }
        defer { close(first) }
        let second = open(b, O_RDONLY | O_NOFOLLOW)
        guard second >= 0 else { return nil }
        defer { close(second) }

        let length = 1 << 20
        var one = [UInt8](repeating: 0, count: length)
        var two = [UInt8](repeating: 0, count: length)
        var offset: off_t = 0
        while true {
            if isCancelled() { return nil }
            guard let read = fill(&one, from: first, at: offset), let other = fill(&two, from: second, at: offset) else {
                return nil
            }
            guard read == other else { return false }
            if read == 0 { return true }
            guard memcmp(one, two, read) == 0 else { return false }
            offset += off_t(read)
        }
    }

    /// Reads until the buffer is full or the file ends. Nil if reading fails.
    private static func fill(_ buffer: inout [UInt8], from file: Int32, at offset: off_t) -> Int? {
        let length = buffer.count
        var total = 0
        while total < length {
            let read = buffer.withUnsafeMutableBytes { bytes in
                pread(file, bytes.baseAddress! + total, length - total, offset + off_t(total))
            }
            if read < 0 { return nil }
            if read == 0 { break }
            total += read
        }
        return total
    }
}

/// Moves extra copies to the Trash. One copy of every file always stays.
public enum DuplicateRemover {
    public static func remove(_ chosen: Set<String>, from groups: [DuplicateGroup], home: String) -> Cleaner.Outcome {
        var outcome = Cleaner.Outcome()
        for group in groups {
            let kept = group.files.filter { !chosen.contains($0.path) }.map(\.path)
            for file in group.files where chosen.contains(file.path) {
                // Compared once more: either file may have been changed, moved or replaced since the search.
                guard CleanupRules.mayTrash(file.path, home: home), CleanupRules.isPlainFile(file.path),
                      Cleaner.isReallyInside(file.path, home: home),
                      kept.contains(where: { isSeparateCopy($0, file.path) }),
                      Cleaner.moveToTrash(file.path)
                else {
                    outcome.skipped.append((file.path as NSString).lastPathComponent)
                    continue
                }
                outcome.trashed += group.size
            }
        }
        return outcome
    }

    /// True if both are ordinary files with the same bytes, and not two names for one file.
    private static func isSeparateCopy(_ kept: String, _ extra: String) -> Bool {
        var a = stat(), b = stat()
        guard lstat(kept, &a) == 0, lstat(extra, &b) == 0, a.st_mode & S_IFMT == S_IFREG,
              a.st_dev != b.st_dev || a.st_ino != b.st_ino else { return false }
        return DuplicateFinder.sameContents(kept, extra) == true
    }
}
