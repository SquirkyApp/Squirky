// The plugin list requires 28 and 56 pixel PNGs. Action glyphs use SVG.
import AppKit
for scale in [1, 2] {
    let side = 28 * scale
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    NSColor(srgbRed: 0.07, green: 0.10, blue: 0.18, alpha: 1).setFill()
    NSBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 28, height: 28), xRadius: 6, yRadius: 6).fill()
    let zones = [(4, 5, 6, 18), (12, 15, 12, 8), (12, 5, 12, 8)]
    for (index, zone) in zones.enumerated() {
        [NSColor.cyan, NSColor.white, NSColor.systemBlue][index].setFill()
        NSBezierPath(roundedRect: CGRect(x: zone.0, y: zone.1, width: zone.2, height: zone.3),
                     xRadius: 1.5, yRadius: 1.5).fill()
    }
    NSGraphicsContext.current = nil
    let path = CommandLine.arguments[1] + (scale == 1 ? ".png" : "@2x.png")
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
