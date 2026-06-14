import Foundation

// BrowserLocation — a pure value describing WHERE the native file browser is. It holds no
// SwiftUI and no FileStore; it just turns a list of folder segments into the strings the
// View + FileStore need. Being Hashable, it doubles as the SwiftUI navigationDestination
// value (each pushed folder IS a BrowserLocation), so the View has no separate path state.
//
// Single source of truth: title/breadcrumb derive from `segments`, NOT from the listing's
// `path` field — so the header can't drift from the data (FileStore.list reports path ""
// at root, which is easy to disagree with).
struct BrowserLocation: Hashable {
    let segments: [String]

    static let root = BrowserLocation(segments: [])

    /// Path string for FileStore.list (it splits on "/", so leading slash + root "/" are fine).
    var apiPath: String {
        segments.isEmpty ? "/" : "/" + segments.joined(separator: "/")
    }

    /// Header title: the current folder name, or "Filet" at the root.
    var title: String { segments.last ?? "Filet" }

    /// Clickable trail for the header: always rooted at "Filet".
    var breadcrumb: [String] { ["Filet"] + segments }

    /// Descend into a child folder. `name` comes from FileStore.list (already-resolved,
    /// trusted) — no traversal check belongs here; FileStore is the boundary.
    func child(_ name: String) -> BrowserLocation {
        BrowserLocation(segments: segments + [name])
    }
}
