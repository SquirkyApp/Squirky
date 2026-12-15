//
// Squirky, macOS system utility for managing windows on your Mac.
//
// https://visualgraphx.com
//
// Copyright (C) 2026 VisualGraphX
//
// Previously maintained by VisualGraphX.
// Licensed under GNU General Public License v3.0
// See LICENSE file.
//

import Foundation
import SwiftUI
import AppKit
import ApplicationServices

func debugLog(_ message: String, file: String = #file, line: Int = #line) {
    #if DEBUG
        print("[\(URL(fileURLWithPath: file).lastPathComponent):\(line)] \(message)")
    #endif
}

func axElement(from value: CFTypeRef?) -> AXUIElement? {
    guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
        return nil
    }

    return unsafeBitCast(value, to: AXUIElement.self)
}

func axValue(from value: CFTypeRef?) -> AXValue? {
    guard let value, CFGetTypeID(value) == AXValueGetTypeID() else {
        return nil
    }

    return unsafeBitCast(value, to: AXValue.self)
}

func axValueAsPoint(_ value: CFTypeRef?) -> CGPoint? {
    guard let axValue = axValue(from: value), AXValueGetType(axValue) == .cgPoint else {
        return nil
    }

    var point = CGPoint.zero
    guard AXValueGetValue(axValue, .cgPoint, &point) else {
        return nil
    }

    return point
}

func axValueAsSize(_ value: CFTypeRef?) -> CGSize? {
    guard let axValue = axValue(from: value), AXValueGetType(axValue) == .cgSize else {
        return nil
    }

    var size = CGSize.zero
    guard AXValueGetValue(axValue, .cgSize, &size) else {
        return nil
    }

    return size
}

func copyAXPoint(_ element: AXUIElement, attribute: String) -> CGPoint? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
        return nil
    }

    return axValueAsPoint(value)
}

func copyAXSize(_ element: AXUIElement, attribute: String) -> CGSize? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
        return nil
    }

    return axValueAsSize(value)
}

func runningApplication(from element: AXUIElement) -> NSRunningApplication? {
    var pid: pid_t = 0
    guard AXUIElementGetPid(element, &pid) == .success else {
        return nil
    }

    return NSRunningApplication(processIdentifier: pid)
}

func appIdentity(from element: AXUIElement) -> AppIdentity? {
    runningApplication(from: element).map { AppIdentity(app: $0) }
}

func isElementExcludedFromSnapping(_ element: AXUIElement) -> Bool {
    appSettings.isExcluded(appIdentity: appIdentity(from: element))
}

extension Color {
    init(hex: String, opacity: CGFloat = 1.0) {
        let sanitized = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")

        var value: UInt64 = 0
        Scanner(string: sanitized).scanHexInt64(&value)

        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0

        self.init(.sRGB, red: red, green: green, blue: blue, opacity: Double(opacity))
    }
}

func zoneActiveColor(opacity: CGFloat? = nil) -> Color {
    let appearance = appSettings.zoneAppearance
    let resolvedOpacity = opacity ?? appearance.activeOpacity

    if appearance.useSystemAccent {
        return Color.accentColor.opacity(resolvedOpacity)
    }

    return Color(hex: appearance.activeColorHex, opacity: resolvedOpacity)
}

func zoneInactiveColor(opacity: CGFloat? = nil) -> Color {
    let appearance = appSettings.zoneAppearance
    let resolvedOpacity = opacity ?? appearance.inactiveOpacity
    return Color(hex: appearance.inactiveColorHex, opacity: resolvedOpacity)
}

func zoneBorderColor(opacity: CGFloat = 1.0) -> Color {
    Color(hex: appSettings.zoneAppearance.borderColorHex, opacity: opacity)
}

func zoneNumberColor(opacity: CGFloat = 1.0) -> Color {
    Color(hex: appSettings.zoneAppearance.numberColorHex, opacity: opacity)
}

// Returns a human-readable screen ratio string (e.g. "1/2", "1/3") for a given percentage value.
// Uses a 0.5% tolerance to account for floating-point rounding.
func screenRatioString(for percentage: CGFloat) -> String? {
    // Common screen ratios to check against
    let ratios: [(numerator: Int, denominator: Int)] = [
        (1, 2), (1, 3), (2, 3), (1, 4), (3, 4),
        (1, 5), (2, 5), (3, 5), (4, 5),
        (1, 6), (5, 6),
        (1, 8), (3, 8), (5, 8), (7, 8)
    ]

    let tolerance: CGFloat = 0.005

    for ratio in ratios {
        let expected = CGFloat(ratio.numerator) / CGFloat(ratio.denominator)
        if abs(percentage - expected) < tolerance {
            return "\(ratio.numerator)/\(ratio.denominator)"
        }
    }

    return nil
}

public extension View {
    func modifier<ModifiedContent: View>(@ViewBuilder content: (_ content: Self) -> ModifiedContent) -> ModifiedContent {
        content(self)
    }
}

func makeStableHostingView<Content: View>(rootView: Content) -> NSHostingView<Content> {
    let hostingView = NSHostingView(rootView: rootView)

    if #available(macOS 13.0, *) {
        hostingView.sizingOptions = []
    }

    return hostingView
}

func makeStableHostingContainer<Content: View>(rootView: Content) -> NSView {
    let container = NSView()
    let hostingView = makeStableHostingView(rootView: rootView)

    hostingView.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(hostingView)

    NSLayoutConstraint.activate([
        hostingView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        hostingView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        hostingView.topAnchor.constraint(equalTo: container.topAnchor),
        hostingView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
    ])

    return container
}

func makeStableHostingViewController<Content: View>(rootView: Content) -> NSViewController {
    let controller = NSViewController()
    controller.view = makeStableHostingContainer(rootView: rootView)
    return controller
}

func stabilizeHostingController<Content: View>(_ hostingController: NSHostingController<Content>) {
    if #available(macOS 13.0, *) {
        hostingController.sizingOptions = []
    }
}
