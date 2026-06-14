import Foundation

// Durable unit tests for SessionStore — the pure idle-timeout logic behind AuthService.
// Time is an explicit `now:` parameter (no hidden clock), so expiry is deterministic and
// the type compiles + runs standalone on macOS like the other test files. Kept OUTSIDE
// app/Sources so xcodegen does not bundle it.
//
// Run:
//   swiftc app/Sources/Server/SessionStore.swift app/tests/SessionStoreTests.swift -o /tmp/sstests && /tmp/sstests
//
// Exit 0 = all pass.

@main
struct SessionStoreTests {
    static var failures = 0
    static func check(_ cond: Bool, _ msg: String) {
        if cond { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
    }
    static let t0 = Date(timeIntervalSince1970: 1_000_000)
    static func at(_ secs: TimeInterval) -> Date { t0.addingTimeInterval(secs) }

    static func main() {
        // 1 (tracer): create, then validate within the idle window → valid.
        do {
            var s = SessionStore(idleTimeout: 1800)   // 30 min
            s.create("tok", now: at(0))
            check(s.validate("tok", now: at(60)) == true, "valid 60s after create")
        }

        // 2: unknown token → invalid.
        do {
            var s = SessionStore(idleTimeout: 1800)
            check(s.validate("nope", now: at(0)) == false, "unknown token invalid")
        }
        // 3: idle past the timeout → invalid (and dropped).
        do {
            var s = SessionStore(idleTimeout: 1800)
            s.create("tok", now: at(0))
            check(s.validate("tok", now: at(1801)) == false, "expired after 30m+ idle")
            check(s.count == 0, "expired token dropped from store")
        }
        // 4: SLIDING — activity within the window keeps it alive past the original 30m.
        do {
            var s = SessionStore(idleTimeout: 1800)
            s.create("tok", now: at(0))
            check(s.validate("tok", now: at(1700)) == true, "alive at 1700s (refreshes)")
            check(s.validate("tok", now: at(3400)) == true, "still alive at 3400s — 1700s after last activity")
            check(s.validate("tok", now: at(3400 + 1801)) == false, "expires 30m+ after LAST activity")
        }
        // 5: remove (logout) → invalid.
        do {
            var s = SessionStore(idleTimeout: 1800)
            s.create("tok", now: at(0))
            s.remove("tok")
            check(s.validate("tok", now: at(1)) == false, "removed token invalid")
        }

        if failures == 0 { print("\nALL PASS") } else { print("\n\(failures) FAILED"); exit(1) }
    }
}
