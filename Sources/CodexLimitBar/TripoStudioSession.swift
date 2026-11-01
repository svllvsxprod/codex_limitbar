import AppKit
import WebKit

@MainActor
protocol TripoBalanceProviding: AnyObject {
    var onBalance: ((CreditBalance) -> Void)? { get set }
    var onCancel: (() -> Void)? { get set }
    func openSignIn()
    func fetchBalance() async throws -> CreditBalance
    func disconnect() async
}

/// Studio has a separate wallet from the developer API. Its own sign-in and
/// session renewal stay inside an isolated WebKit profile; only balance data
/// crosses the message bridge. No passwords or browser cookies are imported.
@MainActor
final class TripoStudioSession: NSObject, TripoBalanceProviding, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    var onBalance: ((CreditBalance) -> Void)?
    var onCancel: (() -> Void)?
    private var webView: WKWebView?
    private var window: NSWindow?
    private var popups: [NSWindow] = []
    private var sequence = 0
    private var latest: CreditBalance?
    private var lastFailure: CreditFailure?
    private var closingAfterSuccess = false
    private var closeAfterSignIn = false
    private let profile = WKWebsiteDataStore(forIdentifier: UUID(uuidString: "7F850D05-48D1-4E6E-91D8-610D81B2FD11")!)

    private func makeWebView() -> WKWebView {
        if let webView { return webView }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = profile
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        let content = configuration.userContentController
        content.add(self, name: "limitBarCredits")
        content.addUserScript(WKUserScript(source: Self.observerScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        self.webView = view
        view.load(URLRequest(url: CreditService.tripoStudio.settingsURL))
        return view
    }

    func openSignIn() {
        // Let connected users keep Studio open to inspect or switch accounts.
        closeAfterSignIn = latest == nil
        let view = makeWebView()
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 740),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            window.title = L10n.text("credits_tripo_login_title")
            window.isReleasedWhenClosed = false
            window.delegate = self
            let label = NSTextField(wrappingLabelWithString: L10n.text("credits_tripo_login_help"))
            label.font = .systemFont(ofSize: 13)
            let stack = NSStackView(views: [label, view])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 12
            stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
            view.translatesAutoresizingMaskIntoConstraints = false
            label.translatesAutoresizingMaskIntoConstraints = false
            window.contentView = stack
            NSLayoutConstraint.activate([
                view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24),
                label.widthAnchor.constraint(equalTo: view.widthAnchor)
            ])
            window.center()
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // An existing session can connect immediately without asking for credentials again.
        Task { _ = try? await fetchBalance() }
    }

    func fetchBalance() async throws -> CreditBalance {
        let before = sequence
        lastFailure = nil
        let view = makeWebView()
        let refreshed = (try? await view.evaluateJavaScript("window.__limitBarRefreshCredits?.() ?? false")) as? Bool ?? false
        if !refreshed && !view.isLoading { view.reload() }
        var retriedSession = false
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(200))
            guard self.webView === view else { throw CancellationError() }
            if sequence > before, let latest { return latest }
            if let lastFailure {
                if lastFailure == .signInRequired && !retriedSession {
                    retriedSession = true
                    self.lastFailure = nil
                    view.reload()
                } else {
                    throw lastFailure
                }
            }
        }
        throw CreditFailure.signInRequired
    }

    func disconnect() async {
        closingAfterSuccess = true
        window?.close()
        popups.forEach { $0.close() }
        popups.removeAll()
        window = nil
        webView?.stopLoading()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "limitBarCredits")
        webView = nil
        latest = nil
        lastFailure = nil
        sequence = 0
        await profile.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        closingAfterSuccess = false
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.webView === webView, message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.protocol == "https",
              message.frameInfo.securityOrigin.host == "studio.tripo3d.ai",
              let text = message.body as? String, text.utf8.count < 4096,
              let data = text.data(using: .utf8) else { return }
        if text == "unauthorized" { lastFailure = .signInRequired; return }
        guard let balance = try? CreditResponseParser.tripo(data) else { lastFailure = .malformedResponse; return }
        latest = balance
        sequence += 1
        lastFailure = nil
        onBalance?(balance)
        if closeAfterSignIn, window?.isVisible == true {
            closeAfterSignIn = false
            closingAfterSuccess = true
            window?.orderOut(nil)
            popups.forEach { $0.close() }
            popups.removeAll()
            closingAfterSuccess = false
        }
    }

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === window, !closingAfterSuccess { onCancel?() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { lastFailure = .network }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard navigationAction.request.url?.scheme == "https" || navigationAction.request.url?.scheme == "about" else { return nil }
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.uiDelegate = self
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 720),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = popup
        window.title = "Tripo Studio"
        popups.append(window)
        window.center()
        window.makeKeyAndOrderFront(nil)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        popups.first(where: { $0.contentView === webView })?.close()
        popups.removeAll(where: { $0.contentView === webView })
    }

    // Observes the same read-only payment response that renders the Studio wallet.
    // The replay request and its credentials never leave the page's JS context.
    static let observerScript = #"""
    (() => {
      if (location.origin !== 'https://studio.tripo3d.ai') return;
      const originalFetch = window.fetch.bind(window);
      let paymentRequest = null;
      const isPayment = request => {
        const url = new URL(request.url);
        return request.method === 'GET' && url.protocol === 'https:' &&
          (url.hostname === 'tripo3d.ai' || url.hostname.endsWith('.tripo3d.ai')) &&
          url.pathname === '/v2/studio/user/profile/payment';
      };
      const report = async response => {
        if (response.status === 401 || response.status === 403) {
          window.webkit.messageHandlers.limitBarCredits.postMessage('unauthorized');
          return;
        }
        if (!response.ok) return;
        const body = await response.clone().json();
        const count = body?.data?.wallet?.total_credit;
        if (body.code !== 0 || typeof count !== 'number' || !Number.isFinite(count) || count < 0) return;
        const expiring = body.data.wallet.expiring_credit;
        const type = body.data.member?.type;
        window.webkit.messageHandlers.limitBarCredits.postMessage(JSON.stringify({
          code: 0, data: {
            wallet: {total_credit: count,
              expiring_credit: typeof expiring === 'number' && Number.isFinite(expiring) && expiring >= 0 ? expiring : null},
            member: {type: typeof type === 'string' && /^[a-z0-9_]{1,64}$/.test(type) ? type : null}
          }
        }));
      };
      window.fetch = async (input, init) => {
        let request;
        try {
          const candidate = {url: typeof input === 'string' ? new URL(input, location.href).href : input.url,
                             method: (init?.method || input?.method || 'GET').toUpperCase()};
          if (isPayment(candidate)) request = new Request(input instanceof Request ? input.clone() : input, init);
        } catch (_) {}
        const response = await originalFetch(input, init);
        if (request && isPayment(request)) {
          paymentRequest = request;
          report(response).catch(() => {});
        }
        return response;
      };
      window.__limitBarRefreshCredits = () => {
        if (!paymentRequest) return false;
        const request = new Request(paymentRequest, {signal: AbortSignal.timeout(15000)});
        originalFetch(request).then(report).catch(() => {});
        return true;
      };
    })();
    """#
}
