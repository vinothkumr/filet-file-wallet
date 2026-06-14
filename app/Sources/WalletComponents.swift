import SwiftUI

// WalletComponents — the brand iconography from design/TOKENS.md, rebuilt as SwiftUI shapes
// so the native app uses the SAME visual system as the web client (no stock SF Symbols for
// files/folders): a stitched wallet brand mark, "pocket" folders, and extension chips.

// Brand mark — the SAME motif as the app icon (design/icon-gen.swift): a document with a
// folded corner peeking out of a stitched leather card-sleeve. Drawn in a 0–100 space
// (y-down, matching the web SVG glyph) so native + web + icon read identically.
struct FiletMark: View {
    var size: CGFloat = 30
    var body: some View {
        Canvas { ctx, sz in
            let s = sz.width / 100
            func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x*s, y: y*s) }
            // document (folded top-right corner), peeking above the sleeve
            var doc = Path()
            doc.move(to: P(30, 9)); doc.addLine(to: P(59, 9)); doc.addLine(to: P(70, 20))
            doc.addLine(to: P(70, 56)); doc.addLine(to: P(30, 56)); doc.closeSubpath()
            ctx.fill(doc, with: .color(.surface))
            var fold = Path(); fold.move(to: P(59, 9)); fold.addLine(to: P(70, 20))
            fold.addLine(to: P(59, 20)); fold.closeSubpath()
            ctx.fill(fold, with: .color(.tanSoft))
            for (i, y) in [16.0, 24, 32].enumerated() {
                var l = Path(); l.move(to: P(36, y)); l.addLine(to: P(i == 0 ? 54 : 62, y))
                ctx.stroke(l, with: .color(.stitch), style: StrokeStyle(lineWidth: 3*s, lineCap: .round))
            }
            // leather sleeve (covers the document's lower part)
            ctx.fill(Path(roundedRect: CGRect(x: 14*s, y: 46*s, width: 72*s, height: 40*s), cornerRadius: 12*s),
                     with: .color(.leather))
            // perimeter stitch
            ctx.stroke(Path(roundedRect: CGRect(x: 20*s, y: 52*s, width: 60*s, height: 28*s), cornerRadius: 8*s),
                       with: .color(.stitch), style: StrokeStyle(lineWidth: 1.5*s, dash: [4*s, 3*s]))
        }
        .frame(width: size, height: size)
    }
}

// Pocket folder: a tan sleeve with a small tab and a soft inner card. Scales to `width`.
struct PocketFolder: View {
    var width: CGFloat = 46
    var body: some View {
        let s = width / 46
        ZStack(alignment: .topLeading) {
            // tab
            UnevenRoundedRectangle(topLeadingRadius: 3 * s, topTrailingRadius: 3 * s, style: .continuous)
                .fill(Color.tan)
                .frame(width: 20 * s, height: 9 * s)
                .offset(x: 3 * s, y: 0)
            // body
            RoundedRectangle(cornerRadius: 8 * s, style: .continuous)
                .fill(Color.tan)
                .frame(width: 46 * s, height: 32 * s)
                .offset(x: 0, y: 6 * s)
            // inner soft card
            RoundedRectangle(cornerRadius: 5 * s, style: .continuous)
                .fill(Color.tanSoft)
                .frame(width: 38 * s, height: 22 * s)
                .offset(x: 4 * s, y: 12 * s)
        }
        .frame(width: 46 * s, height: 38 * s)
    }
}

// Extension chip: rounded square tinted with the file's kind color, 3-letter extension in mono.
struct ExtChip: View {
    let name: String
    let mime: String
    var side: CGFloat = 34

    private var ext: String {
        let e = (name as NSString).pathExtension
        return e.isEmpty ? "—" : String(e.prefix(4)).uppercased()
    }
    var body: some View {
        let kind = FileKind.of(mime: mime, name: name)
        RoundedRectangle(cornerRadius: side * 0.26, style: .continuous)
            .fill(kind.color.opacity(0.12))
            .overlay(
                RoundedRectangle(cornerRadius: side * 0.26, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.05), lineWidth: 1)
            )
            .frame(width: side, height: side)
            .overlay(
                Text(ext)
                    .font(.mono(side * 0.28, weight: .bold))
                    .foregroundColor(kind.color)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .padding(.horizontal, 2)
            )
    }
}

// A small status dot.
struct StatusDot: View {
    var color: Color
    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
    }
}
