import Network
import SurfCore
import SwiftUI
import WebKit

// The whole iPhone app: the hub's /surf page, full screen. That page is public (status-hub
// server/routes/surf.js) and pushes itself from /api/surf/stream, so there is nothing to sign in to and nothing
// here to refresh. What the app adds is getting the page back when it did not load (PageLoader).
@main
struct GnarcastApp: App {
    private static let log = FailureLog(place: "phone")
    @StateObject private var page = PageLoader(log: log)
    @Environment(\.scenePhase) private var phase

    init() {
        CrashReport.start { [log = Self.log] r in Task { await log.add(r) } }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                SurfPage(page: page, log: Self.log)
                switch page.state {
                case .loading: ProgressView()
                case .failed: Image(systemName: "wifi.exclamationmark").font(.title2).foregroundStyle(.secondary)
                case .shown: EmptyView()
                }
            }
            .ignoresSafeArea()
            .preferredColorScheme(.dark)
            .background(Color.black)
            .onChange(of: phase) { _, p in if p == .active { page.retryNow() } }
            .task {
                for await path in NWPathMonitor() where path.status == .satisfied { page.retryNow() }
            }
        }
    }
}

struct SurfPage: UIViewRepresentable {
    let page: PageLoader
    let log: FailureLog

    /// The page's own uncaught errors: the kind (`TypeError`) and the places in its script, never the message. It
    /// never throws: an error inside a user script reaches the page's own handler with its cause masked.
    private static let errors = """
        (() => {
          const send = (e, line, col) => { try {
            const at = [...String(e && e.stack || '').matchAll(/:(\\d+):(\\d+)/g)].slice(0, 30).map((m) => [+m[1], +m[2]]);
            if (!at.length) at.push([line | 0, col | 0]);
            webkit.messageHandlers.failure.postMessage({ kind: String(e && e.name || 'unknown').slice(0, 40), at });
          } catch (_) {} };
          addEventListener('error', (e) => send(e.error, e.lineno, e.colno));
          addEventListener('unhandledrejection', (e) => send(e.reason));
        })();
        """

    func makeCoordinator() -> Coordinator { Coordinator(page: page, log: log) }

    func makeUIView(context: Context) -> WKWebView {
        let conf = WKWebViewConfiguration()
        conf.userContentController.addUserScript(WKUserScript(source: Self.errors, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        conf.userContentController.add(context.coordinator, name: "failure")
        let wv = WKWebView(frame: .zero, configuration: conf)
        wv.navigationDelegate = context.coordinator
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.backgroundColor = .black
        // The page pads itself with env(safe-area-inset-*) (viewport-fit=cover); letting the scroll
        // view inset it as well would pad it twice.
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        page.load = { [weak wv] in wv?.load(URLRequest(url: Hub.page)) }
        // After this pass: a state published while SwiftUI is making the view is dropped.
        Task { page.start() }
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private let page: PageLoader
        private let log: FailureLog

        init(page: PageLoader, log: FailureLog) { self.page = page; self.log = log }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            guard let status = (response.response as? HTTPURLResponse)?.statusCode, status >= 400 else { return .allow }
            page.failed(status: status)
            return .cancel
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { page.finished() }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { page.ended() }

        /// Only the network's own errors. A load replaced by a newer one (cancelled), and the one refused above
        /// (WebKit's own domain), end here too and are already accounted for.
        private func failed(_ error: Error) {
            let e = error as NSError
            guard e.domain == NSURLErrorDomain, e.code != NSURLErrorCancelled else { return }
            page.failed(error)
        }

        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            let body = message.body as? [String: Any] ?? [:]
            let at = body["at"] as? [[Int]] ?? []
            var d = CrashReport.failure(NSError(domain: "js.\(body["kind"] as? String ?? "unknown")", code: 0))
            d.trace = at
            Task { [log, d] in await log.add("page-error", line: at.first?.first, col: at.first?.last, diagnostic: d) }
        }
    }
}
