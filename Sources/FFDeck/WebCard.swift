import AppKit
import FFCore
import SwiftUI
import WebKit

/// The page of one web card. It is made when its card is first in the middle, and it lives while the Deck runs,
/// so a login and the place on the page stay. The Deck has its own logins: they are not Safari's.
@MainActor
final class WebPage: NSObject, WKNavigationDelegate, WKUIDelegate {
    /// The address in the owner's note.
    let home: URL
    let view: WKWebView

    init(home: URL) {
        self.home = home
        let configuration = WKWebViewConfiguration()
        configuration.applicationNameForUserAgent = Self.browserName
        view = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 560), configuration: configuration)
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.load(URLRequest(url: home))
    }

    /// The end of the browser's name that a page sees: "Version/27.2 Safari/605.1.15". Sites look for "Safari" in
    /// it, and for a version that is not old; without them some say that the browser is not supported.
    /// The version is that of Safari on this Mac: the page runs in the same WebKit as Safari does.
    static let browserName: String = {
        let safari = Bundle(path: "/Applications/Safari.app")?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        // ponytail: with no Safari to read, a version that was new when this was written.
        let version = safari.flatMap { $0.wholeMatch(of: #/[0-9]+(\.[0-9]+)*/#) == nil ? nil : $0 } ?? "27.0"
        return "Version/\(version) Safari/605.1.15"
    }()

    /// Only web pages. A link to another kind of address, such as a file or another app, does not open.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        ["https", "http", "about", "blob"].contains(navigationAction.request.url?.scheme?.lowercased() ?? "") ? .allow : .cancel
    }

    /// A link that asks for a new window opens in this page: a card has one page.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }
}

extension DeckModel {
    /// The web pages that show now: the tabs of a web card in the middle, or the links of a project that the owner
    /// opened in the Deck. `name` is the card's name. Nil when no web page shows.
    var pageOwner: (name: String, tabs: [WebTab])? {
        guard let card else { return nil }
        if showsLinks { return linkTabs[card.name].map { (card.name, $0) } }
        let tabs = card.webTabs
        return tabs.isEmpty ? nil : (card.name, tabs)
    }

    /// The place of the tab that shows, from 0, for the card `name` with these tabs.
    func webTab(_ name: String, _ tabs: [WebTab]) -> Int { min(max(webTabChoice[name] ?? 0, 0), max(tabs.count - 1, 0)) }

    /// A page's place in `webPages`: its card and its address, so a tab keeps its page when the list changes order.
    private func pageKey(_ name: String, _ tab: WebTab) -> String { name + "\n" + tab.address.absoluteString }

    /// The page of the tab that shows for the card `name`, when it is loaded.
    func webPage(_ name: String, _ tabs: [WebTab]) -> WebPage? {
        tabs.isEmpty ? nil : webPages[pageKey(name, tabs[webTab(name, tabs)])]
    }

    /// The page that shows now, when it is loaded.
    var shownPage: WebPage? { pageOwner.flatMap { webPage($0.name, $0.tabs) } }

    /// Loads the page of the tab that shows, when it is not there yet. A page loads only when its tab shows, so the
    /// Deck does not load every page when it starts. The page of a tab that is no longer in the list goes.
    func loadWebPage() {
        guard let (name, tabs) = pageOwner, !tabs.isEmpty else { return }
        let keys = Set(tabs.map { pageKey(name, $0) })
        for key in webPages.keys where key.hasPrefix(name + "\n") && !keys.contains(key) { webPages[key] = nil }
        let tab = tabs[webTab(name, tabs)]
        if webPages[pageKey(name, tab)] == nil { webPages[pageKey(name, tab)] = WebPage(home: tab.address) }
    }

    /// A number key, Command and a number, or a click on a tab: shows that tab. `place` is from 0.
    func chooseWebTab(_ place: Int) {
        guard let (name, tabs) = pageOwner, tabs.indices.contains(place), place != webTab(name, tabs) || shownPage == nil else { return }
        let hadKeys = pageHasKeys
        leavePage()
        webTabChoice[name] = place
        loadWebPage()
        // The owner was typing in a page: they type in the new one.
        if hadKeys { DispatchQueue.main.async { [weak self] in self?.usePage() } }
    }

    /// Command-shift-] and Command-shift-[: the next tab or the one before, round the tabs.
    func stepWebTab(_ by: Int) {
        guard let (name, tabs) = pageOwner, tabs.count > 1 else { return }
        chooseWebTab(((webTab(name, tabs) + by) % tabs.count + tabs.count) % tabs.count)
    }

    /// Return, or a click in the page: the keys go to the page, so the owner can type in it.
    func usePage() {
        guard let page = shownPage, !showsBoard, lightbox == nil else { return }
        activateForPage()
        page.view.window?.makeFirstResponder(page.view)
        pageHasKeys = true
    }

    /// Makes the Deck the active app while the owner types in a page. The Deck's window takes keys without that, but
    /// macOS gives its own help for text, such as the Passwords window, only to the active app.
    /// When the Deck hides, the app that was in front before is in front again.
    func activateForPage() {
        if !NSApp.isActive { NSApp.activate() }
    }

    /// Command-Esc, or a click outside the page: the Deck's own keys work again.
    func leavePage() {
        guard pageHasKeys else { return }
        pageHasKeys = false
        if let page = shownPage { page.view.window?.makeFirstResponder(nil) }
    }

    // MARK: The links of a project, in the Deck

    /// True for a row that the Deck can show as a web page: an https address.
    static func isWebLink(_ resource: Resource) -> Bool {
        resource.kind == .url && URL(string: resource.location).map { $0.scheme?.lowercased() == "https" && $0.host?.isEmpty == false } == true
    }

    /// Space on a project card: marks the chosen row for key W, or takes its mark away. Only a web link gets a mark.
    func markLink() {
        guard let card, card.isProject, rows.indices.contains(row), Self.isWebLink(rows[row]) else { return }
        let location = rows[row].location
        if markedLinks.remove(location) == nil { markedLinks.insert(location) }
    }

    /// Key W on a project card: opens web links of the card as tabs of one web card, made for this, and shows it.
    /// The links are the marked rows, else the chosen row; with `all`, every web link of the card.
    /// With no link to open, it shows the project's link card again when it has one.
    func openLinks(all: Bool) {
        guard let card, card.isProject, below == nil, !bigBoard else { return }
        let links = rows.filter(Self.isWebLink)
        let wanted = all ? links
            : !markedLinks.isEmpty ? links.filter { markedLinks.contains($0.location) }
            : rows.indices.contains(row) && Self.isWebLink(rows[row]) ? [rows[row]] : []
        guard !wanted.isEmpty || linkTabs[card.name]?.isEmpty == false else {
            error = links.isEmpty ? "\(card.name) has no web links with an https address."
                : "Choose a web link first, or mark some with Space. ⇧W opens all \(links.count)."
            return
        }
        openTabs(wanted)
    }

    /// Adds these links as tabs of the middle project's web card, and shows the card with the first of them.
    /// A link that has a tab already gets no second one. Key W uses it, and a link row that goes to the web card.
    func openTabs(_ wanted: [Resource]) {
        guard let card, card.isProject else { return }
        var tabs = linkTabs[card.name] ?? []
        error = nil
        var first: Int?
        for link in wanted {
            guard let address = URL(string: link.location) else { continue }
            if let place = tabs.firstIndex(where: { $0.address == address }) {
                first = first ?? place
            } else if tabs.count < 9 {
                tabs.append(WebTab(name: link.label, address: address))
                first = first ?? tabs.count - 1
            } else {
                error = "A web card has 9 tabs at most. The other links are not open."
            }
        }
        linkTabs[card.name] = tabs
        if let first { webTabChoice[card.name] = first }
        markedLinks = []
        below = .app(.web)
        loadWebPage()
    }

    /// Goes to the web card of the middle project's links, from its application card. With no tab open, it opens
    /// the https links of the owner's note as tabs, 9 at most. Only the links of the owner's note: the owner did
    /// not choose these one by one, so a link that an AI session wrote must not load. A page loads when its tab shows.
    func showWeb() {
        guard let card, card.isProject else { return }
        if (linkTabs[card.name] ?? []).isEmpty {
            var tabs: [WebTab] = []
            let links = (card.human?.sections ?? []).flatMap(\.resources).filter(Self.isWebLink)
            for link in links {
                guard let address = URL(string: link.location), !tabs.contains(where: { $0.address == address }), tabs.count < 9 else { continue }
                tabs.append(WebTab(name: link.label, address: address))
            }
            guard !tabs.isEmpty else {
                error = "\(card.name) has no web links with an https address."
                below = .card
                return
            }
            linkTabs[card.name] = tabs
            webTabChoice[card.name] = 0
        }
        below = .app(.web)
        loadWebPage()
    }

    /// Esc or shift-up on the link card: back to the application card. The pages stay loaded.
    func hideLinks() {
        guard showsLinks else { return }
        leavePage()
        below = .card
    }

    /// Command-W: closes the tab that shows, and its page goes. With no tab left, the link card goes too.
    func closeLinkTab() {
        guard showsLinks, let (name, tabs) = pageOwner, !tabs.isEmpty else { return }
        leavePage()
        var left = tabs
        left.remove(at: webTab(name, tabs))
        guard !left.isEmpty else { return closeLinks() }
        linkTabs[name] = left
        webTabChoice[name] = min(webTab(name, tabs), left.count - 1)
        // Takes out the page of the closed tab, and loads the tab that shows now.
        loadWebPage()
    }

    /// Command-shift-W: closes the whole link card of the middle project. All its pages go, and the memory they used.
    func closeLinks() {
        guard let card else { return }
        leavePage()
        for key in webPages.keys where key.hasPrefix(card.name + "\n") { webPages[key] = nil }
        linkTabs[card.name] = nil
        webTabChoice[card.name] = nil
        if showsLinks { below = .card }
    }
}

/// What a web card shows below its title: a line with buttons and tabs, and the page.
/// `isLinks` is the card that the owner made from a project's links: it has keys to close it.
struct WebCardBody: View {
    @Environment(DeckModel.self) private var model
    let name: String
    let tabs: [WebTab]
    let isHero: Bool
    var isLinks = false

    var body: some View {
        let page = model.webPage(name, tabs), shown = model.webTab(name, tabs)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                button("chevron.left", "Back") { page?.view.goBack() }
                button("chevron.right", "Forward") { page?.view.goForward() }
                button("arrow.clockwise", "Load the page again") { page?.view.reload() }
                button("house", "Go to the tab's own address") { if let page { page.view.load(URLRequest(url: page.home)) } }
                // The tabs, when there is more than one page.
                if tabs.count > 1 {
                    HStack(spacing: 4) {
                        ForEach(Array(tabs.enumerated()), id: \.offset) { place, tab in
                            Button {
                                model.chooseWebTab(place)
                            } label: {
                                Text("\(place + 1)  \(tab.name)")
                                    .font(.system(size: 14, weight: place == shown ? .semibold : .regular))
                                    .lineLimit(1)
                                    .frame(maxWidth: 170)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 10)
                                    .frame(height: 28)
                                    .background(.white.opacity(place == shown ? 0.28 : 0.08), in: .rect(cornerRadius: 6))
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Tab \(place + 1), \(tab.name)")
                            .accessibilityAddTraits(place == shown ? .isSelected : [])
                        }
                    }
                    .padding(.leading, 10)
                }
                Spacer(minLength: 12)
                Text(hint).font(.system(size: 14)).opacity(isHero ? 0.6 : 0).lineLimit(1).minimumScaleFactor(0.6)
            }
            .disabled(page == nil || !isHero)
            if tabs.isEmpty {
                // As written: the example is Markdown, and must show as its own text, not as a link.
                Text(verbatim: "This note names no web page. Give it a list item with a link for each page:\n\n- [Name of the page](https://example.com)\n\nPress E, or use the gear, to open the note.")
                    .font(.system(size: 18))
                    .opacity(0.8)
                Spacer(minLength: 0)
            } else if let page, isHero, !model.showsBoard, model.lightbox == nil {
                // The page itself is here only for the middle card: a page does not turn and shrink as a side card does.
                WebHost(page: page)
                    .id(ObjectIdentifier(page))
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(model.pageHasKeys ? 0.7 : 0), lineWidth: 2))
            } else {
                // A side card, or a page that is not loaded yet.
                VStack(spacing: 10) {
                    Image(systemName: "globe").font(.system(size: 44)).accessibilityHidden(true)
                    Text(tabs.indices.contains(shown) ? tabs[shown].name : "").font(.system(size: 20))
                }
                .opacity(0.6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(0.08), in: .rect(cornerRadius: 10))
            }
        }
    }

    private var hint: String {
        if tabs.isEmpty { return "E edit the note     ← → card     L lightbox     esc hide" }
        let tab = tabs.count > 1 ? "1–\(tabs.count) tab" : ""
        if model.pageHasKeys && isHero {
            return ["The keys go to the page.", "⌘esc the Deck's keys", "⌘\\ fill password", "⌘[ ⌘] back, forward", "⌘R load again", tab.isEmpty ? "" : "⌘" + tab,
                    isLinks ? "⌘W close tab" : "", isLinks ? "⇧↑ applications" : ""].filter { !$0.isEmpty }.joined(separator: "     ")
        }
        return (isLinks ? ["⏎ or a click: type in the page", tab, "⌘W close tab", "⇧⌘W close all", "⇧↑ or esc applications"]
            : ["⏎ or a click: type in the page", tab, "← → card", "E edit", "L lightbox", "esc hide"]).filter { !$0.isEmpty }.joined(separator: "     ")
    }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).frame(width: 34, height: 28).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(.white.opacity(0.1), in: .rect(cornerRadius: 6))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The web card that the owner made from a project's links. It comes up in place of the project card.
struct LinkCard: View {
    let name: String
    let tabs: [WebTab]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Label("Links", systemImage: "globe").font(.system(size: 15, weight: .semibold)).opacity(0.75)
                Text(name).font(.system(size: 22, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            WebCardBody(name: name, tabs: tabs, isHero: true, isLinks: true)
        }
        .padding(24)
        .background(Color(white: 0.13))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Links of \(name), as web pages")
    }
}

/// The page's own web view, in SwiftUI. The same view comes back each time the card is in the middle.
private struct WebHost: NSViewRepresentable {
    let page: WebPage

    func makeNSView(context: Context) -> WKWebView {
        page.view.removeFromSuperview()
        return page.view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}
}
