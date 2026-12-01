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
}

extension DeckModel {
    /// The name of the real app that shows now, as the owner wrote it. Nil when no window card shows.
    var shownRealApp: String? {
        if case .app(.real(let name)) = below { name } else { nil }
    }

    /// A window card shows: a real app has the keys, and the Deck is its background.
    var showsWindow: Bool { shownRealApp != nil }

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
    func showWindow(_ app: DeckApp) {
        guard let card, card.isProject, case .real(let name) = app, !startsWindow else { return }
        guard RealWindows.isTrusted else {
            error = "The Deck needs the Accessibility permission to show \(name). Give it in System Settings > Privacy & Security > Accessibility, then go to \(name) again."
            // The overlay covers a question of macOS, so the Deck hides before it asks.
            hide()
            RealWindows.askForPermission()
            return
        }
        guard let url = RealApps.url(named: name), let bundleID = Bundle(url: url)?.bundleIdentifier else {
            error = "No app with the name \(name) is on this Mac."
            return
        }
        error = nil
        startsWindow = true
        let from = below
        Task {
            defer { startsWindow = false }
            do {
                let held = try await projectWindow(of: card, app: name, at: url, bundleID: bundleID)
                // The owner went to a different place while the Deck waited: nothing shows.
                guard self.card?.name == card.name, below == from else { return }
                // The window is in the card's place before the overlay goes down, so the owner sees no jump.
                RealWindows.place(held.window, at: WindowPlace.window(onScreen: screenFrame(), primaryHeight: NSScreen.screens[0].frame.height))
                // `below` first: the Deck hides when its overlay loses the keys, but not while a window card shows.
                below = .app(app)
                overlay(true)
                RealWindows.raise(held.window)
                NSRunningApplication(processIdentifier: held.pid)?.activate()
            } catch let problem as WindowProblem {
                if self.card?.name == card.name, below == from { error = problem.text }
            } catch {}
        }
    }

    /// The project's window of a real app: the one that the Deck holds, or a new one. Starts the app when it does not run.
    private func projectWindow(of card: ProjectCard, app name: String, at url: URL, bundleID: String) async throws -> (pid: pid_t, window: AXUIElement) {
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
                guard RealWindows.pressNewWindow(of: pid) else {
                    throw WindowProblem(text: "\(name) has no menu item “New Window”, so the Deck cannot make a window for it. Open a row of the project card that \(name) opens: that gives it a window.")
                }
                // The one window that was not there before is the project's window.
                window = await wait(5) {
                    let new = RealWindows.windows(of: pid).filter { window in !before.contains { CFEqual($0, window) } }
                    return new.count == 1 ? new[0] : nil
                }
            }
        }
        guard let window else { throw WindowProblem(text: "\(name) made no new window in time.") }
        heldWindows[key] = (pid, window)
        guard !RealWindows.isFullScreen(window) else {
            throw WindowProblem(text: "The \(name) window of \(card.name) is full screen. Take it out of full screen, then go to \(name) again.")
        }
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
