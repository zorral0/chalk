// Draws the app icon: three chalked lanes from above, bending into an open C with a staggered start. Run with: swift tools/icon.swift <out.png>
import AppKit
let n = 1024.0
let c = CGContext(data: nil, width: Int(n), height: Int(n), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ h: UInt32, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: a) }

/// The same dice every time, so the same picture comes out.
struct Dice: RandomNumberGenerator {
    var s: UInt64 = 7
    mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; var x = s; x ^= x >> 33; x = x &* 0xff51afd7ed558ccd; return x ^ x >> 33 }
}
var dice = Dice()
func any(_ a: Double, _ b: Double) -> Double { Double.random(in: a...b, using: &dice) }

// The track: deep green, lit from the top left, with crumbs of rubber.
c.drawRadialGradient(CGGradient(colorsSpace: nil, colors: [color(0x15734C), color(0x0A4C31), color(0x062E1F)] as CFArray, locations: [0, 0.55, 1])!, startCenter: CGPoint(x: 330, y: 760), startRadius: 0, endCenter: CGPoint(x: 420, y: 600), endRadius: 900, options: .drawsAfterEndLocation)
for _ in 0..<26000 {
    let r = any(1.4, 4.2)
    c.setFillColor(any(0, 1) < 0.5 ? color(0xBFF5D8, any(0.02, 0.08)) : color(0x00150B, any(0.04, 0.16)))
    c.fillEllipse(in: CGRect(x: any(0, n), y: any(0, n), width: r, height: r))
}

/// Chalk skips the low spots in the rubber.
func grain(_ side: Int, _ bare: UInt64, _ thin: UInt64) -> CGImage {
    let spots = (0..<side * side).map { _ -> UInt8 in let r = dice.next() & 255; return r < bare ? 70 : r < thin ? 190 : 255 }
    return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: CGDataProvider(data: Data(spots) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}
let all = CGRect(x: 0, y: 0, width: n, height: n)
c.clip(to: all, mask: grain(1024, 12, 44))
c.clip(to: all, mask: grain(512, 5, 20))

/// One lane, starting at an angle, around the bend and off down the straight. Drawn as many thin strokes, so it streaks and frays along the way it was pulled.
func lane(_ r: Double, from start: Double, _ hex: UInt32) {
    let half = 42.0
    func line(_ off: Double, _ late: Double) {
        let p = CGMutablePath()
        p.addArc(center: .zero, radius: r + off, startAngle: start + late / r, endAngle: .pi * 1.5, clockwise: false)
        p.addLine(to: CGPoint(x: 1500, y: -r - off))
        c.addPath(p); c.strokePath()
    }
    c.setLineDash(phase: 0, lengths: [])
    c.setStrokeColor(color(hex, 0.9)); c.setLineWidth(half * 2 - 5); line(0, 4)
    for off in stride(from: -half, through: half, by: 1.6) {
        let edge = abs(off) > half - 3
        c.setStrokeColor(color(hex, any(0.3, 0.85))); c.setLineWidth(any(1.6, 3.6))
        c.setLineDash(phase: any(0, 400), lengths: edge ? [any(30, 160), any(3, 14), any(12, 70), any(3, 18)] : [any(60, 420), any(4, 40), any(30, 260), any(2, 18)])
        line(off, any(-2, 5))
    }
}
c.translateBy(x: 490, y: 500); c.rotate(by: 0.24)
lane(136, from: 0.84, 0xFAFCF5)
lane(272, from: 0.59, 0x47E39B)
lane(408, from: 0.34, 0xFAFCF5)
let png = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
