import Foundation
import CoreImage

// Durable unit tests for QRCoder. The point of these is the ROUND-TRIP: a QR can render
// and still be unscannable (too small / blurry / low contrast). So instead of eyeballing,
// we decode the generated image back with CIDetector and assert the payload survives.
// CoreImage is on macOS, so this compiles + runs standalone like the other test files.
//
// Run:
//   swiftc app/Sources/QRCoder.swift app/tests/QRCoderTests.swift -o /tmp/qrtests && /tmp/qrtests
//
// Exit 0 = all pass.

@main
struct QRCoderTests {
    static var failures = 0
    static func check(_ cond: Bool, _ msg: String) {
        if cond { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
    }

    /// Decode a QR CGImage back to its payload string (nil if no QR detected).
    static func decode(_ cg: CGImage) -> String? {
        let ci = CIImage(cgImage: cg)
        let det = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                             options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let feats = det?.features(in: ci) ?? []
        return (feats.first as? CIQRCodeFeature)?.messageString
    }

    static func main() {
        // 1 (tracer): a generated QR round-trips back to the exact URL.
        do {
            let url = "http://192.168.1.33:8080"
            guard let cg = QRCoder.cgImage(for: url) else {
                print("  FAIL tracer — cgImage returned nil"); failures += 1; finish(); return
            }
            check(decode(cg) == url, "QR round-trips to the input URL")
        }
        // 2: a different, longer URL also round-trips (more modules → blur risk if mis-scaled).
        do {
            let url = "http://172.20.10.1:8081"
            if let cg = QRCoder.cgImage(for: url) {
                check(decode(cg) == url, "longer hotspot URL round-trips")
            } else { print("  FAIL longer url — nil"); failures += 1 }
        }
        finish()
    }

    static func finish() {
        if failures == 0 { print("\nALL PASS") } else { print("\n\(failures) FAILED"); exit(1) }
    }
}
