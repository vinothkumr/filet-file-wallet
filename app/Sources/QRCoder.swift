import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins

// QRCoder — turns a connect-URL into a scannable QR CGImage. Returns CGImage (not UIImage)
// so it carries no UIKit and unit-tests standalone; the SwiftUI side wraps it with
// UIImage(cgImage:) + .interpolation(.none).
//
// The classic iOS QR bug is BLUR: CIQRCodeGenerator emits ~1px per module (a tiny image).
// Handing that straight to a view (or scaling with smoothing) blurs the modules until a
// camera can't decode them. So we scale up with a plain CGAffineTransform BEFORE
// rasterizing, then render with CIContext.createCGImage — crisp square modules. Verified
// by decode round-trip in QRCoderTests, not by eye.
enum QRCoder {
    private static let context = CIContext()

    static func cgImage(for string: String, scale: CGFloat = 10) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return context.createCGImage(scaled, from: scaled.extent)
    }
}
