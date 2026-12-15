import AppKit
import ApplicationServices

func expect(_ value: @autoclosure () -> Bool, _ message: String) {
    precondition(value(), message)
}

expect(DeskDockBadgeValue.decode(error: .success, value: "7" as NSString) == .text("7"), "Numeric badge must remain text; no event-count interpretation")
expect(DeskDockBadgeValue.decode(error: .success, value: "•" as NSString) == .text("•"), "Dot-only badge must survive")
expect(DeskDockBadgeValue.decode(error: .success, value: "!" as NSString) == .text("!"), "Attention badge must survive")
expect(DeskDockBadgeValue.decode(error: .success, value: "١٢" as NSString) == .text("١٢"), "Localized badge digits must be preserved")
expect(DeskDockBadgeValue.decode(error: .success, value: " 9+ " as NSString) == .text(" 9+ "), "Opaque nonempty label must not be rewritten")
expect(DeskDockBadgeValue.decode(error: .success, value: " \n" as NSString) == .none, "Blank label means no badge")
expect(DeskDockBadgeValue.decode(error: .success, value: nil) == .none, "Successful empty value means no badge")
expect(DeskDockBadgeValue.decode(error: .noValue, value: nil) == .none, "Known no-value means no badge")
expect(DeskDockBadgeValue.decode(error: .attributeUnsupported, value: nil) == .unavailable, "Unsupported must not become zero")
expect(DeskDockBadgeValue.decode(error: .cannotComplete, value: nil) == .unavailable, "Timeout must not clear a badge to zero")
expect(DeskDockBadgeValue.decode(error: .invalidUIElement, value: nil) == .unavailable, "Stale Dock element must be unavailable")
expect(DeskDockBadgeValue.decode(error: .success, value: NSNumber(value: 7)) == .unavailable, "Unexpected attribute type must remain unknown")
let reader = DeskDockBadgeReader()
let empty = reader.read(bundleIDs: [])
expect(empty.values.isEmpty && empty.unavailable.isEmpty, "Disabled/empty reader must not need Dock access")
reader.reset()
print("PASS: Dock badge strings, localized/nonnumeric values, absent versus unsupported, timeouts, stale elements, and disabled empty read")
