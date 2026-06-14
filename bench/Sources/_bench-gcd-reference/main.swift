import Foundation
import GCDWebServers

// Phase 0 spike: does GCDWebServer stream a large upload to disk at constant RAM?
// GCDWebServerFileRequest streams the incoming body straight to a temp file on disk.
// PUT /upload → on completion, move temp file to OUT_PATH.

let outPath = ProcessInfo.processInfo.environment["OUT_PATH"] ?? "/tmp/gcd-upload.bin"
let port = UInt(ProcessInfo.processInfo.environment["PORT"] ?? "8080")!

let server = GCDWebServer()

server.addHandler(forMethod: "PUT", path: "/upload", request: GCDWebServerFileRequest.self) { request -> GCDWebServerResponse? in
    guard let fileReq = request as? GCDWebServerFileRequest else {
        return GCDWebServerResponse(statusCode: 500)
    }
    let tmp = fileReq.temporaryPath
    let size = (try? FileManager.default.attributesOfItem(atPath: tmp)[.size] as? Int) ?? 0
    try? FileManager.default.removeItem(atPath: outPath)
    do {
        try FileManager.default.moveItem(atPath: tmp, toPath: outPath)
    } catch {
        FileHandle.standardError.write("move failed: \(error)\n".data(using: .utf8)!)
        return GCDWebServerResponse(statusCode: 500)
    }
    FileHandle.standardError.write("wrote \(size ?? 0) bytes to \(outPath)\n".data(using: .utf8)!)
    return GCDWebServerResponse(statusCode: 200)
}

server.start(withPort: port, bonjourName: nil)
FileHandle.standardError.write("gcd listening on \(port)\n".data(using: .utf8)!)
RunLoop.main.run()
