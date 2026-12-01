import AppKit
import FFCore
import SwiftUI

// A position of a project's application card can hold a real app: an app on the Mac that is not a part of the Deck.
// macOS does not let one app draw the window of a different app inside itself. So the Deck makes one window of the
// real app for the project, puts it in the card's place, and is the background behind it: the Deck's overlay goes
// down to the level of normal windows, and the real window comes in front of it. That is the window card.
// The owner is responsible for the windows: the Deck never closes one, never hides one, and moves only the project's
// window of the position that shows.

/// Why a window card cannot show. The text is for the owner.
struct WindowProblem: Error {
    let text: String
    /// The app has the item that the owner asked for: the item must not open a second time.
    var itemIsOpen = false
}

extension DeckModel {
    /// The name of the real app that shows now, as the owner wrote it. Nil when no window card shows.
    var shownRealApp: String? {
        if case .app(.real(let name)) = below { name } else { nil }
    }

    /// A window card shows: a real app has the keys, and the Deck is its background.
    var showsWindow: Bool { shownRealApp != nil }

    /// A window card can come in front now: the Deck is on the screen, and nothing of the Deck is open over the
    /// cards. The Deck waits for an app and for a window; in that time the owner can hide the Deck or open the
    /// Lightbox. A real app must never come in front of what the owner went to.
    var canShowWindow: Bool { overlayShows() && lightbox == nil && !bigBoard && searchText == nil }

    /// The key of a project's window in `heldWindows`.
    func windowKey(_ card: ProjectCard, _ app: String) -> String { card.name.lowercased() + "/" + app.lowercased() }

    /// The project's window of the window card that shows.
    var shownWindow: (pid: pid_t, window: AXUIElement)? {
        guard let card, let app = shownRealApp else { return nil }
        return heldWindows[windowKey(card, app)]
    }

    /// Goes to the window card of a real app: the app runs, the project has its window, and the window shows in the
    /// card's place with the keys. What cannot be done leaves the owner where they are, with the reason.
    /// The Deck waits for an app that starts, so the work goes on after this returns.
    ///
    /// With an `item` (a row of a card, or a link in its text, that this app opens), the item opens in the project's
    /// window. The owner asked for the item: when the window card cannot show, the reason is kept and `outside`
    /// opens the item as the Deck did before it had window cards.
    func showWindow(_ app: DeckApp, opening item: String? = nil, else outside: @escaping () -> Void = {}) {
        guard let card, card.isProject, case .real(let name) = app else { return outside() }
        guard !startsWindow else { return }
        guard RealWindows.isTrusted else {
            error = "The Deck needs the Accessibility permission to show \(name). Give it in System Settings > Privacy & Security > Accessibility, then go to \(name) again."
            // For an item the Deck does not ask macOS: only the arrow to the position asks.
            if item != nil { return outside() }
            // The overlay covers a question of macOS, so the Deck hides before it asks.
            hide()
            RealWindows.askForPermission()
            return
        }
        guard let url = RealApps.url(named: name), let bundleID = Bundle(url: url)?.bundleIdentifier else {
            error = "No app with the name \(name) is on this Mac."
            return outside()
        }
        error = nil
        startsWindow = true
        let from = below
        Task {
            defer { startsWindow = false }
            do {
                let held = try await projectWindow(of: card, app: name, at: url, bundleID: bundleID, opening: item)
                // The owner went to a different place while the Deck waited, or hid the Deck: nothing shows.
                // The Deck keeps the window for the next visit.
                guard self.card?.name == card.name, below == from, canShowWindow else { return }
                // The window is in the card's place before the overlay goes down, so the owner sees no jump.
                RealWindows.place(held.window, at: WindowPlace.window(onScreen: screenFrame(), primaryHeight: NSScreen.screens[0].frame.height))
                // `below` first: the Deck hides when its overlay loses the keys, but not while a window card shows.
                below = .app(app)
                overlay(true)
                RealWindows.raise(held.window)
                NSRunningApplication(processIdentifier: held.pid)?.activate()
            } catch let problem as WindowProblem {
                if item == nil {
                    if self.card?.name == card.name, below == from { error = problem.text }
                } else if problem.itemIsOpen {
                    // The app has the item. It comes to the front as it is, and the Deck hides: as before window cards.
                    error = problem.text
                    try? Launcher.open("-b", bundleID)
                    hide()
                } else {
                    error = problem.text
                    outside()
                }
            } catch {}
        }
    }

    /// The project's window of a real app: the one that the Deck holds, or a new one. Starts the app when it does not run.
    /// With an item, the app opens the item in the background, and the window that has it is the project's window.
    private func projectWindow(of card: ProjectCard, app name: String, at url: URL, bundleID: String, opening item: String?) async throws -> (pid: pid_t, window: AXUIElement) {
        func running() -> NSRunningApplication? {
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { $0.isFinishedLaunching }
        }
        var started = false
        if running() == nil {
            started = true
            // In the background: the Deck keeps the keys until the window is ready.
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        }
        guard let pid = await wait(15, for: { running()?.processIdentifier }) else { throw WindowProblem(text: "\(name) did not start in time.") }
        let key = windowKey(card, name)
        var window = heldWindows[key].flatMap { $0.pid == pid && RealWindows.isThere($0.window, of: pid) ? $0.window : nil }
        if window == nil {
            heldWindows[key] = nil
            if started {
                // An app that starts makes its first window by itself, or brings back the windows of its last run.
                // Exactly one window, after the app had time to bring back more: the Deck takes it and makes no second one.
                if await wait(3, for: { RealWindows.windows(of: pid).isEmpty ? nil : true }) != nil {
                    try? await Task.sleep(for: .seconds(1))
                    let first = RealWindows.windows(of: pid)
                    if first.count == 1 { window = first[0] }
                }
            }
            if window == nil {
                let before = RealWindows.windows(of: pid)
                if RealWindows.pressNewWindow(of: pid) {
                    // The one window that was not there before is the project's window.
                    window = await wait(5) {
                        let new = RealWindows.windows(of: pid).filter { window in !before.contains { CFEqual($0, window) } }
                        return new.count == 1 ? new[0] : nil
                    }
                } else if item == nil {
                    throw WindowProblem(text: "\(name) has no menu item “New Window”, so the Deck cannot make a window for it. Open a row of the project card that \(name) opens: that gives it a window.")
                }
                // With an item, an app that makes no empty window gets its window from the item.
            }
        }
        let fullScreen = "The \(name) window of \(card.name) is full screen. Take it out of full screen, then go to \(name) again."
        if let item {
            let before = RealWindows.mainWindow(of: pid)
            if let window {
                guard !RealWindows.isFullScreen(window) else { throw WindowProblem(text: fullScreen) }
                // An app opens an item in its main window, or makes a window for it that is then its main window.
                RealWindows.unminimise(window)
                RealWindows.raise(window)
            }
            // In the background: the Deck keeps the keys until the window is ready.
            do { try Launcher.open("-g", "-b", bundleID, item) } catch { throw WindowProblem(text: "\(error)") }
            let main: AXUIElement?
            if window != nil {
                // The main window was the project's own. The item is in it, or in a new window that is now the main one.
                // ponytail: a fixed pause for the app to take the item. An app slower than this gives the project's
                // old window, which is the project's too.
                try? await Task.sleep(for: .milliseconds(500))
                main = await wait(started ? 15 : 3, for: { RealWindows.mainWindow(of: pid) })
            } else {
                // The Deck has no window of this app for the project, so the main window from before is the owner's.
                // Only a main window that is a different one has the item. The Deck never takes the old one.
                main = await wait(started ? 15 : 3) {
                    RealWindows.mainWindow(of: pid).flatMap { now in before.map { CFEqual($0, now) } == true ? nil : now }
                }
            }
            guard let main else {
                throw WindowProblem(text: "\(name) showed no new window for the item in time, so the Deck cannot put it in the card's place.", itemIsOpen: true)
            }
            // The window that has the item is the project's window from now on.
            window = main
        }
        guard let window else { throw WindowProblem(text: "\(name) made no new window in time.") }
        if heldWindows[key].map({ !CFEqual($0.window, window) }) ?? true {
            // The owner can close the window at any time. The check is for a watch that tells late, after the Deck
            // has a new window for the same project.
            RealWindows.watch(window, of: pid) { [weak self] in
                if let self, let held = heldWindows[key], CFEqual(held.window, window) { windowGone(key) }
            }
        }
        heldWindows[key] = (pid, window)
        guard !RealWindows.isFullScreen(window) else { throw WindowProblem(text: fullScreen, itemIsOpen: item != nil) }
        RealWindows.unminimise(window)
        return (pid, window)
    }

    /// Looks for a value some times in a second, until it is there or the time is over.
    private func wait<T>(_ seconds: Double, for value: () -> T?) async -> T? {
        let end = Date().addingTimeInterval(seconds)
        while true {
            if let found = value() { return found }
            guard Date() < end else { return nil }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// The owner goes away from a window card: the Deck's overlay goes up again and takes the keys. The real window
    /// stays where it is, open, behind the overlay. `settle()` calls this.
    func leaveWindow() {
        overlay(false)
    }

    /// The window of this key is gone, or its app quit. The Deck forgets it; if it shows, the application card shows.
    /// The Deck takes the keys only when the owner was there: the front app is the Deck, or is the app of the window,
    /// or was that app when it quit (`appWasFront`). If a different app is in front, the Deck does not come in front
    /// of it: the overlay goes up when the owner next comes to the Deck.
    func windowGone(_ key: String, appWasFront: Bool = false) {
        let shows = card.flatMap { card in shownRealApp.map { windowKey(card, $0) } } == key
        let pid = heldWindows.removeValue(forKey: key)?.pid
        guard shows else { return }
        below = .card
        row = min(row, max(rows.count - 1, 0))
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if appWasFront || front == ProcessInfo.processInfo.processIdentifier || (front != nil && front == pid) { overlay(false) }
    }

    /// Shows the window card that `below` names again: after a click on the background, after the Deck was hidden.
    /// A raise of the window alone leaves the keys with the Deck. What works: the Deck becomes the active app, then
    /// it shows the window card as it does from the application card.
    func showWindowAgain() {
        guard let card, let app = shownRealApp, !showsWindowAgain else { return }
        let key = windowKey(card, app)
        showsWindowAgain = true
        NSApp.activate(ignoringOtherApps: true)
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            showsWindowAgain = false
            // The owner went to a different place in that time, or hid the Deck.
            guard self.card.map({ windowKey($0, app) }) == key, shownRealApp == app, overlayShows() else { return }
            guard let held = heldWindows[key], RealWindows.isThere(held.window, of: held.pid) else { return windowGone(key, appWasFront: true) }
            guard !RealWindows.isFullScreen(held.window) else {
                // The window is there, but it cannot go in the card's place. The Deck keeps it for the next visit.
                enter(.card)
                error = "The \(app) window of \(card.name) is full screen. Take it out of full screen, then go to \(app) again."
                return
            }
            RealWindows.unminimise(held.window)
            RealWindows.place(held.window, at: WindowPlace.window(onScreen: screenFrame(), primaryHeight: NSScreen.screens[0].frame.height))
            overlay(true)
            RealWindows.raise(held.window)
            NSRunningApplication(processIdentifier: held.pid)?.activate()
        }
    }

    /// The owner changed the application files: a window of an app that its project has at no position now is not
    /// the Deck's any more. The window stays open.
    func forgetWindowsWithNoPosition() {
        for key in Array(heldWindows.keys) {
            guard let slash = key.lastIndex(of: "/") else { continue }
            let project = String(key[..<slash]), app = String(key[key.index(after: slash)...])
            if layouts[project]?.position(of: .real(app)) == nil { windowGone(key) }
        }
    }
}

/// The Deck's part of a window card: the project's picture, a line with the names and the moves, and under that
/// line the place where the real window sits. The real window covers that place; its words show only for the
/// moment before the window is in front.
struct WindowCard: View {
    @Environment(DeckModel.self) private var model
    let card: ProjectCard
    let app: String

    var body: some View {
        ZStack(alignment: .top) {
            let art = art(for: card, in: model)
            art
            Color.black.opacity(art.image == nil ? 0.5 : 0.7)
            Text("The \(app) window of \(card.name) shows here.")
                .font(.system(size: 20))
                .opacity(0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Image(systemName: "macwindow").accessibilityHidden(true)
                Text(app).font(.system(size: 17, weight: .semibold)).opacity(0.8)
                Text(card.name).font(.system(size: 28, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 12)
                // The moves from this place. This line is above the real window, so it is always in view.
                Text("⇧↑ applications     ⌃⌥Space hide").font(.system(size: 14)).opacity(0.6).fixedSize()
            }
            .padding(.horizontal, 24)
            .frame(height: WindowPlace.header)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(app) window of \(card.name)")
    }
}
