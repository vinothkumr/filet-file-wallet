import Foundation

// SessionStore — pure idle-timeout bookkeeping for AuthService sessions. A SLIDING window:
// each successful validate() refreshes the session's last-seen, so an active client stays
// logged in indefinitely, but an idle one expires after `idleTimeout`. Time is passed in
// explicitly (`now:`) — no hidden clock — so expiry is deterministic and unit-testable.
// AuthService (an actor) holds this as a var and feeds it Date(); the struct needs no
// locking of its own.
struct SessionStore {
    private var lastSeen: [String: Date] = [:]
    let idleTimeout: TimeInterval

    init(idleTimeout: TimeInterval) { self.idleTimeout = idleTimeout }

    var count: Int { lastSeen.count }

    mutating func create(_ token: String, now: Date) {
        lastSeen[token] = now
    }

    /// Valid if the token exists and was last seen within `idleTimeout`. On success the
    /// last-seen is refreshed (sliding window); on expiry the token is dropped.
    mutating func validate(_ token: String, now: Date) -> Bool {
        guard let seen = lastSeen[token] else { return false }
        if now.timeIntervalSince(seen) > idleTimeout {
            lastSeen[token] = nil
            return false
        }
        lastSeen[token] = now
        return true
    }

    mutating func remove(_ token: String) {
        lastSeen[token] = nil
    }
}
