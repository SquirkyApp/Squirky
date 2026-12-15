import AppKit

enum DeskZoneSpanRules {
    static func modifierPressed(named name: String, flags: NSEvent.ModifierFlags) -> Bool {
        switch name {
        case "Shift": return flags.contains(.shift)
        case "Control": return flags.contains(.control)
        case "Command": return flags.contains(.command)
        case "Option": return flags.contains(.option)
        case "Control + Shift": return flags.contains([.control, .shift])
        default: return false
        }
    }

    static func hoverThreshold(_ configured: CGFloat) -> CGFloat {
        configured.isFinite ? min(max(0, configured), 48) : 0
    }
}
