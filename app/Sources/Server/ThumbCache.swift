import Foundation

// ThumbCache — the pure, deterministic LRU that backs ThumbService. It holds NO iOS
// API (no QuickLook/UIKit), so it compiles + unit-tests standalone (app/tests/ThumbCacheTests.swift)
// and its eviction is exact, not OS-mood-dependent like NSCache. ThumbService wraps it
// inside an actor, so this type is NOT thread-safe on its own (mutating methods).
//
// Swift idiom notes (user is new to Swift):
//  - `struct` with `mutating` methods: value type, but methods that change `self` are
//    marked `mutating`. Held as a `var` inside the ThumbService actor → actor isolation
//    provides the locking, so the struct itself needs none.
//  - `enum Entry` distinguishes a generated thumbnail (.image) from a remembered FAILURE
//    (.none). Caching the failure (a "negative" entry) stops us re-running an expensive
//    QuickLook generation every time the grid scrolls past an unthumbnailable file. A
//    negative entry is given a nominal byte cost so it still counts toward the budget and
//    gets evicted — otherwise zero-cost failures would accumulate forever.
struct ThumbCache {
    enum Entry: Equatable {
        case image(Data)
        case none           // generation failed — remembered so we don't retry it
    }

    private let budgetBytes: Int
    private let negativeCost: Int

    private var store: [String: Entry] = [:]
    // Recency order, least-recently-used FIRST, most-recent LAST. Evict from the front.
    private var order: [String] = []
    private(set) var totalCost = 0

    init(budgetBytes: Int, negativeCost: Int = 4096) {
        self.budgetBytes = budgetBytes
        self.negativeCost = negativeCost
    }

    var count: Int { store.count }

    /// Cache key for a file. Folds in mtime + size so that REPLACING a file at the same
    /// path (new mtime/size) produces a new key → the stale thumbnail is missed and
    /// regenerated, instead of being served for the new contents.
    static func key(path: String, mtime: String, size: Int) -> String {
        "\(path)|\(mtime)|\(size)"
    }

    private func cost(_ e: Entry) -> Int {
        switch e {
        case .image(let d): return d.count
        case .none:         return negativeCost
        }
    }

    mutating func get(_ key: String) -> Entry? {
        guard let e = store[key] else { return nil }
        touch(key)
        return e
    }

    mutating func put(_ key: String, _ entry: Entry) {
        if let old = store[key] { totalCost -= cost(old) }   // replacing → drop old cost
        store[key] = entry
        totalCost += cost(entry)
        touch(key)
        evictToBudget()
    }

    // Move `key` to the most-recently-used position (end of `order`).
    private mutating func touch(_ key: String) {
        if let i = order.firstIndex(of: key) { order.remove(at: i) }
        order.append(key)
    }

    // Drop least-recently-used entries until total cost fits the budget.
    private mutating func evictToBudget() {
        while totalCost > budgetBytes, let lru = order.first {
            order.removeFirst()
            if let e = store.removeValue(forKey: lru) { totalCost -= cost(e) }
        }
    }
}
