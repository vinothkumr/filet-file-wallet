import SwiftUI

// Theme — the shared wallet design tokens from design/TOKENS.md, so the native app reads
// as the SAME product as the browser UI. Colors are hardcoded hex (not system semantic):
// the brand is a warm light palette and we want it identical in light/dark, matching the
// (light-only) web client. The app pins .preferredColorScheme(.light) for consistency.
//
// Type: TOKENS specifies Hanken Grotesk + JetBrains Mono. Neither is bundled, so per the
// brief we substitute the system font (SF Pro) and the system monospaced design — metrics
// are close. Mono is used for technical values (IP, port, PIN, sizes, dates).

extension Color {
    init(hex: String) {
        let s = Scanner(string: hex.hasPrefix("#") ? String(hex.dropFirst()) : hex)
        var v: UInt64 = 0
        s.scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let b = Double(v & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }

    // Wallet palette (light primary)
    static let paper       = Color(hex: "F6F1E8")
    static let canvas      = Color(hex: "E7DDCD")
    static let surface     = Color(hex: "FFFDF9")
    static let tree        = Color(hex: "F0E8DA")
    static let ink         = Color(hex: "2B2722")
    static let muted       = Color(hex: "8C8275")
    static let faint       = Color(hex: "A99D8A")
    static let line        = Color(hex: "E3DAC9")
    static let hair        = Color(hex: "ECE4D4")
    static let leather     = Color(hex: "8A5A3C")
    static let leatherDeep = Color(hex: "6F4730")
    static let tan         = Color(hex: "C98A5E")
    static let tanSoft     = Color(hex: "E7C9A8")
    static let stitch      = Color(hex: "CBB088")
    static let tint        = Color(hex: "F1E6D4")
    static let good        = Color(hex: "5F7F53")
    static let bad         = Color(hex: "A8432F")
    static let amber       = Color(hex: "B07A2E")
}

// File "kind" → extension-chip color, mirroring the web client's kindOf().
enum FileKind {
    case image, video, pdf, doc, archive, design, disk

    static func of(mime: String, name: String) -> FileKind {
        let ext = (name as NSString).pathExtension.lowercased()
        if mime.hasPrefix("image/") { return .image }
        if mime.hasPrefix("video/") { return .video }
        if mime == "application/pdf" || ext == "pdf" { return .pdf }
        if ["zip", "gz", "tar", "rar", "7z"].contains(ext) { return .archive }
        if ["fig", "sketch", "psd", "ai", "xd"].contains(ext) { return .design }
        if ["dmg", "iso", "img"].contains(ext) { return .disk }
        return .doc
    }

    var color: Color {
        switch self {
        case .image:   return Color(hex: "B07A2E")
        case .video:   return Color(hex: "B35A3C")
        case .pdf:     return Color(hex: "A23B2E")
        case .doc:     return Color(hex: "5B6B7A")
        case .archive: return Color(hex: "8A6A3C")
        case .design:  return Color(hex: "7D5A86")
        case .disk:    return Color(hex: "4F7A82")
        }
    }
}

extension Font {
    static let display = Font.system(size: 26, weight: .heavy)
    static let titleXL = Font.system(size: 21, weight: .heavy)
    static let section = Font.system(size: 18, weight: .heavy)
    static func mono(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

// Surface card background used across rows/sections.
struct CardBackground: ViewModifier {
    var fill: Color = .surface
    var stroke: Color = .line
    var radius: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(stroke, lineWidth: 1))
    }
}

extension View {
    func card(fill: Color = .surface, stroke: Color = .line, radius: CGFloat = 14) -> some View {
        modifier(CardBackground(fill: fill, stroke: stroke, radius: radius))
    }
}
