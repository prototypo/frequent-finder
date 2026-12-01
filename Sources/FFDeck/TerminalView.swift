import AppKit
import FFCore
import SwiftTerm
import SwiftUI

/// One tab of a project's terminal: a shell in the project's folder. It lives until its shell ends or the Deck quits,
/// also while another card shows. The terminal itself is the SwiftTerm library.
@MainActor
final class TerminalSession: NSObject, LocalProcessTerminalViewDelegate, Identifiable {
    let folder: String
    /// The tab's number in its project, from 1. A closed tab's number is used again.
    let number: Int
    let view: LocalProcessTerminalView
    /// Called one time when the shell ends: the owner typed `exit`, or closed the tab.
    var onEnd: () -> Void = {}
    private var hasEnded = false
    /// The Deck's own watch on the shell. The library reports the end of a shell only some of the time: when it
    /// reads the end of the shell's output first, it tells no one.
    private var exitWatch: DispatchSourceProcess?

    /// `start` is a command that the new shell runs first: a program such as herdr or tmux. When that program
    /// ends, a plain shell stays in the tab.
    init(folder: String, number: Int, start: String?) {
        self.folder = folder
        self.number = number
        view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 560))
        super.init()
        view.processDelegate = self
        view.font = Self.font
        view.nativeBackgroundColor = NSColor(white: 0.07, alpha: 1)
        view.nativeForegroundColor = NSColor(white: 0.93, alpha: 1)
        // The owner's own shell, as a login shell: it reads the owner's profile, because the Deck's own PATH is short.
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { FileManager.default.isExecutableFile(atPath: $0) ? $0 : nil } ?? "/bin/zsh"
        // "-i" too, so the start command finds programs that only the interactive profile puts on the PATH.
        let args = start.map { ["-l", "-i", "-c", "\($0); exec \"$0\" -l", shell] } ?? ["-l"]
        view.startProcess(executable: shell, args: args, currentDirectory: folder)
        let pid = view.process.shellPid
        guard pid > 0 else { return }
        let watch = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        watch.setEventHandler { [weak self] in
            // Takes the ended shell out of the system's process list, when the library did not.
            var status: Int32 = 0
            waitpid(pid, &status, WNOHANG)
            MainActor.assumeIsolated { self?.ended() }
        }
        watch.resume()
        exitWatch = watch
    }

    /// Ends the shell, as when a terminal window closes: the library closes the terminal's side, and the shell gets
    /// the hang-up signal. A shell that a person uses does not end on the library's own signal.
    func close() {
        let pid = view.process.shellPid
        view.terminate()
        guard pid > 0 else { return }
        kill(pid, SIGHUP)
        // The tab is gone by then, and its watch with it. So this takes the ended shell out of the system's process
        // list, and ends a shell that did not go in two seconds.
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            var status: Int32 = 0
            guard waitpid(pid, &status, WNOHANG) == 0 else { return }
            kill(pid, SIGKILL)
            waitpid(pid, &status, 0)
        }
    }

    private func ended() {
        guard !hasEnded else { return }
        hasEnded = true
        exitWatch?.cancel()
        exitWatch = nil
        onEnd()
    }

    /// The terminal's font. A shell prompt can use symbols that only the owner's terminal font has, so the font is,
    /// in this order: the Deck's own setting `terminalFont` in deck.json, written as "Menlo-Regular 14"; the font of
    /// the first profile of iTerm, when iTerm is on this Mac; the system's font with letters of one width.
    private static var font: NSFont {
        let iTerm = (UserDefaults(suiteName: "com.googlecode.iterm2")?.array(forKey: "New Bookmarks")?.first as? [String: Any])?["Normal Font"] as? String
        for named in [Vaults.setting("terminalFont"), iTerm].compactMap({ $0 }) {
            guard let space = named.lastIndex(of: " "), let size = Double(named[named.index(after: space)...]), (6...72).contains(size),
                  let font = NSFont(name: String(named[..<space]), size: size) else { continue }
            return font
        }
        return .monospacedSystemFont(ofSize: 14, weight: .regular)
    }

    /// Gives the keys to the terminal.
    func focus() {
        // The view can be new in its window: one turn later it is there.
        DispatchQueue.main.async { [view] in view.window?.makeFirstResponder(view) }
    }

    // The library calls these from its own code, not marked for the main thread.
    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        Task { @MainActor in self.ended() }
    }

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
}

extension DeckModel {
    /// The names of the project cards that have a terminal now.
    var openTerminals: Set<String> { Set(terminals.keys) }

    /// The tab that shows in the terminal of project card `name`. Nil when the project has no terminal.
    func terminal(of name: String) -> TerminalSession? {
        guard let tabs = terminals[name], !tabs.isEmpty else { return nil }
        return tabs[min(max(terminalTab[name] ?? 0, 0), tabs.count - 1)]
    }

    /// Shows the middle project's terminal. A project needs no board for it.
    /// The first time it starts a shell in the project's folder, the `path` of the project's note.
    func showTerminal() {
        guard let card, card.isProject else { return }
        if terminals[card.name] == nil, !addTerminalTab() {
            // No shell can start: the owner is on the application card, and the reason shows.
            below = .card
            return
        }
        error = nil
        below = .app(.terminal)
        terminal(of: card.name)?.focus()
    }

    /// Command-T in the terminal: a new tab, with a new shell in the project's folder. False when it cannot start.
    @discardableResult
    func addTerminalTab() -> Bool {
        guard let card, card.isProject else { return false }
        guard let folder = card.property("path").map({ ($0 as NSString).expandingTildeInPath }) else {
            error = "\(card.name) has no folder. Give its note a `path` line, and the terminal opens there."
            return false
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue else {
            error = "The folder of \(card.name) is not there: \(folder)"
            return false
        }
        let name = card.name, tabs = terminals[name] ?? []
        guard tabs.count < 9 else {
            error = "A project can have 9 terminal tabs."
            return false
        }
        // The lowest number that no tab of this project has now.
        let number = (1...9).first { n in !tabs.contains { $0.number == n } } ?? 1
        let session = TerminalSession(folder: folder, number: number, start: Vaults.terminalStart(project: name, tab: number))
        session.onEnd = { [weak self, weak session] in
            if let session { self?.endTerminal(session, of: name) }
        }
        // In the order of the numbers, so Command-2 is always the tab that says 2.
        let all = (tabs + [session]).sorted { $0.number < $1.number }
        terminals[name] = all
        terminalTab[name] = all.firstIndex { $0 === session }
        error = nil
        if showsTerminal { session.focus() }
        return true
    }

    /// Command-1 to Command-9, or a click on a tab: shows that tab. `place` counts the tabs from 0.
    func chooseTerminalTab(_ place: Int) {
        guard let card, let tabs = terminals[card.name], tabs.indices.contains(place) else { return }
        terminalTab[card.name] = place
        if showsTerminal { tabs[place].focus() }
    }

    /// Command-shift-] and Command-shift-[: the next tab or the one before, round the tabs.
    func stepTerminalTab(_ by: Int) {
        guard let card, let tabs = terminals[card.name], !tabs.isEmpty else { return }
        chooseTerminalTab((((terminalTab[card.name] ?? 0) + by) % tabs.count + tabs.count) % tabs.count)
    }

    /// Command-W: ends the shell of the tab that shows. The tab goes when its shell is gone.
    /// A program that keeps its sessions, such as herdr or tmux, keeps them.
    func closeTerminalTab() {
        guard showsTerminal, let card, let session = terminal(of: card.name) else { return }
        // The tab goes at once; its shell ends a moment later.
        session.close()
        endTerminal(session, of: card.name)
    }

    /// Shift-up in the terminal: back to the application card. The shells stay, with all that is in them.
    func hideTerminal() {
        guard showsTerminal else { return }
        below = .card
        // The Deck's own keys work again.
        if let view = card.flatMap({ terminal(of: $0.name) })?.view { view.window?.makeFirstResponder(nil) }
    }

    /// The Deck shows again after it was hidden: a terminal that shows gets the keys again.
    func focusTerminal() {
        if showsTerminal, let card { terminal(of: card.name)?.focus() }
    }

    /// The shell of a tab ended. The tab goes. With no tab left the terminal goes; the owner starts a new one from the application card.
    private func endTerminal(_ session: TerminalSession, of name: String) {
        guard var tabs = terminals[name], let place = tabs.firstIndex(where: { $0 === session }) else { return }
        let shown = terminalTab[name] ?? 0
        tabs.remove(at: place)
        if tabs.isEmpty {
            if showsTerminal, card?.name == name { hideTerminal() }
            terminals[name] = nil
            terminalTab[name] = nil
            return
        }
        terminals[name] = tabs
        terminalTab[name] = min(shown > place ? shown - 1 : shown, tabs.count - 1)
        if showsTerminal, card?.name == name { tabs[terminalTab[name] ?? 0].focus() }
    }
}

/// The terminal of a project, as a card that comes up in place of the Kanban board. Its tabs are in its top line.
struct TerminalCard: View {
    @Environment(DeckModel.self) private var model
    let name: String
    let tabs: [TerminalSession]
    let shown: TerminalSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                Label("Terminal", systemImage: "terminal").font(.system(size: 15, weight: .semibold)).opacity(0.75)
                Text(name).font(.system(size: 22, weight: .semibold)).lineLimit(1)
                HStack(spacing: 4) {
                    ForEach(Array(tabs.enumerated()), id: \.element.id) { place, tab in
                        Button {
                            model.chooseTerminalTab(place)
                        } label: {
                            Text("\(tab.number)")
                                .font(.system(size: 14, weight: .semibold))
                                .monospacedDigit()
                                .frame(minWidth: 30, minHeight: 26)
                                .background(.white.opacity(tab === shown ? 0.28 : 0.08), in: .rect(cornerRadius: 6))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Terminal tab \(tab.number)")
                        .accessibilityAddTraits(tab === shown ? .isSelected : [])
                    }
                    Button {
                        model.addTerminalTab()
                    } label: {
                        Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(minWidth: 30, minHeight: 26).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .opacity(0.7)
                    .accessibilityLabel("New terminal tab")
                }
                Text((shown.folder as NSString).abbreviatingWithTildeInPath).font(.system(size: 14)).opacity(0.6).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                // Every other key goes to the terminal, Esc too: programs in a terminal use it.
                Text("⌘T new tab     ⌘1–9 tab     ⌘W close tab     ⇧↑ applications     ⌃⌥Space hide")
                    .font(.system(size: 14))
                    .opacity(0.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            TerminalHost(session: shown)
                // A new view for each tab: the host takes the tab's own terminal view only when it is made.
                .id(shown.id)
                .padding(8)
                .background(Color(white: 0.07), in: .rect(cornerRadius: 8))
        }
        .padding(24)
        .background(Color(white: 0.13))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Terminal of \(name)")
    }
}

/// The session's own terminal view, in SwiftUI. The same view comes back each time the tab shows.
private struct TerminalHost: NSViewRepresentable {
    let session: TerminalSession

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        session.view.removeFromSuperview()
        return session.view
    }

    func updateNSView(_ view: LocalProcessTerminalView, context: Context) {}
}
