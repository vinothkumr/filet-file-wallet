import Foundation

// Durable unit tests for FileStore — the security boundary (resolve) + upload (store).
// There is no XCTest target; FileStore is pure Foundation, so these compile and run
// standalone on macOS against the REAL FileStore.swift. Kept OUTSIDE app/Sources so
// xcodegen does not bundle them into the app.
//
// Run:
//   swiftc app/Sources/Server/FileStore.swift app/tests/FileStoreTests.swift -o /tmp/fstests && /tmp/fstests
//
// Exit code 0 = all pass. Add a behavior here whenever FileStore grows.

@main
struct FileStoreTests {
    static var failures = 0
    static func check(_ cond: Bool, _ msg: String) {
        if cond { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
    }
    static func expectThrows(_ label: String, _ body: () async throws -> Void) async {
        do { try await body(); print("  FAIL \(label) — expected throw, got success"); failures += 1 }
        catch { print("  ok  \(label) — threw \(error)") }
    }
    static func expectFSError(_ label: String, _ body: () async throws -> Void) async {
        do { try await body(); print("  FAIL \(label) — expected throw, got success"); failures += 1 }
        catch let e as FileStore.FileStoreError { print("  ok  \(label) — threw FileStoreError.\(e)") }
        catch { print("  FAIL \(label) — threw non-FileStoreError: \(error)"); failures += 1 }
    }
    static func expectThrowsSync(_ label: String, _ body: () throws -> Void) {
        do { try body(); print("  FAIL \(label) — expected throw, got success"); failures += 1 }
        catch { print("  ok  \(label) — threw \(error)") }
    }
    static func expectFSErrorSync(_ label: String, _ body: () throws -> Void) {
        do { try body(); print("  FAIL \(label) — expected throw, got success"); failures += 1 }
        catch let e as FileStore.FileStoreError { print("  ok  \(label) — threw FileStoreError.\(e)") }
        catch { print("  FAIL \(label) — threw non-FileStoreError: \(error)"); failures += 1 }
    }

    static let fm = FileManager.default

    /// Temp root under /var/folders (a /private/var symlink) — exercises the lexical
    /// containment check on a symlinked path.
    static func freshRoot() -> URL {
        let r = fm.temporaryDirectory.appendingPathComponent("filet-test-\(UUID().uuidString)")
        try! fm.createDirectory(at: r.appendingPathComponent("Photos"), withIntermediateDirectories: true)
        return r
    }

    static func main() async {
        resolveAndListTests()
        await storeTests()
        mkdirTests()
        print("\n\(failures == 0 ? "ALL PASS" : "\(failures) FAILURE(S)")")
        exit(failures == 0 ? 0 : 1)
    }

    // MARK: - mkdir (Phase 6)

    static func mkdirTests() {
        // 1: creates the folder, returns its URL, it's a directory
        print("== mkdir: creates folder ==")
        do {
            let root = freshRoot(); let store = FileStore(root: root)
            let url = try store.mkdir("/Photos/NewFolder")
            check(url.path == root.appendingPathComponent("Photos/NewFolder").path, "returns /Photos/NewFolder")
            var isDir: ObjCBool = false
            check(fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue, "is a directory on disk")
            try? fm.removeItem(at: root)
        } catch { print("  FAIL \(error)"); failures += 1 }

        // 2: collision → suffix " (2)", both exist
        print("== mkdir: collision suffix ==")
        do {
            let root = freshRoot(); let store = FileStore(root: root)
            let u1 = try store.mkdir("/Photos/F")
            let u2 = try store.mkdir("/Photos/F")
            check(u1.lastPathComponent == "F", "1st → F")
            check(u2.lastPathComponent == "F (2)", "2nd → F (2) (got \(u2.lastPathComponent))")
            var d: ObjCBool = false
            check(fm.fileExists(atPath: u1.path, isDirectory: &d) && d.boolValue, "F exists")
            check(fm.fileExists(atPath: u2.path, isDirectory: &d) && d.boolValue, "F (2) exists")
            try? fm.removeItem(at: root)
        } catch { print("  FAIL \(error)"); failures += 1 }

        // 3: parent missing or not a dir → clean FileStoreError (route→404)
        print("== mkdir: bad parent → FileStoreError ==")
        do {
            let root = freshRoot(); let store = FileStore(root: root)
            fm.createFile(atPath: root.appendingPathComponent("Photos/file.txt").path, contents: Data("x".utf8))
            expectFSErrorSync("missing parent /Nope/X") { _ = try store.mkdir("/Nope/X") }
            expectFSErrorSync("parent is a file")       { _ = try store.mkdir("/Photos/file.txt/X") }
            try? fm.removeItem(at: root)
        }

        // 4: traversal + empty path rejected; no sibling created outside root
        print("== mkdir: traversal + empty rejected ==")
        do {
            let root = freshRoot(); let store = FileStore(root: root)
            expectThrowsSync("traversal /../X") { _ = try store.mkdir("/../X") }
            expectThrowsSync("empty path /")    { _ = try store.mkdir("/") }
            expectThrowsSync("empty path \"\"") { _ = try store.mkdir("") }
            // the empty-path bug would create "<root> (2)" beside the container — assert it did not
            let siblings = (try? fm.contentsOfDirectory(atPath: root.deletingLastPathComponent().path)) ?? []
            check(!siblings.contains { $0.hasPrefix(root.lastPathComponent) && $0 != root.lastPathComponent },
                  "no suffixed sibling created outside root")
            try? fm.removeItem(at: root)
        }
    }

    // MARK: - resolve / list / file (Phase 4)

    static func resolveAndListTests() {
        let root = freshRoot()
        try! fm.createDirectory(at: root.appendingPathComponent("Photos/Trips"), withIntermediateDirectories: true)
        let realFile = root.appendingPathComponent("Photos/sunset.jpg")
        fm.createFile(atPath: realFile.path, contents: Data("hello".utf8))
        fm.createFile(atPath: root.appendingPathComponent("Photos/notes.txt").path, contents: Data("plain".utf8))
        fm.createFile(atPath: root.appendingPathComponent("Photos/Trips/map.pdf").path, contents: Data("pdfbytes".utf8))
        let secret = root.deletingLastPathComponent().appendingPathComponent("secret-\(UUID().uuidString).txt")
        fm.createFile(atPath: secret.path, contents: Data("topsecret".utf8))
        let store = FileStore(root: root)

        print("== resolve: valid paths PASS ==")
        do {
            try check(store.resolve(["Photos", "sunset.jpg"]) == root.appendingPathComponent("Photos/sunset.jpg"), "/Photos/sunset.jpg")
            _ = try store.resolve(["Photos", "Trips", "map.pdf"]); print("  ok  nested resolves")
            _ = try store.resolve([]); print("  ok  root (no segments)")
            _ = try store.resolve(decodedPath: "//"); print("  ok  decodedPath //")
        } catch { print("  FAIL valid path threw \(error)"); failures += 1 }

        print("== resolve: traversal/injection REJECT ==")
        for (label, segs) in [("..", [".." , "x"]), (".", [".", "Photos"]),
                              ("mid ..", ["Photos", "..", "x"]), ("contains /", ["a/../.."]),
                              ("NUL", ["x\0"]), ("empty", [""])] {
            do { _ = try store.resolve(segs); print("  FAIL \(label) — did not throw"); failures += 1 }
            catch { print("  ok  \(label) — threw \(error)") }
        }
        for p in ["/../x", "/a/../../b"] {
            do { _ = try store.resolve(decodedPath: p); print("  FAIL decodedPath \(p)"); failures += 1 }
            catch { print("  ok  decodedPath \(p) — threw \(error)") }
        }

        print("== list / file ==")
        do {
            let l = try store.list(decodedPath: "/Photos")
            check(l.path == "/Photos", "list.path /Photos")
            check(l.folders.contains { $0.name == "Trips" }, "Trips folder present")
            check(l.files.first { $0.name == "sunset.jpg" }?.type == "image/jpeg", "sunset.jpg MIME image/jpeg")
            // hasThumb HINT: image/pdf → true, plain text → false (Phase 7)
            check(l.files.first { $0.name == "sunset.jpg" }?.hasThumb == true, "sunset.jpg hasThumb true (image)")
            check(l.files.first { $0.name == "notes.txt" }?.hasThumb == false, "notes.txt hasThumb false (text)")
            check(FileStore.mightHaveThumb("application/pdf"), "mightHaveThumb pdf true")
            check(!FileStore.mightHaveThumb("application/zip"), "mightHaveThumb zip false")
            check(FileStore.mightHaveThumb("video/quicktime"), "mightHaveThumb video true")
            let root0 = try store.list(decodedPath: "/")
            check(root0.path == "", "root list.path == \"\"")
            let f = try store.file(["Photos", "Trips", "map.pdf"])
            check(f.size == 8 && f.contentType == "application/pdf", "file map.pdf size+MIME")
        } catch { print("  FAIL list/file threw \(error)"); failures += 1 }
        do { _ = try store.file(["Photos"]); print("  FAIL file on dir — did not throw"); failures += 1 }
        catch { print("  ok  file on dir — threw \(error)") }

        try? fm.removeItem(at: root)
        try? fm.removeItem(at: secret)
    }

    // MARK: - store (Phase 5 upload)

    static func storeTests() async {
        // 1: writes content + returns URL
        print("== store: writes content + returns URL ==")
        do {
            let root = freshRoot(); let store = FileStore(root: root)
            let url = try await store.store(dest: "/Photos", name: "a.txt") { try Data("hello".utf8).write(to: $0) }
            check(url == root.appendingPathComponent("Photos/a.txt"), "returns /Photos/a.txt")
            check((try? String(contentsOf: url, encoding: .utf8)) == "hello", "content == hello")
            try? fm.removeItem(at: root)
        } catch { print("  FAIL \(error)"); failures += 1 }

        // 2: temp hidden during upload, no orphan after
        print("== store: partial hidden, clean after ==")
        do {
            let root = freshRoot(); let store = FileStore(root: root)
            let photos = root.appendingPathComponent("Photos").path
            var mid: [String] = []
            _ = try await store.store(dest: "/Photos", name: "big.bin") { tmp in
                try Data("partial".utf8).write(to: tmp)
                mid = (try? fm.contentsOfDirectory(atPath: photos)) ?? []
            }
            check(mid.isEmpty, "no partial visible mid-upload (got \(mid))")
            check((try? fm.contentsOfDirectory(atPath: photos)) == ["big.bin"], "only final file after")
            try? fm.removeItem(at: root)
        } catch { print("  FAIL \(error)"); failures += 1 }

        // 3: abort → temp deleted, dest not created
        print("== store: abort cleanup ==")
        do {
            let root = freshRoot(); let store = FileStore(root: root)
            struct Boom: Error {}
            await expectThrows("rethrows write error") {
                _ = try await store.store(dest: "/Photos", name: "x.bin") { tmp in
                    try Data("half".utf8).write(to: tmp); throw Boom()
                }
            }
            let tmpLeft = (try? fm.contentsOfDirectory(atPath: root.appendingPathComponent(".tmp").path)) ?? []
            check(tmpLeft.isEmpty, "no orphan temp (got \(tmpLeft))")
            check(!fm.fileExists(atPath: root.appendingPathComponent("Photos/x.bin").path), "dest not created on abort")
            try? fm.removeItem(at: root)
        }

        // 4: collision → suffix " (n)", existing untouched
        print("== store: collision suffix ==")
        do {
            let root = freshRoot(); let store = FileStore(root: root)
            func put(_ n: String, _ b: String) async throws -> URL {
                try await store.store(dest: "/Photos", name: n) { try Data(b.utf8).write(to: $0) }
            }
            let u1 = try await put("a.txt", "first")
            let u2 = try await put("a.txt", "second")
            let u3 = try await put("a.txt", "third")
            check(u1.lastPathComponent == "a.txt", "1st a.txt")
            check(u2.lastPathComponent == "a (2).txt", "2nd a (2).txt")
            check(u3.lastPathComponent == "a (3).txt", "3rd a (3).txt")
            check((try? String(contentsOf: u1, encoding: .utf8)) == "first", "1st NOT overwritten")
            let ub = try await put("b", "x"); _ = ub
            let ub2 = try await put("b", "y")
            check(ub2.lastPathComponent == "b (2)", "extensionless b (2)")
            try? fm.removeItem(at: root)
        } catch { print("  FAIL \(error)"); failures += 1 }

        // 5: traversal in dest OR name rejected
        print("== store: traversal rejected ==")
        do {
            let root = freshRoot(); let store = FileStore(root: root)
            let w: (URL) async throws -> Void = { try Data("x".utf8).write(to: $0) }
            await expectThrows("dest /../etc") { _ = try await store.store(dest: "/../etc", name: "x", write: w) }
            await expectThrows("name ..")      { _ = try await store.store(dest: "/Photos", name: "..", write: w) }
            await expectThrows("name a/b")     { _ = try await store.store(dest: "/Photos", name: "a/b", write: w) }
            await expectThrows("name empty")   { _ = try await store.store(dest: "/Photos", name: "", write: w) }
            check(!fm.fileExists(atPath: root.deletingLastPathComponent().appendingPathComponent("x").path), "nothing escaped root")
            try? fm.removeItem(at: root)
        }

        // 6: bad dest → clean FileStoreError
        print("== store: bad dest → FileStoreError ==")
        do {
            let root = freshRoot(); let store = FileStore(root: root)
            let w: (URL) async throws -> Void = { try Data("x".utf8).write(to: $0) }
            await expectFSError("missing dest dir") { _ = try await store.store(dest: "/Nope", name: "a.txt", write: w) }
            _ = try? await store.store(dest: "/Photos", name: "file.txt", write: w)
            await expectFSError("dest is a file") { _ = try await store.store(dest: "/Photos/file.txt", name: "a", write: w) }
            try? fm.removeItem(at: root)
        }
    }
}
