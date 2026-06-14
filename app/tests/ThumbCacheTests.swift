import Foundation

// Durable unit tests for ThumbCache — the pure, deterministic LRU behind ThumbService.
// No QuickLook/UIKit import here, so (like FileStoreTests) it compiles + runs standalone
// on macOS against the REAL ThumbCache.swift. Kept OUTSIDE app/Sources so xcodegen does
// not bundle it.
//
// Run:
//   swiftc app/Sources/Server/ThumbCache.swift app/tests/ThumbCacheTests.swift -o /tmp/tctests && /tmp/tctests
//
// Exit code 0 = all pass. Add a behavior here whenever ThumbCache grows.

@main
struct ThumbCacheTests {
    static var failures = 0
    static func check(_ cond: Bool, _ msg: String) {
        if cond { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
    }

    static func d(_ n: Int) -> Data { Data(count: n) }   // n zero bytes

    static func main() {
        // 1: put an image, get the same bytes back.
        do {
            var c = ThumbCache(budgetBytes: 10_000)
            c.put("a", .image(d(100)))
            check(c.get("a") == .image(d(100)), "put image → get returns same bytes")
        }

        // 2: missing key → nil (a miss, distinct from a cached failure).
        do {
            var c = ThumbCache(budgetBytes: 10_000)
            check(c.get("nope") == nil, "missing key → nil")
        }

        // 3: cached failure → .none (negative entry), distinct from a miss.
        do {
            var c = ThumbCache(budgetBytes: 10_000)
            c.put("x", .none)
            check(c.get("x") == ThumbCache.Entry.none, "cached failure → .none (not a miss)")
            check(c.get("x") != nil, "negative entry is present (not nil)")
        }

        // 4: byte-budget eviction — total cost capped; oldest (LRU) dropped first.
        do {
            var c = ThumbCache(budgetBytes: 250)   // fits two 100-byte images, not three
            c.put("a", .image(d(100)))
            c.put("b", .image(d(100)))
            c.put("c", .image(d(100)))             // pushes total to 300 > 250 → evict LRU "a"
            check(c.get("a") == nil, "eviction: oldest 'a' dropped when budget exceeded")
            check(c.get("b") == .image(d(100)), "eviction: 'b' survives")
            check(c.get("c") == .image(d(100)), "eviction: 'c' survives")
            check(c.totalCost <= 250, "eviction: totalCost within budget")
        }

        // 5: get() touches recency — a recently-read entry outlives an untouched one.
        do {
            var c = ThumbCache(budgetBytes: 250)   // holds two 100-byte images
            c.put("a", .image(d(100)))
            c.put("b", .image(d(100)))
            _ = c.get("a")                         // touch "a" → "b" is now LRU
            c.put("c", .image(d(100)))             // over budget → evict LRU "b", not "a"
            check(c.get("a") != nil, "recency: touched 'a' survives")
            check(c.get("b") == nil, "recency: untouched 'b' evicted")
        }

        // 6: negative entries carry a nominal cost → they DO get evicted (don't pile up).
        do {
            var c = ThumbCache(budgetBytes: 4096)  // one nominal negative fits, not two
            c.put("a", .none)
            c.put("b", .none)                      // 2×4096 > 4096 → evict LRU "a"
            check(c.get("a") == nil, "negative: oldest negative evicted under budget")
            check(c.get("b") == ThumbCache.Entry.none, "negative: newest negative survives")
        }

        // 7: cache key folds in mtime + size → replacing a file (new mtime) misses the
        //    stale thumbnail instead of serving it.
        do {
            let k1 = ThumbCache.key(path: "/Photos/a.jpg", mtime: "2026-01-01T00:00:00Z", size: 100)
            let k2 = ThumbCache.key(path: "/Photos/a.jpg", mtime: "2026-06-14T00:00:00Z", size: 200)
            let kSame = ThumbCache.key(path: "/Photos/a.jpg", mtime: "2026-01-01T00:00:00Z", size: 100)
            check(k1 != k2, "key: different mtime/size → different key (stale thumb missed)")
            check(k1 == kSame, "key: same path+mtime+size → same key (cache hit)")
        }

        if failures == 0 { print("\nALL PASS") }
        else { print("\n\(failures) FAILED"); exit(1) }
    }
}
