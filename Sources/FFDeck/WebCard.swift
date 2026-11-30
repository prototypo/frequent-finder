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
        // Sites look for "Safari" in the browser's name. Without it some say that the browser is not supported.
        configuration.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        view = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 560), configuration: configuration)
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.load(URLRequest(url: home))
    }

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
    /// The place of the tab that shows on a web card, from 0.
    func webTab(of card: ProjectCard) -> Int { min(max(webTabChoice[card.name] ?? 0, 0), max(card.webTabs.count - 1, 0)) }

    /// A page's place in `webPages`: its card and its address, so a tab keeps its page when the note's list changes order.
    private func pageKey(_ card: ProjectCard, _ tab: WebTab) -> String { card.name + "\n" + tab.address.absoluteString }

    /// The page of the tab that shows on a web card, when it is loaded.
    func webPage(of card: ProjectCard?) -> WebPage? {
        guard let card else { return nil }
        let tabs = card.webTabs
        return tabs.isEmpty ? nil : webPages[pageKey(card, tabs[webTab(of: card)])]
    }

    /// Loads the page of the middle card's tab when it is a web card and the page is not there yet.
    /// A page loads only when its tab shows, so the Deck does not load every page when it starts.
    /// The page of a tab that is no longer in the note goes.
    func loadWebPage() {
        guard let card else { return }
        let tabs = card.webTabs
        guard !tabs.isEmpty else { return }
        let keys = Set(tabs.map { pageKey(card, $0) })
        for key in webPages.keys where key.hasPrefix(card.name + "\n") && !keys.contains(key) { webPages[key] = nil }
        let tab = tabs[webTab(of: card)]
        if webPages[pageKey(card, tab)] == nil { webPages[pageKey(card, tab)] = WebPage(home: tab.address) }
    }

    /// A number key, Command and a number, or a click on a tab: shows that tab of the middle card. `place` is from 0.
    func chooseWebTab(_ place: Int) {
        guard let card, card.webTabs.indices.contains(place), place != webTab(of: card) || webPage(of: card) == nil else { return }
        let hadKeys = pageHasKeys
        leavePage()
        webTabChoice[card.name] = place
        loadWebPage()
        // The owner was typing in a page: they type in the new one.
        if hadKeys { DispatchQueue.main.async { [weak self] in self?.usePage() } }
    }

    /// Command-shift-] and Command-shift-[: the next tab or the one before, round the tabs.
    func stepWebTab(_ by: Int) {
        guard let card, card.webTabs.count > 1 else { return }
        let count = card.webTabs.count
        chooseWebTab(((webTab(of: card) + by) % count + count) % count)
    }

    /// Return, or a click in the page: the keys go to the page, so the owner can type in it.
    func usePage() {
        guard let page = webPage(of: card), !showsBoard, lightbox == nil else { return }
        page.view.window?.makeFirstResponder(page.view)
        pageHasKeys = true
    }

    /// Command-Esc, or a click outside the page: the Deck's own keys work again.
    func leavePage() {
        guard pageHasKeys else { return }
        pageHasKeys = false
        if let page = webPage(of: card) { page.view.window?.makeFirstResponder(nil) }
    }
}

/// What a web card shows below its title: a line with buttons, and the page.
struct WebCardBody: View {
    @Environment(DeckModel.self) private var model
    let card: ProjectCard
    let isHero: Bool

    var body: some View {
        let page = model.webPage(of: card), tabs = card.webTabs, shown = model.webTab(of: card)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                button("chevron.left", "Back") { page?.view.goBack() }
                button("chevron.right", "Forward") { page?.view.goForward() }
                button("arrow.clockwise", "Load the page again") { page?.view.reload() }
                button("house", "Go to the tab's own address") { if let page { page.view.load(URLRequest(url: page.home)) } }
                // The tabs, when the note names more than one page.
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
                Text(model.pageHasKeys && isHero ? "The keys go to the page.     ⌘esc the Deck's keys     ⌘[ ⌘] back, forward     ⌘R load again\(tabs.count > 1 ? "     ⌘1–\(tabs.count) tab" : "")"
                    : "⏎ or a click: type in the page\(tabs.count > 1 ? "     1–\(tabs.count) tab" : "")     ← → card     E edit     L lightbox     esc hide")
                    .font(.system(size: 14))
                    .opacity(isHero ? 0.6 : 0)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .disabled(page == nil || !isHero)
            if tabs.isEmpty {
                Text("The `web` line of this note must be an https address. Example: `web: https://example.com`").font(.system(size: 18)).opacity(0.8)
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

/// The page's own web view, in SwiftUI. The same view comes back each time the card is in the middle.
private struct WebHost: NSViewRepresentable {
    let page: WebPage

    func makeNSView(context: Context) -> WKWebView {
        page.view.removeFromSuperview()
        return page.view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}
}
