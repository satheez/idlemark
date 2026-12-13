import Darwin
import Foundation

/// A folder or large file found by a scan.
public final class StorageNode: Identifiable, @unchecked Sendable {
    public let path: String
    public let name: String
    public let isFolder: Bool
    public private(set) var size: UInt64
    /// Largest first. Small items are counted in `size` but not listed.
    public private(set) var children: [StorageNode]
    public private(set) weak var parent: StorageNode?

    public var id: String { path }
    /// Space used by items too small to list.
    public var unlisted: UInt64 { size - min(size, children.reduce(0) { $0 + $1.size }) }

    public init(path: String, name: String? = nil, isFolder: Bool, size: UInt64, children: [StorageNode] = []) {
        self.path = path
        self.name = name ?? path.split(separator: "/").last.map(String.init) ?? path
        self.isFolder = isFolder
        self.size = size
        self.children = children.sorted { $0.size > $1.size }
        for child in children { child.parent = self }
    }

    /// Call after the item has been moved to the Trash, so every folder above it shrinks too.
    public func detach() {
        var ancestor = parent
        parent?.children.removeAll { $0 === self }
        while let node = ancestor {
            node.size -= min(node.size, size)
            ancestor = node.parent
        }
        parent = nil
    }
}

public struct ScanResult: Sendable {
    public var root: StorageNode
    public var largeFiles: [StorageNode]
    /// Folders macOS didn't let us read.
    public var unreadable: Int
}

/// Adds up folder sizes in one pass. Only folders and files big enough to matter are kept in memory.
public enum FolderScanner {
    public static let largeFile: UInt64 = 100 << 20
    static let listedFile: UInt64 = 20 << 20
    static let listedFolder: UInt64 = 5 << 20

    /// Folders that behave like a single file in Finder.
    static let packages: Set<String> = [
        "app", "photoslibrary", "musiclibrary", "tvlibrary", "xcarchive", "framework", "bundle", "sparsebundle",
        "imovielibrary", "fcpbundle", "logicx", "band", "xcodeproj", "pkg", "utm",
    ]

    private struct Frame {
        var size: UInt64 = 0
        var children: [StorageNode] = []
    }

    /// Returns nil if the folder can't be opened or `isCancelled` turns true.
    /// Symbolic links are not followed, other disks are not entered, and files that exist only in iCloud
    /// count as zero and are not downloaded.
    public static func scan(
        _ root: String, isCancelled: () -> Bool = { false }, progress: (UInt64) -> Void = { _ in }
    ) -> ScanResult? {
        guard let rootCopy = strdup(root) else { return nil }
        defer { free(rootCopy) }
        var arguments: [UnsafeMutablePointer<CChar>?] = [rootCopy, nil]
        guard let stream = fts_open(&arguments, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return nil }
        defer { fts_close(stream) }

        var frames: [Frame] = []
        var finished: StorageNode?
        var largeFiles: [StorageNode] = []
        var linkedFiles: Set<UInt64> = []
        var unreadable = 0
        var entries = 0
        var total: UInt64 = 0

        while let entry = fts_read(stream) {
            entries += 1
            if entries % 4096 == 0 {
                if isCancelled() { return nil }
                progress(total)
            }

            switch Int32(entry.pointee.fts_info) {
            case FTS_D:
                frames.append(Frame())
                if let info = entry.pointee.fts_statp, info.pointee.st_flags & UInt32(0x4000_0000) != 0 {
                    // SF_DATALESS: listing this folder would make macOS download it.
                    fts_set(stream, entry, FTS_SKIP)
                }

            case FTS_DP, FTS_DNR:
                // A folder is finished, or turned out to be unreadable.
                if Int32(entry.pointee.fts_info) == FTS_DNR { unreadable += 1 }
                guard let frame = frames.popLast() else { continue }
                let isRoot = frames.isEmpty
                if !isRoot { frames[frames.count - 1].size += frame.size }
                if isRoot || frame.size >= listedFolder {
                    let path = String(cString: entry.pointee.fts_path)
                    let isPackage = packages.contains((path as NSString).pathExtension.lowercased())
                    let node = StorageNode(
                        path: path, isFolder: isRoot || !isPackage, size: frame.size,
                        children: isPackage && !isRoot ? [] : frame.children
                    )
                    if isRoot { finished = node } else { frames[frames.count - 1].children.append(node) }
                }

            case FTS_F, FTS_SL, FTS_SLNONE, FTS_DEFAULT:
                guard !frames.isEmpty, let info = entry.pointee.fts_statp else { continue }
                // A file with several hard links takes up space once.
                if info.pointee.st_nlink > 1, !linkedFiles.insert(UInt64(info.pointee.st_ino)).inserted { continue }
                let size = UInt64(max(0, info.pointee.st_blocks)) * 512
                total += size
                frames[frames.count - 1].size += size
                if size >= listedFile {
                    let node = StorageNode(path: String(cString: entry.pointee.fts_path), isFolder: false, size: size)
                    frames[frames.count - 1].children.append(node)
                    if size >= largeFile { largeFiles.append(node) }
                }

            default:
                continue
            }
        }
        guard let finished else { return nil }
        return ScanResult(
            root: finished, largeFiles: largeFiles.sorted { $0.size > $1.size }, unreadable: unreadable)
    }

    /// Space used by one file or folder.
    public static func size(of path: String, isCancelled: () -> Bool = { false }) -> UInt64 {
        var info = stat()
        guard lstat(path, &info) == 0 else { return 0 }
        guard info.st_mode & S_IFMT == S_IFDIR else { return UInt64(max(0, info.st_blocks)) * 512 }
        return scan(path, isCancelled: isCancelled)?.root.size ?? 0
    }
}
