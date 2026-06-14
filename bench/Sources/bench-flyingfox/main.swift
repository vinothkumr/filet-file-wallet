import FlyingFox
import Foundation

// Phase 0 spike: does FlyingFox stream a large upload body to disk at constant RAM?
// POST /upload  → write body to OUT_PATH chunk-by-chunk, never collect whole body.

let outPath = ProcessInfo.processInfo.environment["OUT_PATH"] ?? "/tmp/ff-upload.bin"
let port = UInt16(ProcessInfo.processInfo.environment["PORT"] ?? "8080")!

let server = HTTPServer(port: port)

await server.appendRoute("PUT /upload") { request in
    FileManager.default.createFile(atPath: outPath, contents: nil)
    guard let handle = FileHandle(forWritingAtPath: outPath) else {
        return HTTPResponse(statusCode: .internalServerError)
    }
    defer { try? handle.close() }

    var total = 0
    // Stream the body. If this iterates chunks, RAM stays flat.
    // If FlyingFox buffers internally first, external RSS sampler will reveal it.
    for try await chunk in request.bodySequence {
        let data = Data(chunk)
        try handle.write(contentsOf: data)
        total += data.count
    }
    FileHandle.standardError.write("wrote \(total) bytes to \(outPath)\n".data(using: .utf8)!)
    return HTTPResponse(statusCode: .ok)
}

FileHandle.standardError.write("flyingfox listening on \(port)\n".data(using: .utf8)!)
try await server.run()
