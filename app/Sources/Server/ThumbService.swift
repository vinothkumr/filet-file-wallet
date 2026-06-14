import Foundation
import QuickLookThumbnailing
import UIKit

// ThumbService — owns thumbnail GENERATION (QuickLook) + the in-memory cache. It does
// NOT know container paths: it takes already-validated path segments, asks FileStore to
// resolve them to a safe URL (the security boundary stays in one place, ARCHITECTURE §4a),
// then hands that URL to QLThumbnailGenerator.
//
// Concurrency reality (this bit a previous design assumption — write it down):
//  - Swift actors are REENTRANT. When `thumbnail(...)` hits `await ...generate`, the actor
//    SUSPENDS and releases isolation, so the next queued request enters and starts its own
//    generation. The actor therefore does NOT serialize generation and does NOT, by itself,
//    bound peak RAM under a grid of many distinct images. (If a concurrent-load RSS test
//    shows a spike, add an explicit max-in-flight gate — measured, not assumed.)
//  - What the actor DOES give us: race-free cache access, and — via `inFlight` — async
//    memoization so two requests for the SAME file await ONE generation, not two.
//
// QuickLook caveat (verify-don't-assume #2): which file types yield a thumbnail is QL's
// call, not ours. Anything QL can't render (or a video on a Simulator with no hardware
// decoder) returns nil → 404 → the web client shows a type icon. We cache the nil too
// (negative entry) so we don't re-attempt an expensive generation on every grid scroll.
actor ThumbService {
    private let store: FileStore
    private var cache: ThumbCache
    // key → running generation. Concurrent callers for one key JOIN this Task.
    private var inFlight: [String: Task<Data?, Never>] = [:]

    private let pointSize: CGSize
    private let scale: CGFloat

    init(store: FileStore, budgetBytes: Int = 32 * 1024 * 1024) {
        self.store = store
        self.cache = ThumbCache(budgetBytes: budgetBytes)
        self.pointSize = CGSize(width: 200, height: 200)   // pixels = size × scale
        self.scale = 2
    }

    /// `segments` are already split-then-decoded by the route (same path handling as
    /// /files). Returns PNG bytes, or nil when no thumbnail is available.
    func thumbnail(forSegments segments: [String]) async -> Data? {
        // FileStore validates the untrusted path + returns a URL guaranteed inside the
        // container. A bad path / missing file / directory throws → no thumbnail.
        guard let ref = try? store.file(segments) else { return nil }

        let mtime = (try? ref.url.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate).map { Self.iso.string(from: $0) } ?? ""
        let key = ThumbCache.key(path: ref.url.path, mtime: mtime, size: ref.size)

        if let hit = cache.get(key) {
            switch hit {
            case .image(let d): return d
            case .none:         return nil   // remembered failure — don't regenerate
            }
        }
        if let running = inFlight[key] { return await running.value }   // join in-flight

        let url = ref.url, sz = pointSize, sc = scale
        let task = Task { await Self.generate(url: url, size: sz, scale: sc) }
        inFlight[key] = task
        let data = await task.value
        cache.put(key, data == nil ? .none : .image(data!))
        inFlight[key] = nil
        return data
    }

    private static let iso = ISO8601DateFormatter()

    // Nonisolated + static → runs OFF the actor, so distinct keys generate concurrently.
    private static func generate(url: URL, size: CGSize, scale: CGFloat) async -> Data? {
        let req = QLThumbnailGenerator.Request(
            fileAt: url, size: size, scale: scale, representationTypes: .thumbnail)
        do {
            let rep = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: req)
            return UIImage(cgImage: rep.cgImage).pngData()
        } catch {
            return nil   // QL can't thumbnail this type → caller caches .none → 404
        }
    }
}
