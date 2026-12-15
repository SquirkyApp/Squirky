import AppKit

@main struct BrandingChecks {
    static func main() throws {
        let image = AppBrand.menuBarIcon()
        precondition(image.isTemplate && image.accessibilityDescription == "Squirky")
        for scale in [1, 2] {
            let width = 20 * scale, height = 18 * scale
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
            NSGraphicsContext.restoreGraphicsState()
            func alpha(_ x: Int, _ y: Int) -> CGFloat {
                bitmap.colorAt(x: x * scale, y: y * scale)!.alphaComponent
            }
            precondition(alpha(0, 0) == 0 && alpha(10, 5) > 0.8)
            precondition(alpha(7, 7) < 0.3 && alpha(12, 7) < 0.5, "Eye and wink should be transparent")
            if let output = CommandLine.arguments.dropFirst().first {
                try bitmap.representation(using: .png, properties: [:])!.write(to:
                    URL(fileURLWithPath: output).appendingPathComponent("squid-\(scale).png"))
            }
        }
        print("PASS: Squirky menu bar template at 1x and 2x")
    }
}
