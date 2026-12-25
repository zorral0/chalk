import AppKit
let a = CommandLine.arguments, images = a.dropFirst(2).compactMap { NSImage(contentsOfFile: $0) }
let h = 1100.0, widths = images.map { $0.size.width / $0.size.height * h }, total = widths.reduce(0, +) + Double(images.count - 1) * 14
let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(total), pixelsHigh: Int(h), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
var x = 0.0
for (i, w) in zip(images, widths) { i.draw(in: NSRect(x: x, y: 0, width: w, height: h)); x += w + 14 }
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
