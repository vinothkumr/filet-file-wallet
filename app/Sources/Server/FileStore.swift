import Foundation
import UniformTypeIdentifiers

// FileStore — the ONLY module that touches raw container paths. It takes untrusted
// path segments from HTTP handlers, rejects `..` traversal (and friends), and hands
// back a URL guaranteed to sit inside the container root. Four handlers will call it;
// none of them build a `URL` themselves. (ARCHITECTURE §4a.)
//
// Security boundary = `resolve(_:)`. It is written + tested BEFORE any file route
// ships (see Sources/Server/FileStoreResolverTests.swift, run standalone with `swift`).
//
// Swift idiom notes (the user is new to Swift):
//  - `struct` (value type) not `class`: no shared mutable state, just a `root` URL.
//  - errors are an `enum` conforming to `Error`; handlers `catch` and map to HTTP codes.
//  - `throws` propagates failure up; the call site uses `try`. No exceptions-as-control-flow.
struct FileStore {

    enum FileStoreError: Error, Equatable {
        case traversal       // a path segment was "..", ".", empty, or contained "/" or NUL
        case escapesRoot     // resolved URL landed outside the container (symlink / belt-and-braces)
        case notFound        // nothing exists at the resolved path
        case notAFile        // expected a file, found a directory
        case notADirectory   // expected a directory, found a file
    }

    let root: URL

    init(root: URL) { self.root = root }

    /// The app's writable container (Documents). Files live + are served from here.
    static func documents() -> FileStore {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return FileStore(root: docs)
    }

    // MARK: - The security boundary

    /// Resolve ALREADY-DECODED, ALREADY-SPLIT path segments against the container root.
    ///
    /// Callers MUST split the raw request path on "/" BEFORE percent-decoding each
    /// segment — never decode-then-split, or an encoded "%2F" would reintroduce a
    /// separator and a hidden traversal level. By the time a segment reaches here it
    /// is one final path component; if it still contains "/" something is wrong → reject.
    func resolve(_ segments: [String]) throws -> URL {
        var url = root
        for seg in segments {
            guard !seg.isEmpty,
                  seg != ".", seg != "..",
                  !seg.contains("/"),
                  !seg.contains("\0")
            else { throw FileStoreError.traversal }
            url = url.appendingPathComponent(seg)
        }
        // Belt-and-braces: the per-segment guard above already makes lexical escape
        // impossible (no ".." is ever appended), but we still require the standardized
        // result to be the root itself or sit under "<root>/". Standardize BOTH sides so
        // the comparison is apples-to-apples. We deliberately do NOT resolve symlinks: a
        // symlink-escape is unreachable here (the HTTP API only ever writes regular files
        // via temp→atomic-move and dirs via mkdir — it never creates a symlink in the
        // container), and resolving them would drag in the /var→/private/var alias and
        // false-reject every valid path.
        let nRoot = root.standardizedFileURL.path
        let nURL  = url.standardizedFileURL.path
        let rootPrefix = nRoot.hasSuffix("/") ? nRoot : nRoot + "/"
        guard nURL == nRoot || nURL.hasPrefix(rootPrefix) else {
            throw FileStoreError.escapesRoot
        }
        return url
    }

    /// Convenience for an already-percent-decoded slash path (e.g. the `?path=` query,
    /// which FlyingFox/URLComponents has already decoded). Splitting the decoded string
    /// is safe here: any "%2F" the client sent was decoded to "/" by URLComponents and
    /// is collapsed by this split, so it cannot smuggle a segment boundary past us.
    func resolve(decodedPath: String) throws -> URL {
        try resolve(decodedPath.split(separator: "/").map(String.init))
    }

    // MARK: - Listing (GET /api/list)

    struct Listing: Encodable {
        let path: String            // "" for root, else "/Photos" — web does path + "/" + name
        let folders: [Folder]
        let files: [FileEntry]

        struct Folder: Encodable {
            let name: String
            let items: Int
        }
        struct FileEntry: Encodable {
            let name: String
            let size: Int
            let mtime: String       // ISO8601; web does `new Date(mtime)`
            let type: String        // MIME; web's kindOf() switches on it
            let hasThumb: Bool      // HINT: client should try GET /thumb (404 → icon fallback)
        }
    }

    /// Cheap HINT for the list JSON: should the client bother requesting a thumbnail?
    /// This is NOT a promise — QuickLook decides what it can actually render, and a 404
    /// from /thumb is the safety net (client falls back to a type icon). We only gate the
    /// common thumbnailable families so we don't fire a doomed /thumb request (+ a cached
    /// negative) for every .zip / .dmg. Kept here (not in ThumbService) so FileStore stays
    /// self-contained for its standalone tests; verified via list()'s observable hasThumb.
    static func mightHaveThumb(_ mime: String) -> Bool {
        mime.hasPrefix("image/") || mime.hasPrefix("video/") || mime == "application/pdf"
    }

    func list(decodedPath: String) throws -> Listing {
        let dir = try resolve(decodedPath: decodedPath)
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dir.path, isDirectory: &isDir) else {
            throw FileStoreError.notFound
        }
        guard isDir.boolValue else { throw FileStoreError.notADirectory }

        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let entries = try fm.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])

        let iso = ISO8601DateFormatter()
        var folders: [Listing.Folder] = []
        var files: [Listing.FileEntry] = []
        for e in entries {
            let v = try e.resourceValues(forKeys: Set(keys))
            if v.isDirectory == true {
                let count = (try? fm.contentsOfDirectory(atPath: e.path).count) ?? 0
                folders.append(.init(name: e.lastPathComponent, items: count))
            } else {
                let size = v.fileSize ?? 0
                let mtime = iso.string(from: v.contentModificationDate ?? Date(timeIntervalSince1970: 0))
                let type = UTType(filenameExtension: e.pathExtension)?.preferredMIMEType
                    ?? "application/octet-stream"
                files.append(.init(name: e.lastPathComponent, size: size,
                                   mtime: mtime, type: type,
                                   hasThumb: Self.mightHaveThumb(type)))
            }
        }
        folders.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        files.sort   { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        let comps = decodedPath.split(separator: "/").map(String.init)
        let disp = comps.isEmpty ? "" : "/" + comps.joined(separator: "/")
        return Listing(path: disp, folders: folders, files: files)
    }

    // MARK: - Download (GET /files/<path>)

    struct FileRef {
        let url: URL
        let size: Int
        let name: String        // last path component, for Content-Disposition
        let contentType: String // MIME
    }

    /// Resolve segments to a concrete, existing FILE. Existence/kind checks live here so
    /// the route maps `notFound`/`notAFile` → 404 and the streaming body only ever fails
    /// on real IO. `segments` are already split + decoded by the route handler.
    func file(_ segments: [String]) throws -> FileRef {
        let url = try resolve(segments)
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw FileStoreError.notFound
        }
        guard !isDir.boolValue else { throw FileStoreError.notAFile }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
            ?? "application/octet-stream"
        return FileRef(url: url, size: size, name: url.lastPathComponent, contentType: type)
    }

    // MARK: - Upload (PUT /upload)

    /// Receive a file into <dest>/<name>. `write` streams bytes into the temp URL it is
    /// handed; only after it returns is the temp atomically moved into place. Returns the
    /// final URL.
    func store(dest: String, name: String, write: (URL) async throws -> Void) async throws -> URL {
        // Resolve dest + name as ONE segment list, so `name` runs the same boundary
        // (rejects "..", "/", empty, NUL) as any other path segment — not just dest.
        let target = try resolve(dest.split(separator: "/").map(String.init) + [name])
        let fm = FileManager.default
        // Dest dir must already exist (creating folders is Phase 6 / mkdir). Check here so
        // the route gets a clean notFound/notADirectory → 404, not an opaque move failure.
        let dir = target.deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dir.path, isDirectory: &isDir) else { throw FileStoreError.notFound }
        guard isDir.boolValue else { throw FileStoreError.notADirectory }
        let finalURL = Self.nonColliding(target)
        // Temp lives in a hidden container/.tmp/ scratch dir, NOT in dest — so a partial
        // upload never appears in a listing, and a crash leaves no half-file beside real
        // ones. `.tmp` is a dotfile → skipped by list()'s .skipsHiddenFiles.
        let tmpDir = root.appendingPathComponent(".tmp", isDirectory: true)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        let tmp = tmpDir.appendingPathComponent(UUID().uuidString)
        do {
            try await write(tmp)
            try fm.moveItem(at: tmp, to: finalURL)   // same volume → atomic rename
        } catch {
            try? fm.removeItem(at: tmp)              // abort/error → no orphan temp
            throw error
        }
        return finalURL
    }

    // MARK: - Create folder (POST /api/mkdir)

    /// Create the folder at `path`. Returns the created URL.
    func mkdir(_ path: String) throws -> URL {
        let segments = path.split(separator: "/").map(String.init)
        // Empty path = no folder name → reject. (Otherwise the collision-suffix step below
        // would target the root itself and create a "<root> (2)" sibling OUTSIDE the container.)
        guard !segments.isEmpty else { throw FileStoreError.traversal }
        let resolved = try resolve(segments)
        let fm = FileManager.default
        // Parent must already exist + be a dir (no implicit intermediate creation) so the
        // route maps a bad path to a clean notFound/notADirectory → 404, not an opaque error.
        let parent = resolved.deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &isDir) else { throw FileStoreError.notFound }
        guard isDir.boolValue else { throw FileStoreError.notADirectory }
        let target = Self.nonColliding(resolved)
        try fm.createDirectory(at: target, withIntermediateDirectories: false)
        return target
    }

    /// Collision policy: never overwrite. If `url` is free, use it; else insert " (n)"
    /// before the extension (a.txt → a (2).txt; b → b (2)) until a free name is found.
    private static func nonColliding(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let dir = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let candidateName = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
            let candidate = dir.appendingPathComponent(candidateName)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }
}
