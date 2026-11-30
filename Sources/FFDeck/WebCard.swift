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
    /// The page of a web card, when it is loaded.
    func webPage(of card: ProjectCard?) -> WebPage? { card.flatMap { webPages[$0.name] } }

    /// Loads the middle card's page when it is a web card: the first time, or again when its note has a new address.
    /// A page loads only when its card is in the middle, so the Deck does not load every page when it starts.
    func loadWebPage() {
        guard let card, let home = card.webAddress, webPages[card.name]?.home != home else { return }
        webPages[card.name] = WebPage(home: home)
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
        let page = model.webPage(of: card)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                button("chevron.left", "Back") { page?.view.goBack() }
                button("chevron.right", "Forward") { page?.view.goForward() }
                button("arrow.clockwise", "Load the page again") { page?.view.reload() }
                button("house", "Go to the card's own address") { if let page { page.view.load(URLRequest(url: page.home)) } }
                Spacer(minLength: 12)
                Text(model.pageHasKeys && isHero ? "The keys go to the page.     ⌘esc the Deck's keys     ⌘[ back     ⌘] forward     ⌘R load again"
                    : "⏎ or a click: type in the page     ← → card     E edit     L lightbox     esc hide")
                    .font(.system(size: 14))
                    .opacity(isHero ? 0.6 : 0)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .disabled(page == nil || !isHero)
            if card.webAddress == nil {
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
                    Text(card.webAddress?.host ?? "").font(.system(size: 20))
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
