import AppKit
import CoreGraphics
import UniformTypeIdentifiers

let S = 1024
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func c(_ hex: Int,_ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex>>16)&0xFF)/255, green: CGFloat((hex>>8)&0xFF)/255, blue: CGFloat(hex&0xFF)/255, alpha: a)
}
func rrect(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ r: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x:x,y:y,width:w,height:h), cornerWidth:r, cornerHeight:r, transform:nil)
}
// vertical gradient fill clipped to a path (top color → bottom color)
func grad(_ path: CGPath,_ rect: CGRect,_ top: Int,_ bot: Int) {
    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    let g = CGGradient(colorsSpace: cs, colors: [c(top), c(bot)] as CFArray, locations: [0,1])!
    ctx.drawLinearGradient(g, start: CGPoint(x:0,y:rect.maxY), end: CGPoint(x:0,y:rect.minY), options: [])
    ctx.restoreGState()
}
// soft drop shadow for a path
func shadow(_ path: CGPath,_ dy: CGFloat,_ blur: CGFloat,_ alpha: CGFloat) {
    ctx.saveGState(); ctx.setShadow(offset: CGSize(width:0,height:-dy), blur: blur, color: c(0x3C2814, alpha))
    ctx.addPath(path); ctx.setFillColor(c(0x000000)); ctx.fillPath(); ctx.restoreGState()
}

// background — warm radial glow over a soft gradient
ctx.drawLinearGradient(CGGradient(colorsSpace: cs, colors: [c(0xF7F2EA), c(0xE6D9C5)] as CFArray, locations: [0,1])!,
                       start: CGPoint(x:0,y:S), end: CGPoint(x:0,y:0), options: [])
ctx.drawRadialGradient(CGGradient(colorsSpace: cs, colors: [c(0xFFFDF8,0.9), c(0xFFFDF8,0)] as CFArray, locations: [0,1])!,
                       startCenter: CGPoint(x:512,y:560), startRadius: 0,
                       endCenter: CGPoint(x:512,y:560), endRadius: 460, options: [])

// ---- DOCUMENT peeking (behind the wallet front) ----
let dx: CGFloat = 350, dw: CGFloat = 324, dBot: CGFloat = 470, dTop: CGFloat = 856, fold: CGFloat = 86, dr: CGFloat = 24
let doc = CGMutablePath()
doc.move(to: CGPoint(x: dx, y: dBot+dr))
doc.addArc(tangent1End: CGPoint(x: dx, y: dTop), tangent2End: CGPoint(x: dx+dr, y: dTop), radius: dr)
doc.addLine(to: CGPoint(x: dx+dw-fold, y: dTop))
doc.addLine(to: CGPoint(x: dx+dw, y: dTop-fold))
doc.addLine(to: CGPoint(x: dx+dw, y: dBot+dr))
doc.addArc(tangent1End: CGPoint(x: dx+dw, y: dBot), tangent2End: CGPoint(x: dx+dw-dr, y: dBot), radius: dr)
doc.addLine(to: CGPoint(x: dx+dr, y: dBot))
doc.addArc(tangent1End: CGPoint(x: dx, y: dBot), tangent2End: CGPoint(x: dx, y: dBot+dr), radius: dr)
doc.closeSubpath()
shadow(doc, 10, 26, 0.20)
grad(doc, CGRect(x:dx,y:dBot,width:dw,height:dTop-dBot), 0xFFFFFF, 0xF1E7D6)
// folded corner
let ear = CGMutablePath()
ear.move(to: CGPoint(x: dx+dw-fold, y: dTop)); ear.addLine(to: CGPoint(x: dx+dw, y: dTop-fold))
ear.addLine(to: CGPoint(x: dx+dw-fold, y: dTop-fold)); ear.closeSubpath()
ctx.addPath(ear); ctx.setFillColor(c(0xE7C9A8)); ctx.fillPath()
// text lines (visible region only, above wallet mouth ~600)
ctx.setStrokeColor(c(0xCBB088)); ctx.setLineCap(.round); ctx.setLineWidth(15)
for (i,y) in [CGFloat(798),748,698].enumerated() {
    let rx = (i==0) ? dx+dw-fold-26 : dx+dw-40
    ctx.move(to: CGPoint(x: dx+40,y:y)); ctx.addLine(to: CGPoint(x: rx,y:y)); ctx.strokePath()
}

// ---- WALLET front (card sleeve) ----
let wx: CGFloat = 196, ww: CGFloat = 632, wBot: CGFloat = 250, wTop: CGFloat = 612, wr: CGFloat = 96
let wallet = rrect(wx, wBot, ww, wTop-wBot, wr)
shadow(wallet, 14, 34, 0.26)
grad(wallet, CGRect(x:wx,y:wBot,width:ww,height:wTop-wBot), 0x9A6A48, 0x6E462F)   // leather sheen top→deep
// mouth highlight (thin lighter band just under the top edge)
ctx.saveGState(); ctx.addPath(wallet); ctx.clip()
ctx.setFillColor(c(0xB07C56,0.55)); ctx.fill(CGRect(x:wx, y:wTop-26, width:ww, height:26)); ctx.restoreGState()
// full-perimeter stitch
ctx.setStrokeColor(c(0xDCC39A)); ctx.setLineWidth(7); ctx.setLineDash(phase:0, lengths:[18,14])
ctx.addPath(rrect(wx+34, wBot+34, ww-68, (wTop-wBot)-68, wr-30)); ctx.strokePath()
ctx.setLineDash(phase:0, lengths:[])

let img = ctx.makeImage()!
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
print("wrote \(url.path)")
