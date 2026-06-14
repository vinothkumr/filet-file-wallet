import Foundation

// HttpServing — the seam between the handler core and the HTTP library.
// FlyingFox is the production adapter (see FlyingFoxServer). A later in-memory
// adapter satisfies the same protocol for tests → two adapters = real seam.
//
// Phase 3 grew the surface: requests expose query/headers/cookies/remoteIP and a
// readBody() for small payloads (PIN JSON). The streaming upload body stays a
// separate concern (Phase 5) — readBody() is for small requests only.

// A response body is EITHER an in-memory blob OR a file on disk to be streamed.
// The `.file` case is the constant-RAM download path: the adapter streams it from
// disk in chunks (FlyingFox's HTTPBodySequence(file:range:)) and NEVER loads the
// whole file into memory — mandatory for the 4GB target (ARCHITECTURE §4). The port
// stays library-agnostic; only the adapter knows how to turn `.file` into bytes.
enum HttpServingBody: Sendable {
    case data(Data)
    case file(url: URL, range: Range<Int>?)   // range is half-open byte offsets, nil = whole file
}

struct HttpServingResponse {
    var status: Int
    var contentType: String
    var body: HttpServingBody
    var headers: [String: String] = [:]   // extra response headers (e.g. Set-Cookie)

    static func text(_ s: String, status: Int = 200) -> HttpServingResponse {
        HttpServingResponse(status: status, contentType: "text/plain; charset=utf-8", body: .data(Data(s.utf8)))
    }

    static func html(_ data: Data, status: Int = 200) -> HttpServingResponse {
        HttpServingResponse(status: status, contentType: "text/html; charset=utf-8", body: .data(data))
    }

    static func json(_ s: String, status: Int = 200) -> HttpServingResponse {
        HttpServingResponse(status: status, contentType: "application/json; charset=utf-8", body: .data(Data(s.utf8)))
    }

    /// Stream a file from disk (constant RAM). `range` half-open; nil = whole file.
    /// Caller sets status (200 / 206) + range headers; Content-Length is derived by
    /// the adapter from the byte count, so do NOT set it here.
    static func file(_ url: URL, contentType: String, range: Range<Int>? = nil,
                     status: Int = 200) -> HttpServingResponse {
        HttpServingResponse(status: status, contentType: contentType, body: .file(url: url, range: range))
    }

    func setting(header name: String, _ value: String) -> HttpServingResponse {
        var copy = self
        copy.headers[name] = value
        return copy
    }
}

protocol HttpServingRequest {
    var path: String { get }
    var query: [String: String] { get }
    var headers: [String: String] { get }   // keys lowercased
    var remoteIP: String? { get }
    func readBody() async throws -> Data
    /// Stream the request body in order, one chunk at a time, at constant RAM — the
    /// whole body is NEVER held in memory (the 4GB upload invariant). For SMALL bodies
    /// (PIN JSON) use readBody(); for uploads use this. The two are mutually exclusive:
    /// each consumes the body once.
    func streamBody(_ sink: @Sendable (Data) async throws -> Void) async throws
}

extension HttpServingRequest {
    /// Stream the body straight to a file on disk, then fsync. Convenience for the upload
    /// route's FileStore.store(write:) closure — keeps the chunk pump out of the handler.
    func streamBody(to url: URL) async throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try await streamBody { chunk in try handle.write(contentsOf: chunk) }
        try handle.synchronize()   // flush to disk before the atomic move
    }
}

extension HttpServingRequest {
    /// Parse a named cookie out of the Cookie header.
    func cookie(_ name: String) -> String? {
        guard let raw = headers["cookie"] else { return nil }
        for part in raw.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if kv.count == 2, kv[0] == name { return kv[1] }
        }
        return nil
    }
}

typealias HttpServingHandler = @Sendable (HttpServingRequest) async throws -> HttpServingResponse

protocol HttpServing: AnyObject {
    /// Register a route. Call before `start`.
    func route(_ method: String, _ path: String, _ handler: @escaping HttpServingHandler) async
    /// Bind 0.0.0.0:port and begin serving. Throws if the port cannot be bound.
    func start(port: UInt16) async throws
    func stop() async
}
