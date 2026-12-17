import Foundation
import UIKit

let textExtensions: Set<String> = ["", "txt", "md", "markdown", "sh", "ksh", "bash", "zsh", "py", "yml", "yaml",
                                    "csv", "tsv", "json", "conf", "cfg", "ini", "log", "sql", "xml", "properties",
                                    "env", "toml", "service", "j2", "help", "html", "css", "js", "command"]

struct FileNode: Identifiable, Hashable {
    let url: URL
    let isDir: Bool
    var children: [FileNode]?
    var id: URL { url }
    var name: String { url.lastPathComponent }
}

func scan(_ dir: URL, depth: Int = 0) -> [FileNode] {
    guard depth < 8,
          let items = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
    else { return [] }
    var out: [FileNode] = []
    for u in items {
        let d = (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        out.append(d ? FileNode(url: u, isDir: true, children: scan(u, depth: depth + 1))
                     : FileNode(url: u, isDir: false, children: nil))
    }
    return out.sorted { a, b in
        if a.isDir != b.isDir { return a.isDir }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
}

func allFiles(_ nodes: [FileNode]) -> [URL] {
    nodes.flatMap { $0.isDir ? allFiles($0.children ?? []) : [$0.url] }
}

func isBinary(_ url: URL) -> Bool {
    guard let h = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? h.close() }
    let d = (try? h.read(upToCount: 8192)) ?? Data()
    return d.contains(0)
}

func fileBadge(_ url: URL) -> (String, UIColor) {
    switch url.pathExtension.lowercased() {
    case "sh", "bash", "ksh", "zsh", "env", "command": return ("apple.terminal", UIColor(hex: 0x4FA66A))
    case "yml", "yaml": return ("list.bullet.indent", UIColor(hex: 0x9B7FD4))
    case "py": return ("chevron.left.forwardslash.chevron.right", UIColor(hex: 0x3D84C6))
    case "csv", "tsv": return ("tablecells", UIColor(hex: 0x34A853))
    case "json", "js": return ("curlybraces", UIColor(hex: 0xE0A526))
    case "html", "xml", "j2": return ("chevron.left.forwardslash.chevron.right", UIColor(hex: 0xE2602F))
    case "md", "markdown": return ("text.alignleft", UIColor(hex: 0x6E7E91))
    case "log": return ("list.bullet.rectangle", UIColor(hex: 0x8E8E93))
    case "conf", "ini", "cfg", "toml", "properties", "service": return ("gearshape", UIColor(hex: 0x8E8E93))
    default:
        if textExtensions.contains(url.pathExtension.lowercased()) { return ("doc.text", UIColor(hex: 0x4A90E2)) }
        return ("questionmark.square.dashed", UIColor(hex: 0x8E8E93))
    }
}

/// Reads through NSFileCoordinator so iCloud files are downloaded first.
func coordinatedRead(_ url: URL) -> Data? {
    var result: Data?
    var err: NSError?
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in
        result = try? Data(contentsOf: u)
    }
    return result
}

func coordinatedWrite(_ data: Data, to url: URL) throws {
    var err: NSError?
    var inner: Error?
    NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &err) { u in
        do { try data.write(to: u, options: .atomic) } catch { inner = error }
    }
    if let e = err ?? (inner as NSError?) { throw e }
}

func decodeText(_ d: Data) -> (String, String.Encoding)? {
    if d.prefix(8192).contains(0) { return nil }
    if let s = String(data: d, encoding: .utf8) { return (s, .utf8) }
    if let s = String(data: d, encoding: .isoLatin1) { return (s, .isoLatin1) }
    return nil
}
