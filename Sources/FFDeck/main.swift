import AppKit
import EventKit
import Carbon.HIToolbox
import FFCore
import PMTCore
import SwiftUI
import WebKit

/// A borderless panel takes keys only if it says it can.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = DeckModel()
    private var panel: OverlayPanel!
    /// The overlay's own level: above the menu bar, so it covers the whole screen.
    private static let overlayLevel = NSWindow.Level(NSWindow.Level.mainMenu.rawValue + 1)
    /// Shift-up as a hot key, while it is one. See `syncShiftUp`.
    private var shiftUp: EventHotKeyRef?
    private var lastScroll = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The Deck is a normal app: it is in the task switcher and in the Dock, and it is the active app while its
        // panel shows. When the panel hides, the app hides, and the app that was in front before is in front again.
        panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = Self.overlayLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .black
        panel.animationBehavior = .none
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: RootView().environment(model))

        model.hide = { [weak self] in self?.hide() }
        model.overlayShows = { [weak self] in self?.panel.isVisible == true }
        model.overlay = { [weak self] behindWindow in self?.setOverlay(behindWindow: behindWindow) }
        model.screenFrame = { [weak self] in self?.panel.screen?.frame ?? NSScreen.screens[0].frame }
        // A different app is the front app now: Shift-up belongs to the Deck only while the app of a window card is in front.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated { self?.frontChanged(to: pid) }
        }
        // An app that quits takes its windows with it.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
            MainActor.assumeIsolated { self?.appQuit(pid) }
        }
        installEditMenu()
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel, .leftMouseDown]) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
        if !installHotKey() { model.error = "Control-Option-Space is taken by another app. Open this app again to show it." }
        Task {
            // The first start asks where the files go. `--choose-folder` asks again.
            guard chooseFolder() else { return NSApp.terminate(nil) }
            model.vaults = Vaults.standard
            // Setup comes before the first show, so a macOS privacy question is not under the overlay.
            await model.setUp()
            watch()
            // macOS says when an event changes in any calendar, so the first card is always up to date.
            NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: model.calendars, queue: .main) { [model] _ in
                Task { await model.loadAgenda() }
            }
            isReady = true
            show()
        }
    }

    /// The first setup is done: the app may show its panel when the owner comes to it with the task switcher.
    private var isReady = false

    /// Asks the owner for the folder of the two vaults when nothing says where they are, and keeps the answer.
    /// The folder can be in Dropbox or iCloud Drive, or only on this Mac. False when the app has no folder to work in.
    private func chooseFolder() -> Bool {
        let again = CommandLine.arguments.contains("--choose-folder")
        // This also keeps the old place, Dropbox, as the choice on a Mac that has its vaults there.
        let needs = Vaults.needsFolder(environment: ProcessInfo.processInfo.environment, settings: Vaults.settingsURL)
        guard again || needs else { return true }
        let fm = FileManager.default
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use This Folder"
        panel.message = "Choose the folder for your Frequent Finder files. The app makes two folders in it: “FF Human” for your notes "
            + "and “FF Claude” for the AI's. The folder can be in Dropbox or iCloud Drive, or only on this Mac."
        panel.directoryURL = Vaults.chosenFolder() ?? (fm.fileExists(atPath: Vaults.firstFolder.path) ? Vaults.firstFolder
            : fm.homeDirectoryForCurrentUser.appendingPathComponent("Documents"))
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url else {
            // Asked again and stopped: the folder from before stays.
            if !needs { return true }
            alert("Frequent Finder Deck needs a folder for its files.", "Open the app again to choose one.")
            return false
        }
        do {
            try Vaults.choose(folder)
            return true
        } catch {
            alert("The choice could not be kept.", "\(error.localizedDescription)")
            return false
        }
    }

    private func alert(_ message: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
    }

    /// Opening the app again shows the overlay.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show()
        return false
    }

    /// The Deck hides when another window takes the keys. Not while macOS shows its Passwords window for a web
    /// page: the owner must see the page that the login goes into.
    /// And not while a window card shows: the real app has the keys then, and the Deck is its background.
    func windowDidResignKey(_ notification: Notification) {
        if !waitsForPasswords, !model.showsWindow { hide() }
    }

    /// The Passwords window is gone and the Deck has the keys again: they go back to the page.
    /// Or the owner clicked the Deck while it was the background of a window card.
    func windowDidBecomeKey(_ notification: Notification) {
        guard waitsForPasswords else { return comeBack() }
        waitsForPasswords = false
        model.usePage()
    }

    /// The owner comes to the Deck while its overlay is on the level of normal windows: with a click on it, the task
    /// switcher or the Dock. At a window card, the project's window comes in front again and gets the keys: the
    /// overlay must never cover it. At any other place the project's window went while a different app was in front,
    /// and the overlay goes up now.
    private func comeBack() {
        guard panel.isVisible, panel.level == .normal else { return }
        if model.showsWindow { model.showWindowAgain() } else { setOverlay(behindWindow: false) }
    }

    /// A different app is the front app.
    private func frontChanged(to pid: pid_t?) {
        // The app of the window card quit while it was in front, and this news came before the news of its end.
        if shiftUp != nil, let shown = model.shownWindow, NSRunningApplication(processIdentifier: shown.pid)?.isTerminated ?? true { appQuit(shown.pid) }
        syncShiftUp()
        // The app of the window card is in front again, with the project's window as its main window: the overlay
        // goes directly behind that window again, in front of the windows of the app that was in front.
        guard panel.isVisible, let shown = model.shownWindow, shown.pid == pid, let main = RealWindows.mainWindow(of: shown.pid), CFEqual(main, shown.window),
              let number = RealWindows.number(of: shown.window, pid: shown.pid) else { return }
        panel.order(.below, relativeTo: Int(number))
    }

    /// An app quit: the Deck forgets its windows. The Shift-up hot key says if that app was in front with its window card.
    private func appQuit(_ pid: pid_t) {
        let wasFront = shiftUp != nil && model.shownWindow?.pid == pid
        RealWindows.unwatch(pid)
        for (key, held) in model.heldWindows where held.pid == pid { model.windowGone(key, appWasFront: wasFront) }
        syncShiftUp()
    }

    /// The Deck is the active app again. After the Passwords window, its panel takes the keys again.
    /// After the task switcher or the Dock brought a hidden Deck to the front, the panel shows.
    func applicationDidBecomeActive(_ notification: Notification) {
        if waitsForPasswords, panel.isVisible {
            panel.makeKey()
        } else if isReady, !panel.isVisible {
            show()
        } else {
            comeBack()
        }
    }

    /// Quit from the Dock, the menu or Command-Q. A terminal can have work in it that ends with the Deck: the first
    /// time only asks, with the Deck in view.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.terminals.isEmpty || quitAsked { return .terminateNow }
        quitAsked = true
        let count = model.terminals.values.map(\.count).reduce(0, +)
        // At a window card the real app has the keys, and a second ⌘Q would quit that app. The application card
        // shows first: the Deck's overlay goes up and takes the keys.
        if model.showsWindow { model.enter(.card) }
        if isReady, !panel.isVisible { show() }
        model.error = "\(count == 1 ? "1 terminal is" : "\(count) terminals are") open. Press ⌘Q again to quit and end \(count == 1 ? "it" : "them")."
        return .terminateCancel
    }

    /// macOS shows its Passwords window for a web page now. See `fillPassword`.
    private var waitsForPasswords = false

    func toggle() { panel.isVisible ? hide() : show() }

    /// The overlay has two levels. On its own level it is above the menu bar and has the keys. For a window card it
    /// goes down to the level of normal windows and comes in front of them: the real window then comes in front of
    /// the overlay, the overlay covers all other windows, and the menu bar shows the menus of the real app.
    private func setOverlay(behindWindow: Bool) {
        panel.level = behindWindow ? .normal : Self.overlayLevel
        // A hidden Deck stays hidden: `show()` puts the overlay where the model's place needs it.
        guard panel.isVisible else { return }
        panel.orderFrontRegardless()
        if !behindWindow {
            panel.makeKey()
            if !NSApp.isActive { NSApp.activate() }
        }
        // After the model has its new place.
        DispatchQueue.main.async { [weak self] in self?.syncShiftUp() }
    }

    /// Makes Shift-up the Deck's hot key, or gives it back. The Shift-arrows always move in the Deck, also when a real
    /// app has the keys: from a window card, Shift-up goes back to the application card. The Deck takes the key from
    /// other apps only while a window card shows and the app of that card is the front app. In every other case the
    /// key belongs to the app that has it.
    func syncShiftUp() {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let wanted = panel.isVisible && model.shownWindow.map { $0.pid == front } == true
        if wanted, shiftUp == nil {
            RegisterEventHotKey(UInt32(kVK_UpArrow), UInt32(shiftKey), EventHotKeyID(signature: hotKeySignature, id: shiftUpHotKey), GetApplicationEventTarget(), 0, &shiftUp)
        } else if !wanted, let ref = shiftUp {
            UnregisterEventHotKey(ref)
            shiftUp = nil
        }
    }

    func show() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.screens[0]
        panel.setFrame(screen.frame, display: true)
        panel.level = model.showsWindow ? .normal : Self.overlayLevel
        panel.orderFrontRegardless()
        if model.showsWindow {
            // The Deck comes back at a window card: the project's window comes in front of it and gets the keys.
            // If the window is gone, the application card shows.
            model.showWindowAgain()
        } else {
            panel.makeKey()
            // The active app, so the task switcher shows the Deck as the app in front.
            if !NSApp.isActive { NSApp.activate() }
            model.focusTerminal()
        }
        model.reload()
    }

    func hide() {
        panel.orderOut(nil)
        syncShiftUp()
        // The app hides too. That gives the front back to the last app, and macOS does not bring a hidden app to the
        // front by itself when another app quits. The task switcher and the Dock show the Deck again.
        NSApp.hide(nil)
    }

    /// Gives the app an Edit menu. No one sees it: the Deck has no menu bar. But macOS adds its own items to an
    /// Edit menu, and one of them is "AutoFill > Passwords…", which fills a login from the Passwords app.
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        let app = NSMenuItem()
        app.submenu = NSMenu(title: "Frequent Finder Deck")
        app.submenu?.addItem(withTitle: "Hide Frequent Finder Deck", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.submenu?.addItem(withTitle: "Quit Frequent Finder Deck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(app)
        let item = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        item.submenu = edit
        main.addItem(item)
        NSApp.mainMenu = main
    }

    /// The menu item "AutoFill > Passwords…" that macOS added to the Edit menu. Nil on a macOS that has none.
    /// The item is the system's own. It is found by the name of its action, because its title is in the owner's language.
    var passwordsItem: (menu: NSMenu, index: Int)? {
        for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
            for sub in menu.items.compactMap(\.submenu) {
                if let index = sub.items.firstIndex(where: { $0.action.map { NSStringFromSelector($0).contains("Passwords") } == true }) { return (sub, index) }
            }
        }
        return nil
    }

    /// A script for a web page. It puts the cursor in the page's password field, and says what it found.
    /// "password": the cursor is now in a password field. "frame": the login is in a frame that this script cannot
    /// look into, so the cursor stays where the owner put it. "none": the page shows no password field.
    static let passwordFieldScript = """
        (() => {
            const active = document.activeElement;
            if (active && active.tagName === 'INPUT' && active.type === 'password') return 'password';
            const field = [...document.querySelectorAll('input[type=password]')].find(e => e.offsetParent !== null && !e.disabled && !e.readOnly);
            if (field) { field.focus(); return 'password'; }
            return active && active.tagName === 'IFRAME' ? 'frame' : 'none';
        })()
        """

    /// Command-backslash in a web page: asks macOS for its Passwords window. macOS asks for Touch ID or the login
    /// password, and types the password that the owner chooses where the cursor is. The Deck never sees a password.
    /// macOS does not know which field of a web page is for the password. So the Deck first puts the cursor in the
    /// page's password field. With no such field it stops: a password must not go into a field that shows its text.
    private func fillPassword() {
        guard let item = passwordsItem, let page = model.shownPage?.view else {
            model.error = "This macOS has no AutoFill for passwords."
            return
        }
        page.evaluateJavaScript(Self.passwordFieldScript) { [weak self] result, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard (result as? String) != "none" else {
                    self.model.error = "This page shows no password field now. Type your user name first. Then press ⌘\\ again."
                    return
                }
                self.model.error = nil
                // macOS shows its Passwords window only for the active app, with the page's window as the key window.
                // That window takes the keys for a time: the Deck stays open, and gets the keys back after.
                self.waitsForPasswords = true
                self.model.activateForPage()
                self.panel.makeKey()
                DispatchQueue.main.async { item.menu.performActionForItem(at: item.index) }
                // The owner can close the Passwords window with a click in another app. Then the Deck hides again as it did.
                DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in self?.waitsForPasswords = false }
            }
        }
    }

    /// The keys 1 to 9, for the tabs of a terminal and of a web card.
    private static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]

    /// Makes `pageHasKeys` say what is true: the web page that shows has the cursor, or it does not.
    /// The window's first responder is the page's view when the owner types in the page.
    private func syncPageKeys() {
        let page = model.shownPage?.view
        let responder = panel.firstResponder as? NSView
        let has = page.map { page in responder.map { $0 === page || $0.isDescendant(of: page) } ?? false } ?? false
        guard has != model.pageHasKeys else { return }
        model.pageHasKeys = has
        if has { model.activateForPage() }
    }

    /// The first Command-Q with a terminal open was pressed: the next one quits.
    private var quitAsked = false
    /// Stops a held key at a new place below a project card. See `RepeatGate`.
    private var repeatGate = RepeatGate()

    /// True when the event was used.
    private func handle(_ event: NSEvent) -> Bool {
        if event.type == .leftMouseDown {
            // A click in a web card's page gives the keys to the page. A click in another place gives them back.
            // The click itself goes on to what is under it.
            let page = model.shownPage?.view
            let inPage = page.map { page in panel.contentView?.hitTest(event.locationInWindow)?.isDescendant(of: page) == true } ?? false
            if !inPage { model.leavePage() }
            // After the click, the window knows what has the cursor. That is the truth; the test above can be wrong.
            DispatchQueue.main.async { [weak self] in self?.syncPageKeys() }
            return false
        }
        if event.type == .scrollWheel {
            // Up and down scrolls the middle card's list; sideways moves between cards.
            // On the board a sideways scroll does nothing: the columns scroll up and down only. The same in a web page.
            // The same on the application card: its left and right are its apps, not the next project.
            // The same in the terminal. It did nothing there before, when the terminal showed only with its board.
            // The same on the background of a window card: the one move from it is shift-up.
            guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY), !model.showsBoard, !model.showsTerminal, model.below != .card, !model.pageHasKeys, !model.showsWindow else { return false }
            let delta = event.scrollingDeltaX
            // One card per swipe: skip the glide after the fingers lift, and wait between steps.
            if event.momentumPhase.isEmpty, abs(delta) > (event.hasPreciseScrollingDeltas ? 8 : 0.5), Date().timeIntervalSince(lastScroll) > 0.45 {
                lastScroll = Date()
                model.step(delta < 0 ? 1 : -1)
            }
            return true
        }
        // A held key stops at a new place: when a key press moved the owner to the application card or to an app,
        // the repeats of that key are dropped. They never get to the app: not to the board, not to a shell.
        if repeatGate.drops(isRepeat: event.isARepeat) { return true }
        let place = model.below
        defer { if model.below != place { repeatGate.placeChanged() } }
        // A key press: first make sure the Deck knows if a web page has the cursor. If the Deck did not know, it took
        // the letters that are its own keys, such as L, away from the page.
        syncPageKeys()
        let modifiers = event.modifierFlags.intersection([.command, .option, .control])
        if modifiers == .command, event.keyCode == kVK_ANSI_Q {
            // `applicationShouldTerminate` asks first when a terminal is open.
            NSApp.terminate(nil)
            return true
        }
        quitAsked = false
        if model.pageHasKeys {
            // A Shift-arrow that is a move from this place is the Deck's, in a web page too: the Shift-arrows always
            // move in the Deck. From a project's web card that is shift-up, to the application card. From a web card
            // of the top level it is shift-down, to the project cards. A held key goes one step only.
            if modifiers.isEmpty, event.modifierFlags.contains(.shift),
               let move: BelowMove = Int(event.keyCode) == kVK_UpArrow ? .up : Int(event.keyCode) == kVK_DownArrow ? .down : nil,
               move.leavesPage(below: model.below, onProjects: model.onProjects) {
                if !event.isARepeat {
                    if move == .up {
                        model.hideLinks()
                    } else {
                        model.leavePage()
                        model.switchLevel()
                    }
                }
                return true
            }
            // A web page takes every other key, Esc too. Command-Esc comes out: the Deck's own keys work again.
            guard modifiers == .command else { return false }
            let page = model.shownPage?.view
            // The Deck has no Edit menu, so it sends these to the page itself.
            let edits: [Int: Selector] = [kVK_ANSI_V: #selector(NSText.paste(_:)), kVK_ANSI_C: #selector(NSText.copy(_:)),
                                          kVK_ANSI_X: #selector(NSText.cut(_:)), kVK_ANSI_A: #selector(NSText.selectAll(_:))]
            switch Int(event.keyCode) {
            case kVK_Escape: model.leavePage()
            case kVK_ANSI_Backslash: fillPassword()
            case kVK_ANSI_R: page?.reload()
            // With shift: the tab before, the next tab.
            case kVK_ANSI_LeftBracket: if event.modifierFlags.contains(.shift) { model.stepWebTab(-1) } else { page?.goBack() }
            case kVK_ANSI_RightBracket: if event.modifierFlags.contains(.shift) { model.stepWebTab(1) } else { page?.goForward() }
            case let key where Self.digits.contains(key): model.chooseWebTab(Self.digits.firstIndex(of: key) ?? 0)
            // The link card of a project: Command-W closes the tab, with shift the whole card.
            case kVK_ANSI_W where model.showsLinks: event.modifierFlags.contains(.shift) ? model.closeLinks() : model.closeLinkTab()
            case kVK_ANSI_Z: page?.undoManager.map { event.modifierFlags.contains(.shift) ? $0.redo() : $0.undo() }
            case let key where edits[key] != nil: return NSApp.sendAction(edits[key]!, to: nil, from: nil)
            default: return false
            }
            return true
        }
        if model.showsLinks, modifiers == .command, event.keyCode == kVK_ANSI_W {
            // The same when the Deck has the keys.
            event.modifierFlags.contains(.shift) ? model.closeLinks() : model.closeLinkTab()
            return true
        }
        if model.showsTerminal {
            // The terminal takes every key, Esc too. Only shift-up comes out: it goes back to the application card.
            // A held key goes one step only.
            if modifiers.isEmpty, event.modifierFlags.contains(.shift), event.keyCode == kVK_UpArrow {
                if !event.isARepeat { model.hideTerminal() }
                return true
            }
            // The keys with Command are the Deck's: no program in a terminal gets those.
            guard modifiers == .command else { return false }
            let digits = Self.digits
            let shift = event.modifierFlags.contains(.shift)
            switch Int(event.keyCode) {
            // The Deck has no Edit menu, so it sends paste and copy to the terminal itself.
            case kVK_ANSI_V: return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            case kVK_ANSI_C: return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
            case kVK_ANSI_T: model.addTerminalTab()
            case kVK_ANSI_W: if !event.isARepeat { model.closeTerminalTab() }
            case kVK_ANSI_RightBracket where shift: model.stepTerminalTab(1)
            case kVK_ANSI_LeftBracket where shift: model.stepTerminalTab(-1)
            case let key where digits.contains(key): model.chooseTerminalTab(digits.firstIndex(of: key) ?? 0)
            default: return false
            }
            return true
        }
        guard modifiers.isEmpty else { return false }
        // The Big Board's "new task" panel: up and down change the project. Its field takes the other keys.
        if model.bigBoard, model.newTaskTitle != nil, [kVK_UpArrow, kVK_DownArrow].contains(Int(event.keyCode)) {
            model.changeTaskProject(Int(event.keyCode) == kVK_DownArrow ? 1 : -1)
            return true
        }
        // The "new task" field or the task editor is open: it takes the keys.
        if model.newTaskTitle != nil || model.taskDraft != nil || model.boardSetup != nil { return false }
        if model.showsBoard, let panel = model.columnPanel {
            // A name field is open: it takes the keys. The menu takes one key for each action.
            guard panel == .menu else { return false }
            switch Int(event.keyCode) {
            case kVK_ANSI_R: model.columnPanel = .rename(model.board.flatMap { model.chosenColumn(in: model.columns(of: $0)) }?.name ?? "")
            case kVK_ANSI_A: model.columnPanel = .add("")
            case kVK_LeftArrow: model.moveColumn(-1)
            case kVK_RightArrow: model.moveColumn(1)
            case kVK_Delete, kVK_ForwardDelete: if !event.isARepeat { model.removeColumn() }
            default: model.columnPanel = nil
            }
            return true
        }
        let shift = event.modifierFlags.contains(.shift)
        if model.lightbox != nil {
            // The Lightbox is open: the arrows choose, Return goes there. L, Esc and every other key close it.
            switch Int(event.keyCode) {
            case kVK_LeftArrow: model.moveLightbox(dx: -1, dy: 0)
            case kVK_RightArrow: model.moveLightbox(dx: 1, dy: 0)
            case kVK_DownArrow: model.moveLightbox(dx: 0, dy: 1)
            case kVK_UpArrow: model.moveLightbox(dx: 0, dy: -1)
            case kVK_Return, kVK_ANSI_KeypadEnter: model.leaveLightbox()
            default: model.lightbox = nil
            }
            return true
        }
        if model.showsLinks {
            // The link card of a project shows, and the Deck has the keys. Return gives them to the page.
            switch Int(event.keyCode) {
            case kVK_Return, kVK_ANSI_KeypadEnter: model.usePage()
            case kVK_Escape: model.hideLinks()
            case kVK_UpArrow where shift: if !event.isARepeat { model.hideLinks() }
            case kVK_ANSI_L: model.openLightbox()
            case let key where Self.digits.contains(key): model.chooseWebTab(Self.digits.firstIndex(of: key) ?? 0)
            default: return false
            }
            return true
        }
        if model.searchText != nil {
            // The search is open: the arrows choose a task and Return goes to it. Every other key goes to the search field.
            switch Int(event.keyCode) {
            case kVK_DownArrow: model.chooseHit(1)
            case kVK_UpArrow: model.chooseHit(-1)
            case kVK_Return, kVK_ANSI_KeypadEnter: model.openHit()
            case kVK_Escape: model.closeSearch()
            default:
                model.restoringHit = nil
                return false
            }
            return true
        }
        // A key that is held down repeats. A repeat must never delete or finish: the second "press" would say yes.
        if model.showsBoard, event.isARepeat, [kVK_Delete, kVK_ForwardDelete, kVK_ANSI_D].contains(Int(event.keyCode)) { return true }
        if model.showsBoard, model.undeleteChoice != nil {
            // The "deleted tasks" panel: the arrows choose, Return brings the task back. Every other key closes.
            switch Int(event.keyCode) {
            case kVK_DownArrow: model.chooseDeleted(1)
            case kVK_UpArrow: model.chooseDeleted(-1)
            case kVK_Return, kVK_ANSI_KeypadEnter: model.undeleteTask()
            default: model.undeleteChoice = nil
            }
            return true
        }
        if model.showsBoard, model.deletingBoard {
            // The board asks "delete the whole board?": shift-delete again says yes. Every other key says no.
            if shift, [kVK_Delete, kVK_ForwardDelete].contains(Int(event.keyCode)) { model.deleteBoard() } else { model.deletingBoard = false }
            return true
        }
        if model.showsBoard, model.deletingTask != nil {
            // The board asks "delete?": the delete key again says yes. Every other key says no.
            if [kVK_Delete, kVK_ForwardDelete].contains(Int(event.keyCode)) { model.deleteTask() } else { model.deletingTask = nil }
            return true
        }
        if model.showsBoard {
            // On the board the arrows choose a task, and with shift they move it. Shift-up goes back to the
            // application card. Shift-down does nothing: an app connects only to the application card.
            switch Int(event.keyCode) {
            case kVK_LeftArrow: shift ? model.moveTask(-1) : model.chooseTask(dx: -1, dy: 0)
            case kVK_RightArrow: shift ? model.moveTask(1) : model.chooseTask(dx: 1, dy: 0)
            case kVK_DownArrow: if !shift { model.chooseTask(dx: 0, dy: 1) }
            case kVK_UpArrow: if !shift { model.chooseTask(dx: 0, dy: -1) } else if !event.isARepeat { model.closeBoard() }
            case kVK_ANSI_D: model.finishTask()
            case kVK_ANSI_N: model.startTask()
            // B shows the Big Board, and on the Big Board it goes back.
            case kVK_ANSI_B: model.bigBoard ? model.closeBoard() : model.showBigBoard()
            case kVK_ANSI_L: model.openLightbox()
            case kVK_ANSI_C: model.openColumnPanel()
            case kVK_ANSI_U: model.openUndelete()
            case kVK_Delete, kVK_ForwardDelete: shift ? model.deleteBoard() : model.deleteTask()
            case kVK_ANSI_Slash, kVK_ANSI_F: model.openSearch()
            case kVK_Return, kVK_ANSI_KeypadEnter, kVK_ANSI_E: model.editTask()
            case kVK_Escape: model.closeBoard()
            case kVK_ANSI_T: model.nextTheme()
            default: return false
            }
            return true
        }
        if model.showsWindow {
            // A window card shows, and the Deck has the keys for a moment: the owner clicked its background. The one
            // move from a window card is shift-up, to the application card. No other key of the Deck acts here.
            if shift, Int(event.keyCode) == kVK_UpArrow, !event.isARepeat { model.move(below: .up) }
            return true
        }
        if model.below == .card {
            // The application card of a project. Left, right and shift-down go to the app in that position, and
            // shift-up goes back to the project card. Up and down choose a row of the card's text. No other key
            // of a project card acts here. A held key goes one step only, so it never runs on into an app.
            switch Int(event.keyCode) {
            case kVK_LeftArrow: if !event.isARepeat { model.move(below: .left) }
            case kVK_RightArrow: if !event.isARepeat { model.move(below: .right) }
            case kVK_DownArrow: if !shift { model.move(1) } else if !event.isARepeat { model.move(below: .down) }
            case kVK_UpArrow: if !shift { model.move(-1) } else if !event.isARepeat { model.move(below: .up) }
            case kVK_Return, kVK_ANSI_KeypadEnter: model.activate(inTerminal: shift)
            case kVK_Escape: hide()
            case kVK_ANSI_E: model.editApplications()
            case kVK_ANSI_T: model.nextTheme()
            case kVK_ANSI_L: model.openLightbox()
            default: break
            }
            return true
        }
        switch Int(event.keyCode) {
        case kVK_LeftArrow: model.step(-1)
        case kVK_RightArrow: model.step(1)
        // Shift-down goes one level down: from the top level to the project cards, and from a project card to its
        // application card. Shift-up goes back up.
        case kVK_DownArrow:
            if !shift { model.move(1) } else if !model.onProjects { model.switchLevel() } else if !event.isARepeat { model.move(below: .down) }
        case kVK_UpArrow: shift ? (model.onProjects ? model.switchLevel() : ()) : model.move(-1)
        case kVK_Return, kVK_ANSI_KeypadEnter: model.activate(inTerminal: shift)
        case kVK_Escape: hide()
        case kVK_ANSI_E: model.edit(model.card)
        case kVK_ANSI_T: model.nextTheme()
        case kVK_ANSI_R: if !event.isARepeat { model.runCard() }
        case kVK_ANSI_B: model.showBigBoard()
        case kVK_ANSI_L: model.openLightbox()
        // On a project card: Space marks a web link, W opens the marked links or the chosen one in the Deck, and
        // shift-W opens all of the card's web links.
        case kVK_Space: model.markLink()
        case kVK_ANSI_W: model.openLinks(all: shift)
        // On a web card, a number shows that tab.
        case let key where Self.digits.contains(key) && model.card?.kind(jobs: model.jobs) == .web:
            model.chooseWebTab(Self.digits.firstIndex(of: key) ?? 0)
        // A project whose board was deleted gets it back.
        case kVK_ANSI_U: model.undeleteBoard()
        case kVK_ANSI_Slash, kVK_ANSI_F: model.openSearch()
        default: return false
        }
        return true
    }

    /// Reloads when anything in either vault or the boards file changes. A folder watch would miss a note saved in place.
    private func watch() {
        let callback: FSEventStreamCallback = { _, _, _, _, _, _ in
            MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.model.reload() }
        }
        // The folder of the boards file too, so a change by `pmt` shows at once.
        let paths = [model.vaults.human.path, model.vaults.claude.path, BoardsStore.defaultURL.deletingLastPathComponent().path] as CFArray
        guard let stream = FSEventStreamCreate(nil, callback, nil, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5,
                                               FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer)) else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }
}

/// The Deck's hot keys have one signature ("FFDK") and each its own number.
let hotKeySignature: OSType = 0x4646_444B
let toggleHotKey: UInt32 = 1
let shiftUpHotKey: UInt32 = 2

/// Control-Option-Space shows or hides the overlay from any app. False when the keys are taken.
/// The same handler gets Shift-up while that is a hot key: it goes one step up in the Deck. See `syncShiftUp`.
// ponytail: fixed keys; read them from a setting when someone needs different ones.
@MainActor
func installHotKey() -> Bool {
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
        var key = EventHotKeyID()
        GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
        let number = key.id
        MainActor.assumeIsolated {
            let delegate = NSApp.delegate as? AppDelegate
            // Shift-up goes one step only: a press that comes after the window card is gone does nothing.
            if number == shiftUpHotKey { if delegate?.model.showsWindow == true { delegate?.model.move(below: .up) } } else { delegate?.toggle() }
        }
        return noErr
    }, 1, &spec, nil, nil)
    var ref: EventHotKeyRef?
    return RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), EventHotKeyID(signature: hotKeySignature, id: toggleHotKey),
                               GetApplicationEventTarget(), 0, &ref) == noErr
}

// launchd runs the app with --jobs each morning. The app runs the job script because macOS gives the
// Dropbox folder to an app the owner allowed, not to a background script.
if CommandLine.arguments.contains("--jobs") {
    let job = Process()
    job.executableURL = Bundle.main.url(forResource: "deck-jobs", withExtension: "sh")
    // The script learns from the app where the AI's vault is.
    // A prompt card can ask for today's calendar. Only this app may read it, so the app gives it to the script in a file.
    // It never asks here: no person is there at 04:30 to answer.
    let agenda = MainActor.assumeIsolated {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess ? writeAgendaFile(agendaItems(from: EKEventStore())) : nil
    }
    job.environment = ProcessInfo.processInfo.environment
        .merging(["FF_CLAUDE_VAULT": Vaults.standard.claude.path, "FF_HUMAN_VAULT": Vaults.standard.human.path,
                  "FF_AGENDA": agenda?.path ?? ""]) { _, new in new }
    guard job.executableURL != nil, (try? job.run()) != nil else {
        FileHandle.standardError.write(Data("No deck-jobs.sh in the app. Build the app with scripts/make-app.sh.\n".utf8))
        exit(1)
    }
    job.waitUntilExit()
    // `exit` does not run a `defer`, so the file goes here.
    if let agenda { try? FileManager.default.removeItem(at: agenda) }
    exit(job.terminationStatus)
}

MainActor.assumeIsolated {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    // A normal app: it is in the task switcher and in the Dock. The bundle itself says LSUIElement, so the run with
    // `--jobs` above, which launchd starts each morning, shows no Dock icon. This line makes the app with a window normal.
    NSApplication.shared.setActivationPolicy(.regular)
    NSApplication.shared.run()
}
