import AppKit
let S = 1024.0
let img = NSImage(size: NSSize(width: S, height: S), flipped: false) { _ in
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSColor(red: 0.13, green: 0.42, blue: 0.95, alpha: 1).setFill(); body.fill()
    body.addClip()
    NSColor.black.setFill()
    let n = NSBezierPath(roundedRect: NSRect(x: 262, y: 560, width: 500, height: 500), xRadius: 110, yRadius: 110); n.fill()
    NSColor.white.setFill()
    NSBezierPath(roundedRect: NSRect(x: 432, y: 300, width: 160, height: 34), xRadius: 17, yRadius: 17).fill()
    return true
}
let dir = CommandLine.arguments[1]
for (n, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    img.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/icon_\(n).png"))
}
