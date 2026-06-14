import SwiftUI
import UIKit

// ServerController — owns server lifecycle, port binding (8080, +1 until free),
// keep-awake (idle timer), IP display (NetInfo), and the AuthService (Phase 3).
// The HttpServing adapter is injected so tests can pass an in-memory adapter.
@MainActor
final class ServerController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var isStarting = false
    @Published private(set) var boundPort: UInt16?
    @Published private(set) var addresses: [NetAddress] = []
    // Live toggle: while the server runs, flipping this applies the idle-timer change now.
    @Published var keepAwake = true {
        didSet { if isRunning { UIApplication.shared.isIdleTimerDisabled = keepAwake } }
    }
    @Published private(set) var lastError: String?

    // Auth state mirrored for the UI.
    @Published private(set) var pin: String?
    @Published private(set) var pendingDevices: [AuthService.PendingDevice] = []
    @Published private(set) var isLocked = false

    private let makeServer: () -> HttpServing
    private var server: HttpServing?
    private var auth: AuthService?
    private var refreshTask: Task<Void, Never>?

    private static let firstPort: UInt16 = 8080
    private static let maxPortTries = 20

    init(makeServer: @escaping () -> HttpServing = { FlyingFoxServer() }) {
        self.makeServer = makeServer
    }

    func toggle() async {
        if isRunning { await stop() } else { await start() }
    }

    func start() async {
        lastError = nil
        isStarting = true
        defer { isStarting = false }
        let server = makeServer()
        let auth = AuthService()
        let indexHTML = Self.loadWebIndex()

        // --- OPEN routes (no session required). Keep this list short + explicit. ---
        await server.route("GET", "/") { _ in .html(indexHTML) }

        // Vendored static assets (Tailwind + fonts) so the web UI is styled with no internet.
        // Open (needed before login). Serves ONLY bundled resources, looked up by filename.
        await server.route("GET", "/vendor/*") { req in Self.serveVendor(req) }

        await server.route("POST", "/auth/request") { req in
            let pin = Self.parsePin((try? await req.readBody()) ?? Data())
            let ip = req.remoteIP ?? "A device"
            switch await auth.request(pin: pin, ip: ip) {
            case .wrongPin:
                return .json(#"{"error":"wrong_pin"}"#, status: 401)
            case .locked:
                return .json(#"{"error":"locked"}"#, status: 423)
            case .pending(let id):
                return HttpServingResponse.json(#"{"pending":true}"#)
                    .setting(header: "Set-Cookie", Self.cookie("filet_pending", id))
            }
        }

        await server.route("GET", "/auth/status") { req in
            guard let id = req.cookie("filet_pending") else {
                return .json(#"{"state":"unknown"}"#, status: 400)
            }
            switch await auth.status(pendingId: id) {
            case .pending:  return .json(#"{"pending":true}"#)
            case .denied:   return .json(#"{"denied":true}"#, status: 403)
            case .unknown:  return .json(#"{"state":"unknown"}"#, status: 400)
            case .approved(let session):
                return HttpServingResponse.json(#"{"approved":true}"#)
                    .setting(header: "Set-Cookie", Self.cookie("filet_session", session))
            }
        }

        await server.route("POST", "/auth/logout") { req in
            if let token = req.cookie("filet_session") { await auth.logout(session: token) }
            return HttpServingResponse.json(#"{"ok":true}"#)
                .setting(header: "Set-Cookie", "filet_session=; HttpOnly; SameSite=Strict; Path=/; Max-Age=0")
        }

        // --- PROTECTED routes go through this registrar (default-deny). ---
        let store = FileStore.documents()
        let thumbs = ThumbService(store: store)

        await Self.protectedRoute(server, auth, "GET", "/api/ping") { _ in .text("pong") }

        // GET /api/list?path=/Photos → JSON { path, folders[], files[] }
        await Self.protectedRoute(server, auth, "GET", "/api/list") { req in
            let path = req.query["path"] ?? "/"
            do {
                let listing = try store.list(decodedPath: path)
                let data = try JSONEncoder().encode(listing)
                return .json(String(decoding: data, as: UTF8.self))
            } catch let e as FileStore.FileStoreError {
                return Self.fileStoreError(e)
            }
        }

        // GET /files/<path> → stream the file (constant RAM) with Range support.
        await Self.protectedRoute(server, auth, "GET", "/files/*") { req in
            Self.streamFile(store: store, req: req)
        }

        // GET /thumb/<path> → cached thumbnail (image/png) or 404 (→ client shows icon).
        // Same path handling as /files; default-deny via protectedRoute.
        await Self.protectedRoute(server, auth, "GET", "/thumb/*") { req in
            let segs = Self.decodedSegments(req.path, dropping: "thumb")
            guard let png = await thumbs.thumbnail(forSegments: segs) else {
                return .text("no thumbnail", status: 404)
            }
            return HttpServingResponse(status: 200, contentType: "image/png", body: .data(png))
                .setting(header: "Cache-Control", "private, max-age=300")
        }

        // PUT /upload?path=/dest&name=f.bin → raw body streamed to temp → atomic move.
        // One PUT per file (no multipart). Constant RAM: body never held whole.
        await Self.protectedRoute(server, auth, "PUT", "/upload") { req in
            guard let name = req.query["name"], !name.isEmpty else {
                return .json(#"{"error":"missing_name"}"#, status: 400)
            }
            let dest = req.query["path"] ?? "/"
            do {
                let url = try await store.store(dest: dest, name: name) { tmp in
                    try await req.streamBody(to: tmp)
                }
                // Report the final (possibly collision-suffixed) name back to the client.
                let json = String(decoding: try JSONEncoder().encode(["name": url.lastPathComponent]),
                                  as: UTF8.self)
                return .json(json)
            } catch let e as FileStore.FileStoreError {
                return Self.fileStoreError(e)
            } catch {
                return .json(#"{"error":"upload_failed"}"#, status: 500)
            }
        }

        // POST /api/mkdir {path} → create folder (collision → suffix). Returns {"name":<final>}.
        await Self.protectedRoute(server, auth, "POST", "/api/mkdir") { req in
            struct Body: Decodable { let path: String }
            guard let data = try? await req.readBody(),
                  let body = try? JSONDecoder().decode(Body.self, from: data) else {
                return .json(#"{"error":"bad_request"}"#, status: 400)
            }
            do {
                let url = try store.mkdir(body.path)
                let json = String(decoding: try JSONEncoder().encode(["name": url.lastPathComponent]),
                                  as: UTF8.self)
                return .json(json)
            } catch let e as FileStore.FileStoreError {
                return Self.fileStoreError(e)
            } catch {
                return .json(#"{"error":"mkdir_failed"}"#, status: 500)
            }
        }

        // bind 8080, +1 until free
        var port = Self.firstPort
        for _ in 0..<Self.maxPortTries {
            do {
                try await server.start(port: port)
                self.server = server
                self.auth = auth
                boundPort = port
                isRunning = true
                addresses = NetInfo.reachableAddresses()
                pin = await auth.pin
                isLocked = await auth.isLocked
                UIApplication.shared.isIdleTimerDisabled = keepAwake
                startRefreshLoop(auth)
                return
            } catch {
                port &+= 1
            }
        }
        lastError = "Could not bind a port (\(Self.firstPort)–\(port))."
    }

    func stop() async {
        refreshTask?.cancel()
        refreshTask = nil
        await server?.stop()
        server = nil
        auth = nil
        isRunning = false
        boundPort = nil
        addresses = []
        pin = nil
        pendingDevices = []
        isLocked = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: - Auth actions (from native UI)

    func approve(_ id: String) async { await auth?.approve(id); await refreshNow() }
    func deny(_ id: String) async { await auth?.deny(id); await refreshNow() }
    func regeneratePin() async {
        await auth?.regeneratePin()
        pin = await auth?.pin
        isLocked = (await auth?.isLocked) ?? false
    }

    private func refreshNow() async {
        pendingDevices = (await auth?.pendingDevices) ?? []
        isLocked = (await auth?.isLocked) ?? false
    }

    // Poll AuthService so approval prompts + lock state surface promptly in the UI.
    private func startRefreshLoop(_ auth: AuthService) {
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                let devices = await auth.pendingDevices
                let locked = await auth.isLocked
                await MainActor.run {
                    self?.pendingDevices = devices
                    self?.isLocked = locked
                }
                if self == nil { break }
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
    }

    // MARK: - Helpers

    private static func protectedRoute(_ server: HttpServing, _ auth: AuthService,
                                       _ method: String, _ path: String,
                                       _ inner: @escaping HttpServingHandler) async {
        await server.route(method, path) { req in
            guard let token = req.cookie("filet_session"), await auth.validate(session: token) else {
                return .text("unauthorized", status: 401)
            }
            return try await inner(req)
        }
    }

    private nonisolated static func cookie(_ name: String, _ value: String) -> String {
        "\(name)=\(value); HttpOnly; SameSite=Strict; Path=/"
    }

    // MARK: - File download (GET /files/<path>)

    /// Build a streaming response for `/files/<path>`. Sync (no awaits): FileStore is
    /// synchronous and the body is streamed lazily by the adapter, not here.
    /// Split a request path into already-decoded segments, dropping a leading route prefix
    /// ("files" / "thumb"). req.path is percent-ENCODED + standardized by FlyingFox: split
    /// on "/" FIRST, THEN percent-decode each segment — decode-then-split would let an
    /// encoded "%2F" smuggle in a separator and a hidden traversal level (FileStore.resolve
    /// also rejects any segment that still contains "/", as belt-and-braces).
    private nonisolated static func decodedSegments(_ path: String, dropping prefix: String) -> [String] {
        var segs = path.split(separator: "/").map(String.init)   // ["files","Photos","a%20b.jpg"]
        if segs.first == prefix { segs.removeFirst() }
        return segs.map { $0.removingPercentEncoding ?? $0 }
    }

    private nonisolated static func streamFile(store: FileStore, req: HttpServingRequest) -> HttpServingResponse {
        let decoded = decodedSegments(req.path, dropping: "files")

        let ref: FileStore.FileRef
        do { ref = try store.file(decoded) }
        catch let e as FileStore.FileStoreError { return fileStoreError(e) }
        catch { return .text("error", status: 500) }

        let size = ref.size
        let disp = "attachment; filename=\"\(ref.name)\"; filename*=UTF-8''\(rfc5987(ref.name))"

        if let header = req.headers["range"] {
            switch parseRange(header, size: size) {
            case .satisfiable(let lower, let upperInclusive):
                return HttpServingResponse
                    .file(ref.url, contentType: ref.contentType, range: lower..<(upperInclusive + 1), status: 206)
                    .setting(header: "Content-Range", "bytes \(lower)-\(upperInclusive)/\(size)")
                    .setting(header: "Accept-Ranges", "bytes")
                    .setting(header: "Content-Disposition", disp)
            case .unsatisfiable:
                return HttpServingResponse.text("range not satisfiable", status: 416)
                    .setting(header: "Content-Range", "bytes */\(size)")
            case .ignore:
                break   // malformed / unsupported → fall through to a normal 200
            }
        }

        return HttpServingResponse
            .file(ref.url, contentType: ref.contentType, status: 200)
            .setting(header: "Accept-Ranges", "bytes")
            .setting(header: "Content-Disposition", disp)
    }

    private enum RangeOutcome {
        case satisfiable(lower: Int, upperInclusive: Int)   // both inclusive (HTTP semantics)
        case unsatisfiable                                  // start past EOF → 416
        case ignore                                         // malformed/multi/suffix-of-empty → serve 200
    }

    /// Parse a single-range `Range:` header against `size`. HTTP ranges are INCLUSIVE
    /// (`bytes=0-1023` = 1024 bytes); the caller converts to a half-open Range<Int>.
    private nonisolated static func parseRange(_ header: String, size: Int) -> RangeOutcome {
        guard size > 0 else { return .ignore }
        let h = header.trimmingCharacters(in: .whitespaces)
        guard h.hasPrefix("bytes=") else { return .ignore }
        let spec = h.dropFirst("bytes=".count)
        guard !spec.contains(",") else { return .ignore }   // multi-range unsupported → full body
        let parts = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return .ignore }
        let startStr = parts[0].trimmingCharacters(in: .whitespaces)
        let endStr   = parts[1].trimmingCharacters(in: .whitespaces)

        if startStr.isEmpty {
            // suffix form: bytes=-N → last N bytes
            guard let n = Int(endStr), n > 0 else { return .ignore }
            let count = min(n, size)
            return .satisfiable(lower: size - count, upperInclusive: size - 1)
        }
        guard let start = Int(startStr), start >= 0 else { return .ignore }
        if start >= size { return .unsatisfiable }
        if endStr.isEmpty { return .satisfiable(lower: start, upperInclusive: size - 1) }   // bytes=start-
        guard let end = Int(endStr) else { return .ignore }
        if end < start { return .ignore }
        return .satisfiable(lower: start, upperInclusive: min(end, size - 1))
    }

    /// RFC 5987 token for Content-Disposition `filename*` (handles non-ASCII names).
    private nonisolated static func rfc5987(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    private nonisolated static func fileStoreError(_ e: FileStore.FileStoreError) -> HttpServingResponse {
        switch e {
        case .traversal, .escapesRoot:
            return .text("forbidden", status: 403)
        case .notFound, .notAFile, .notADirectory:
            return .text("not found", status: 404)
        }
    }

    private struct PinBody: Decodable { let pin: String }
    private nonisolated static func parsePin(_ data: Data) -> String {
        (try? JSONDecoder().decode(PinBody.self, from: data))?.pin ?? ""
    }

    /// Serve a bundled vendored asset (Tailwind/fonts) by filename. Only ever returns
    /// app-bundle resources (lookup is by name, never a filesystem path), so there is no
    /// traversal surface; we still reject ".." defensively.
    private nonisolated static func serveVendor(_ req: HttpServingRequest) -> HttpServingResponse {
        let name = (req.path.split(separator: "/").last.map(String.init) ?? "")
            .removingPercentEncoding ?? ""
        guard !name.isEmpty, !name.contains("..") else { return .text("not found", status: 404) }
        let ext = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        let url = Bundle.main.url(forResource: base, withExtension: ext)
            ?? Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "vendor")
        guard let url, let data = try? Data(contentsOf: url) else { return .text("not found", status: 404) }
        let type: String
        switch ext.lowercased() {
        case "js":    type = "application/javascript; charset=utf-8"
        case "css":   type = "text/css; charset=utf-8"
        case "woff2": type = "font/woff2"
        case "png":   type = "image/png"
        default:      type = "application/octet-stream"
        }
        return HttpServingResponse(status: 200, contentType: type, body: .data(data))
            .setting(header: "Cache-Control", "public, max-age=31536000, immutable")
    }

    private static func loadWebIndex() -> Data {
        if let url = Bundle.main.url(forResource: "index", withExtension: "html"),
           let data = try? Data(contentsOf: url) {
            return data
        }
        return Data("<!doctype html><h1>Filet</h1><p>index.html missing from app bundle.</p>".utf8)
    }
}
