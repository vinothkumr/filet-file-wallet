import Foundation

// AuthService — sole owner of the model-C auth flow. An `actor` because its mutable
// state (pending map, sessions, attempt counter) is touched by concurrent FlyingFox
// socket handlers AND by the MainActor on the Allow/Deny tap.
//
// Flow: client POSTs PIN → if correct, a pending entry is created (keyed by a
// crypto-random id returned as a cookie). Owner taps Allow on the phone → a session
// token is minted. Client polls /auth/status, receives the session cookie, proceeds.
// Wrong PINs are rate-limited (lock after maxAttempts per server start). A fresh
// AuthService is created on every server start, so all sessions die when the server stops.
actor AuthService {
    struct PendingDevice: Identifiable, Sendable, Equatable {
        let id: String     // crypto-random pending id (also the cookie value)
        let ip: String     // for the approval prompt ("<ip> wants to connect")
    }

    enum RequestOutcome: Sendable {
        case pending(id: String)
        case wrongPin
        case locked
    }

    enum StatusOutcome: Sendable {
        case pending
        case approved(session: String)
        case denied
        case unknown
    }

    private enum PendingState {
        case waiting(ip: String)
        case approved(session: String)
        case denied
    }

    private(set) var pin: String
    private var failed = 0
    private let maxAttempts = 5
    private var pending: [String: PendingState] = [:]
    // Sessions expire after 30 min of INACTIVITY (sliding window); each validate() refreshes.
    // Survives app backgrounding as long as the process/server is alive and within the window
    // (no background entitlement — a killed app/stopped server drops all sessions anyway).
    private var sessions = SessionStore(idleTimeout: 30 * 60)

    init() { pin = Self.makePin() }

    var isLocked: Bool { failed >= maxAttempts }

    var pendingDevices: [PendingDevice] {
        pending.compactMap { id, state in
            if case .waiting(let ip) = state { return PendingDevice(id: id, ip: ip) }
            return nil
        }
    }

    /// Client submits a PIN. Pending/approval is created ONLY on a correct PIN, so a
    /// locked-out attacker can neither guess nor spam approval prompts.
    func request(pin candidate: String, ip: String) -> RequestOutcome {
        if isLocked { return .locked }
        guard candidate == pin else {
            failed += 1
            return .wrongPin
        }
        failed = 0
        let id = Self.token()
        pending[id] = .waiting(ip: ip)
        return .pending(id: id)
    }

    func status(pendingId: String) -> StatusOutcome {
        guard let state = pending[pendingId] else { return .unknown }
        switch state {
        case .waiting:            return .pending
        case .denied:             return .denied
        case .approved(let s):    return .approved(session: s)
        }
    }

    func approve(_ id: String) {
        guard case .waiting = pending[id] else { return }
        let token = Self.token()
        sessions.create(token, now: Date())
        pending[id] = .approved(session: token)
    }

    func deny(_ id: String) {
        guard case .waiting = pending[id] else { return }
        pending[id] = .denied
    }

    func logout(session token: String) {
        sessions.remove(token)
    }

    func validate(session token: String) -> Bool {
        sessions.validate(token, now: Date())
    }

    func regeneratePin() {
        pin = Self.makePin()
        failed = 0
    }

    // Crypto-random (SystemRandomNumberGenerator is CSPRNG-backed on Apple platforms).
    private static func makePin() -> String {
        var rng = SystemRandomNumberGenerator()
        return String(format: "%04d", Int.random(in: 0...9999, using: &rng))
    }

    private static func token() -> String {     // 128-bit hex
        var rng = SystemRandomNumberGenerator()
        let a = UInt64.random(in: .min ... .max, using: &rng)
        let b = UInt64.random(in: .min ... .max, using: &rng)
        return String(format: "%016llx%016llx", a, b)
    }
}
