import Foundation

struct ArchiveEntry: Identifiable, Hashable, Sendable {
    let path: String
    let isDirectory: Bool
    let uncompressedSize: Int64
    let compressedSize: Int64?
    let modified: Date?
    /// Compression method reported by the archive, such as Store, Deflate, or LZMA2:24.
    /// Nil when the listing has no per-file method. Folders usually have none worth showing.
    let compressionMethod: String?

    var id: String { path }

    /// Keys that identify this member in the open archive.
    /// A folder is only the path with a trailing slash. The bare name belongs to a file,
    /// so `Readme` and `Readme/` stay two members.
    var lookupKeys: [String] {
        if isDirectory {
            let folder = path.hasSuffix("/") ? path : path + "/"
            return [folder]
        }
        return [path]
    }

    var displayName: String {
        let normalized = path.hasSuffix("/") ? String(path.dropLast()) : path
        return (normalized as NSString).lastPathComponent
    }

    var normalizedPath: String {
        path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}

struct ArchiveListing: Equatable, Sendable {
    let format: String
    let entries: [ArchiveEntry]
    let archiveURL: URL
    let archiveSize: Int64
    let totalUncompressedSize: Int64
    let truncated: Bool
    let note: String?

    var fileCount: Int { entries.filter { !$0.isDirectory }.count }
    var directoryCount: Int { entries.filter(\.isDirectory).count }

    var summary: String {
        var parts = [
            format,
            "\(fileCount) file\(fileCount == 1 ? "" : "s")",
            "\(directoryCount) folder\(directoryCount == 1 ? "" : "s")",
            ByteCountFormatter.string(fromByteCount: totalUncompressedSize, countStyle: .file) + " uncompressed",
        ]
        if truncated { parts.append("listing truncated") }
        if let note, !note.isEmpty { parts.append(note) }
        return parts.joined(separator: " · ")
    }
}