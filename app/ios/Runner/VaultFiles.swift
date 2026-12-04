import Foundation

/// Files in the Obsidian vault folder the person picked ("On My iPhone ›
/// Obsidian" or iCloud Drive › Obsidian). The folder is remembered as a
/// security-scoped bookmark, passed to Dart as base64. Reads and writes go
/// through NSFileCoordinator so they're safe alongside iCloud and Obsidian.
enum VaultFiles {
    static func info(pickedFolder url: URL) -> [String: Any]? {
        guard url.startAccessingSecurityScopedResource() else { return nil }
        defer { url.stopAccessingSecurityScopedResource() }
        guard let bookmark = try? url.bookmarkData() else { return nil }
        let obsidian = url.appendingPathComponent(".obsidian", isDirectory: true)
        var isDir: ObjCBool = false
        let isVault = FileManager.default.fileExists(atPath: obsidian.path, isDirectory: &isDir) && isDir.boolValue
        let daily = try? String(contentsOf: obsidian.appendingPathComponent("daily-notes.json"), encoding: .utf8)
        var info: [String: Any] = [
            "uri": bookmark.base64EncodedString(),
            "name": url.lastPathComponent,
            "isVault": isVault,
        ]
        if let daily { info["dailyNotesJson"] = daily }
        return info
    }

    private static func withRoot<T>(_ bookmark: String, _ body: (URL) -> T?) -> T? {
        guard let data = Data(base64Encoded: bookmark) else { return nil }
        var stale = false
        guard let root = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale),
              root.startAccessingSecurityScopedResource() else { return nil }
        defer { root.stopAccessingSecurityScopedResource() }
        return body(root)
    }

    private static func url(_ root: URL, _ path: String) -> URL {
        path.split(separator: "/").filter { $0 != "." && $0 != ".." }
            .reduce(root) { $0.appendingPathComponent(String($1)) }
    }

    static func read(bookmark: String, path: String) -> String? {
        withRoot(bookmark) { root in
            var out: String?
            var error: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url(root, path), options: [], error: &error) { u in
                out = try? String(contentsOf: u, encoding: .utf8)
            }
            return out
        }
    }

    static func write(bookmark: String, path: String, content: String) -> Bool {
        withRoot(bookmark) { root -> Bool in
            let target = url(root, path)
            var ok = false
            var error: NSError?
            NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &error) { u in
                do {
                    try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try content.write(to: u, atomically: true, encoding: .utf8)
                    ok = true
                } catch {
                    ok = false
                }
            }
            return ok
        } ?? false
    }

    static func list(bookmark: String, dir: String) -> [String]? {
        withRoot(bookmark) { root -> [String]? in
            let d = url(root, dir)
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: d, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { return nil }
            return items.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                .map { $0.lastPathComponent }
        }
    }
}
