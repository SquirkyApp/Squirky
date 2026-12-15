import Foundation

@main
struct ScreenUtilitiesChecks {
    static func main() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let top = CGPoint(x: 120, y: 330)
        let bottom = CGPoint(x: 340, y: 180)
        let rect = DeskRulerGeometry.rectangle(top, bottom, in: screen)
        precondition(rect == CGRect(x: 120, y: 180, width: 220, height: 150))
        precondition(DeskRulerGeometry.rectangle(bottom, top, in: screen) == rect)
        precondition(DeskRulerGeometry.label(rect, scale: 2) == "220 × 150 pt   ·   440 × 300 px")
        let edge = DeskRulerGeometry.rectangle(CGPoint(x: -35, y: 5000), CGPoint(x: 1800, y: -10), in: screen)
        precondition(edge == screen)
        let single = DeskRulerGeometry.rectangle(top, top, in: screen)
        precondition(single.isEmpty)
        let above = CGRect(x: -1900, y: 800, width: 1600, height: 900)
        let line = DeskRulerGeometry.rectangle(CGPoint(x: -1700, y: 812), CGPoint(x: -743, y: 812), in: above)
        precondition(DeskRulerGeometry.label(line, scale: 1) == "957 × 0 pt   ·   957 × 0 px")
        print("Screen utilities passed: reversed drag, bounds, 1×/2× backing scales and offset display geometry.")
    }
}
