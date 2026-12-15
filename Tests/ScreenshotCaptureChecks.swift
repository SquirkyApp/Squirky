import AppKit
import ScreenCaptureKit

func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}

@main struct ScreenshotCaptureChecks {
    static func main() {
        let width = 400, height = 200
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
        let image = context.makeImage()!
        let crop = DeskScreenshotCapture.crop(image: image,
            selection: NSRect(x: 20, y: 10, width: 80, height: 40), viewSize: NSSize(width: 200, height: 100))!
        require(crop.width == 160 && crop.height == 80, "Retina capture must preserve original pixel density")
        let top = DeskScreenshotCapture.crop(image: image,
            selection: NSRect(x: 10, y: 75, width: 30, height: 20), viewSize: NSSize(width: 200, height: 100))!
        let bottom = DeskScreenshotCapture.crop(image: image,
            selection: NSRect(x: 10, y: 5, width: 30, height: 20), viewSize: NSSize(width: 200, height: 100))!
        let topColor = NSBitmapImageRep(cgImage: top).colorAt(x: 10, y: 10)!.usingColorSpace(.deviceRGB)!
        let bottomColor = NSBitmapImageRep(cgImage: bottom).colorAt(x: 10, y: 10)!.usingColorSpace(.deviceRGB)!
        require(topColor.redComponent > 0.9 && bottomColor.blueComponent > 0.9,
                "Bottom-left display coordinates must crop the correct top-left CGImage pixels")
        let clipped = DeskScreenshotCapture.crop(image: image,
            selection: NSRect(x: -20, y: -10, width: 40, height: 20), viewSize: NSSize(width: 200, height: 100))!
        require(clipped.width == 40 && clipped.height == 20, "Selection must clip to the display")
        require(DeskScreenshotCapture.crop(image: image, selection: .zero,
            viewSize: NSSize(width: 200, height: 100)) == nil, "Empty drag must not capture")
        require(DeskScreenshotCapture.crop(image: image, selection: NSRect(x: 300, y: 0, width: 50, height: 50),
            viewSize: NSSize(width: 200, height: 100)) == nil, "Off-display selection must not capture")
        require(DeskScreenshotCapture.crop(image: image, selection: NSRect(x: 0, y: 0, width: 50, height: 50),
            viewSize: .zero) == nil, "Zero display size must not divide by zero")
        print("Screenshot capture geometry checks passed")
    }
}
