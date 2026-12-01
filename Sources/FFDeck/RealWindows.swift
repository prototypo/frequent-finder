import AppKit
import ApplicationServices

/// Every call of the macOS Accessibility API is here. With it the Deck makes one window in a real app, puts that
/// window in a place on the screen, and brings it to the front. The Deck needs the Accessibility permission for this.
/// The Deck never closes a window and never hides one. See WindowCard.swift.
@MainActor
enum RealWindows {
    /// True when the owner gave the Deck the Accessibility permission.
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Asks macOS to show its question for the Accessibility permission. macOS shows it one time for each build of an
    /// app with no fixed signature; after that the owner gives the permission in System Settings.
    static func askForPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// An app as the Accessibility API knows it. An app that does not answer must not stop the Deck for long.
    private static func app(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 2)
        return app
    }

    private static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    private static func element(_ of: AXUIElement, _ name: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(of, name as CFString, &value) == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func children(_ of: AXUIElement) -> [AXUIElement] { attribute(of, kAXChildrenAttribute) ?? [] }

    static func windows(of pid: pid_t) -> [AXUIElement] { attribute(app(pid), kAXWindowsAttribute) ?? [] }

    /// The window that the app's menus and a new item go to.
    static func mainWindow(of pid: pid_t) -> AXUIElement? {
        element(app(pid), kAXMainWindowAttribute) ?? element(app(pid), kAXFocusedWindowAttribute)
    }

    /// Presses the app's menu item "New Window". Letter case does not count. The item is directly in a menu of the
    /// menu bar: Safari has it in File, iTerm in Shell. False when the app has no such item.
    // ponytail: the English name only, and not an item one level down (Xcode). Add a property for the name when an app needs it.
    static func pressNewWindow(of pid: pid_t) -> Bool {
        guard let bar = element(app(pid), kAXMenuBarAttribute) else { return false }
        for top in children(bar) {
            for menu in children(top) {
                for item in children(menu) where (attribute(item, kAXTitleAttribute) as String?)?.lowercased() == "new window" {
                    // An item that is a menu of its own (Apple's Terminal) makes no window when it is pressed.
                    guard children(item).isEmpty else { return false }
                    return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                }
            }
        }
        return false
    }

    static func isFullScreen(_ window: AXUIElement) -> Bool { attribute(window, "AXFullScreen") ?? false }

    /// A window that is in the Dock comes back.
    static func unminimise(_ window: AXUIElement) {
        if attribute(window, kAXMinimizedAttribute) == true {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
    }

    /// Puts a window in a place. `frame` counts y down from the top of the first screen.
    /// The order is size, position, size: a window at the edge of a screen can refuse the first size. And two times:
    /// a window that changes screens stops at a wrong place on the first pass.
    static func place(_ window: AXUIElement, at frame: CGRect) {
        var point = frame.origin, extent = frame.size
        guard let position = AXValueCreate(.cgPoint, &point), let size = AXValueCreate(.cgSize, &extent) else { return }
        for _ in 0..<2 {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, size)
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, size)
        }
    }

    /// Brings a window in front of the other windows of its app, and makes it the app's main window.
    static func raise(_ window: AXUIElement) {
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    }

    /// True while the app still has this window.
    static func isThere(_ window: AXUIElement, of pid: pid_t) -> Bool {
        windows(of: pid).contains { CFEqual($0, window) }
    }
}
