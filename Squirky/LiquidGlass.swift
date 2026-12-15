// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

// Preserve the switcher's existing call site with the public SwiftUI
// glass API. Earlier systems keep the switcher's existing HUD treatment.
let hasLiquidGlass: Bool = {
    if #available(macOS 26.0, *) { return true }
    return false
}()

enum GlassVariant { case v11 }

struct LiquidGlassView<Content: View>: View {
    private let cornerRadius: CGFloat
    private let content: Content

    init(variant: GlassVariant, cornerRadius: CGFloat, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
        }
    }
}
