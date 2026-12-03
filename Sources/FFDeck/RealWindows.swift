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

    /// An app that does not answer must not stop the Deck for long. A time limit on one element is for that element
    /// only; the limit on the system-wide element is for every call of this process, also those on a window or a menu.
    private static let timeLimit: Void = { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 2) }()

    /// An app as the Accessibility API knows it.
    private static func app(_ pid: pid_t) -> AXUIElement {
        _ = timeLimit
        return AXUIElementCreateApplication(pid)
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

    /// The window's frame. It counts y down from the top of the first screen, as the window server does.
    private static func frame(of window: AXUIElement) -> CGRect? {
        var position: CFTypeRef?, size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point), AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: point, size: extent)
    }

    /// The window's number in the window server's list: the front-most window of this app with the same frame.
    // ponytail: found by its frame, because the public API gives a window no number. Two windows of one app in the
    // same place give the front one; that is the right one after a raise.
    static func number(of window: AXUIElement, pid: pid_t) -> CGWindowID? {
        guard let frame = frame(of: window) else { return nil }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in list where (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid && (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 {
            guard let bounds = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { continue }
            if abs(bounds.minX - frame.minX) <= 1, abs(bounds.minY - frame.minY) <= 1, abs(bounds.width - frame.width) <= 1, abs(bounds.height - frame.height) <= 1 {
                return (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value
            }
        }
        return nil
    }

    /// One window that the Deck watches, and what to do when it closes.
    private final class Watch {
        let pid: pid_t
        let observer: AXObserver
        let gone: @MainActor () -> Void
        init(pid: pid_t, observer: AXObserver, gone: @escaping @MainActor () -> Void) {
            self.pid = pid
            self.observer = observer
            self.gone = gone
        }
    }

    private static var watches: [ObjectIdentifier: Watch] = [:]

    /// Calls `gone` one time when the window closes. An app that quits does not always say that its windows closed:
    /// see `unwatch`.
    static func watch(_ window: AXUIElement, of pid: pid_t, gone: @escaping @MainActor () -> Void) {
        var made: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            // The observer is on the main run loop, so this is the main thread.
            MainActor.assumeIsolated { RealWindows.closed(ObjectIdentifier(Unmanaged<Watch>.fromOpaque(context).takeUnretainedValue())) }
        }
        guard AXObserverCreate(pid, callback, &made) == .success, let observer = made else { return }
        let watch = Watch(pid: pid, observer: observer, gone: gone)
        guard AXObserverAddNotification(observer, window, kAXUIElementDestroyedNotification as CFString, Unmanaged.passUnretained(watch).toOpaque()) == .success else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        // The list keeps the watch alive for the callback.
        watches[ObjectIdentifier(watch)] = watch
    }

    private static func closed(_ id: ObjectIdentifier) {
        guard let watch = stop(id) else { return }
        watch.gone()
    }

    private static func stop(_ id: ObjectIdentifier) -> Watch? {
        guard let watch = watches.removeValue(forKey: id) else { return nil }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(watch.observer), .commonModes)
        return watch
    }

    /// The app quit: the Deck stops the watch of its windows. `gone` is not called.
    static func unwatch(_ pid: pid_t) {
        for (id, watch) in watches where watch.pid == pid { _ = stop(id) }
    }
}
