import WebKit
import XCTest
@testable import WispHands
@testable import WispHandsCore

/// A web view without a window and without the network, with a page that the test writes.
@MainActor
final class PageWindow: NSObject, WKNavigationDelegate, WKURLSchemeHandler {
    struct NoText: Error {}

    static let size = CGSize(width: 1000, height: 700)
    private let pages: [String: String]
    private var loaded: CheckedContinuation<Void, any Error>?

    /// Pages by their address, such as "page://one/a". Those of another host are of another site.
    private init(_ pages: [String: String]) { self.pages = pages }

    static func showing(_ html: String, besides others: [String: String] = [:]) async throws -> PageWindow {
        let window = PageWindow(others.merging(["page://one/start": html]) { $1 })
        try await window.open("page://one/start")
        return window
    }

    private lazy var view: WKWebView = {
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        setup.setURLSchemeHandler(self, forURLScheme: "page")
        let view = WKWebView(frame: CGRect(origin: .zero, size: Self.size), configuration: setup)
        view.navigationDelegate = self
        return view
    }()

    private func open(_ address: String) async throws {
        let url = try XCTUnwrap(URL(string: address))
        try await withCheckedThrowingContinuation {
            loaded = $0
            view.load(URLRequest(url: url))
        }
    }

    /// Asks as Safari does, beside the page's own code, or as Chromium does, apart from it.
    func ask(_ subject: PageQuestion.Subject, about address: String = "page://one/start", isApart: Bool = false) async throws -> String {
        let answer = try await view.evaluateJavaScript(
            PageQuestion(subject, address: address).call(PageScript.source), in: nil, contentWorld: isApart ? .defaultClient : .page
        )
        guard let text = answer as? String else { throw NoText() }
        return text
    }

    func run(_ script: String, isApart: Bool) async throws -> String {
        guard let text = try await view.evaluateJavaScript(script, in: nil, contentWorld: isApart ? .defaultClient : .page) as? String else { throw NoText() }
        return text
    }

    func value(of code: String) async throws -> Any? { try await view.evaluateJavaScript(code, in: nil, contentWorld: .page) }

    // MARK: - Loading

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(.success(())) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { finish(.failure(error)) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { finish(.failure(error)) }

    private func finish(_ result: Result<Void, any Error>) {
        loaded?.resume(with: result)
        loaded = nil
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, let html = pages[url.absoluteString] else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
        let data = Data(html.utf8)
        task.didReceive(URLResponse(url: url, mimeType: "text/html", expectedContentLength: data.count, textEncodingName: "utf-8"))
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
