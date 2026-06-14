import Foundation
import FlyingFox

// Production adapter for the HttpServing seam, backed by FlyingFox 0.26.2.
final class FlyingFoxServer: HttpServing, @unchecked Sendable {
    private var server: HTTPServer?
    private var runTask: Task<Void, Never>?
    private var pending: [(method: String, path: String, handler: HttpServingHandler)] = []

    private struct Request: HttpServingRequest {
        let path: String
        let query: [String: String]
        let headers: [String: String]
        let remoteIP: String?
        let body: HTTPBodySequence
        func readBody() async throws -> Data {
            var data = Data()
            for try await chunk in body { data.append(chunk) }   // small bodies only (auth JSON)
            return data
        }
        func streamBody(_ sink: @Sendable (Data) async throws -> Void) async throws {
            // HTTPBodySequence yields the body in chunks straight off the socket for
            // large requests — never materialised whole. Iterate once into the sink.
            for try await chunk in body { try await sink(chunk) }
        }
    }

    func route(_ method: String, _ path: String, _ handler: @escaping HttpServingHandler) async {
        pending.append((method, path, handler))
    }

    func start(port: UInt16) async throws {
        let server = HTTPServer(port: port)
        for r in pending {
            let handler = r.handler
            await server.appendRoute(HTTPRoute(stringLiteral: "\(r.method) \(r.path)")) { req in
                do {
                    var hdrs: [String: String] = [:]
                    for (k, v) in req.headers { hdrs[k.rawValue.lowercased()] = v }
                    var q: [String: String] = [:]
                    for item in req.query { q[item.name] = item.value }
                    let wrapped = Request(
                        path: req.path,
                        query: q,
                        headers: hdrs,
                        remoteIP: nil,                 // FlyingFox peer addr not surfaced; UI degrades to "a device"
                        body: req.bodySequence
                    )
                    let res = try await handler(wrapped)
                    var ffHeaders: [HTTPHeader: String] = [.contentType: res.contentType]
                    for (k, v) in res.headers { ffHeaders[HTTPHeader(rawValue: k)] = v }
                    // Map the library-agnostic body to a FlyingFox HTTPBodySequence.
                    // `.file` streams from disk at constant RAM (4GB target). FlyingFox
                    // derives Content-Length from the sequence's count, so the handler
                    // must NOT set Content-Length itself.
                    let bodySeq: HTTPBodySequence
                    switch res.body {
                    case .data(let d):
                        bodySeq = HTTPBodySequence(data: d)
                    case .file(let url, let range):
                        bodySeq = try HTTPBodySequence(file: url, range: range)
                    }
                    return HTTPResponse(
                        statusCode: HTTPStatusCode(res.status, phrase: ""),
                        headers: ffHeaders,
                        body: bodySeq
                    )
                } catch {
                    return HTTPResponse(statusCode: .internalServerError)
                }
            }
        }
        let task = Task { do { try await server.run() } catch { } }
        do {
            // Throws if the socket cannot be bound (port in use) → caller tries next port.
            try await server.waitUntilListening()
        } catch {
            task.cancel()
            await server.stop()
            throw error
        }
        self.server = server
        self.runTask = task
    }

    func stop() async {
        await server?.stop()
        runTask?.cancel()
        server = nil
        runTask = nil
    }
}
