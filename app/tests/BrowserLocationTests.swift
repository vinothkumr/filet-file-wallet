import Foundation

// Durable unit tests for BrowserLocation — the pure navigation value behind the native
// FileBrowserView. Compiled standalone WITH FileStore.swift so the apiPath tests exercise
// the REAL FileStore.list code path (a string assertion alone could enshrine the wrong
// root form — FileStore.list reports path "" at root, not "/"). Kept OUTSIDE app/Sources.
//
// Run:
//   swiftc app/Sources/Server/FileStore.swift app/Sources/BrowserLocation.swift app/tests/BrowserLocationTests.swift -o /tmp/bltests && /tmp/bltests
//
// Exit 0 = all pass.

@main
struct BrowserLocationTests {
    static var failures = 0
    static let fm = FileManager.default
    static func check(_ cond: Bool, _ msg: String) {
        if cond { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
    }
    static func freshRoot() -> URL {
        let u = fm.temporaryDirectory.appendingPathComponent("bl-\(UUID().uuidString)")
        try! fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func main() {
        // 1 (tracer): root location's apiPath drives FileStore.list to the container root.
        do {
            let root = freshRoot()
            try! fm.createDirectory(at: root.appendingPathComponent("Photos"), withIntermediateDirectories: true)
            let store = FileStore(root: root)
            let l = try! store.list(decodedPath: BrowserLocation.root.apiPath)
            check(l.folders.contains { $0.name == "Photos" }, "root.apiPath lists container root")
            try? fm.removeItem(at: root)
        }

        // 2: child() descends; depth apiPath drives list to the nested dir.
        do {
            let root = freshRoot()
            try! fm.createDirectory(at: root.appendingPathComponent("Photos/Trips"), withIntermediateDirectories: true)
            fm.createFile(atPath: root.appendingPathComponent("Photos/Trips/map.pdf").path, contents: Data("x".utf8))
            let store = FileStore(root: root)
            let loc = BrowserLocation.root.child("Photos").child("Trips")
            check(loc.apiPath == "/Photos/Trips", "depth apiPath == /Photos/Trips")
            let l = try! store.list(decodedPath: loc.apiPath)
            check(l.files.contains { $0.name == "map.pdf" }, "depth apiPath lists nested dir")
            try? fm.removeItem(at: root)
        }

        // 3: title derives from segments — root → "Filet", else last segment.
        do {
            check(BrowserLocation.root.title == "Filet", "root title == Filet")
            check(BrowserLocation.root.child("Photos").title == "Photos", "depth-1 title == Photos")
            check(BrowserLocation.root.child("Photos").child("Trips").title == "Trips", "depth-2 title == Trips")
        }

        // 4: breadcrumb derives from segments — always starts with "Filet".
        do {
            check(BrowserLocation.root.breadcrumb == ["Filet"], "root breadcrumb == [Filet]")
            check(BrowserLocation.root.child("Photos").child("Trips").breadcrumb == ["Filet", "Photos", "Trips"],
                  "depth breadcrumb == [Filet, Photos, Trips]")
        }

        // 5: Hashable equality — same segments equal, different not (navigationDestination value).
        do {
            check(BrowserLocation.root.child("Photos") == BrowserLocation(segments: ["Photos"]), "equal by segments")
            check(BrowserLocation.root != BrowserLocation.root.child("Photos"), "root != child")
        }

        if failures == 0 { print("\nALL PASS") } else { print("\n\(failures) FAILED"); exit(1) }
    }
}
