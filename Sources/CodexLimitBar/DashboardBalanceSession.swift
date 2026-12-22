import AppKit
import WebKit

/// Each provider has a separate persistent WebKit profile. Only the small,
/// provider-specific result of a read in the main frame leaves WebKit.
@MainActor
class DashboardBalanceSession: NSObject, BrowserBalanceProviding, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    var onBalance: ((CreditBalance) -> Void)?
    var onCancel: (() -> Void)?
    var onFailure: ((CreditFailure) -> Void)?

    private let service: CreditService
    let profileID: UUID
    private let title: String
    private let help: String
    private let loginError: CreditFailure
    private let readScript: String
    private let parse: (String) throws -> CreditBalance
    private let permits: (URL) -> Bool
    private let requestGate: (any OpenAIRequestGating)?
    // Stable identifiers reopen the persisted profile on relaunch. Keep the
    // same tab between reads for providers that also use sessionStorage.
    private lazy var profile = WKWebsiteDataStore(forIdentifier: profileID)
    private var generation: UUID?
    private var signIn: Task<Void, Never>?
    private var webView: WKWebView?
    private var window: NSWindow?
    private var popups: [NSWindow] = []
    private var failure: CreditFailure?
    private var confirmed = false
    private var committed = false
    private var previousSnapshot: String?
    private lazy var connect = NSButton(title: L10n.text("credits_connect"), target: self, action: #selector(confirm))
    private lazy var instructions = NSTextField(wrappingLabelWithString: help)
    private lazy var preview = NSTextField(labelWithString: "")

    init(service: CreditService, profileID: UUID, title: String, help: String, loginError: CreditFailure,
         readScript: String, parse: @escaping (String) throws -> CreditBalance, permits: @escaping (URL) -> Bool,
         requestGate: (any OpenAIRequestGating)? = nil) {
        self.service = service
        self.profileID = profileID
        self.title = title
        self.help = help
        self.loginError = loginError
        self.readScript = readScript
        self.parse = parse
        self.permits = permits
        self.requestGate = requestGate
    }

    func openSignIn() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        signIn?.cancel()
        signIn = Task { [weak self] in
            guard let self else { return }
            do {
                let balance = try await loadDashboard(interactive: true)
                guard !Task.isCancelled else { return }
                onBalance?(balance)
            } catch {
                guard !Task.isCancelled else { return }
                onFailure?((error as? CreditFailure) ?? .network)
            }
        }
    }

    func fetchBalance() async throws -> CreditBalance {
        try await loadDashboard(interactive: false)
    }

    func disconnect() async {
        signIn?.cancel()
        closeDashboard(disconnecting: true)
        await profile.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    private func checkConnectivity() async throws {
        try Task.checkCancellation()
        if let requestGate, !(await requestGate.allowsOpenAIRequest()) { throw CreditFailure.vpnUnavailable }
        try Task.checkCancellation()
    }

    private func makeTab() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = profile
        LoginAssistance.configure(configuration)
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1040, height: 680), configuration: configuration)
        view.navigationDelegate = self
        webView = view
        return view
    }

    private func loadDashboard(interactive: Bool) async throws -> CreditBalance {
        guard window == nil else { throw CancellationError() }
        if generation != nil { closeDashboard() }
        let request = UUID()
        generation = request
        defer { if generation == request { closeDashboard() } }
        try await checkConnectivity()
        guard generation == request else { throw CancellationError() }
        let view = webView ?? makeTab()
        view.uiDelegate = interactive ? self : nil
        if interactive { present(view) }
        load(view)
        let deadline = ContinuousClock.now + .seconds(30)
        var unreadableSince: ContinuousClock.Instant?
        while generation == request {
            try await Task.sleep(for: .milliseconds(500))
            guard generation == request else { throw CancellationError() }
            if let failure { throw failure }
            let allowed = committed && view.url.map(permits) == true
            let text = allowed && !view.isLoading
                ? try? await view.evaluateJavaScript(readScript, in: nil, contentWorld: .defaultClient) as? String
                : nil
            try Task.checkCancellation()
            guard generation == request else { throw CancellationError() }
            // Some dashboards populate additional credit pools after the
            // primary quota. Wait for a stable snapshot before accepting it.
            if let text, text == previousSnapshot, committed, !view.isLoading, view.url.map(permits) == true {
                let balance = try parse(text)
                if !interactive || confirmed { return balance }
                unreadableSince = nil
                preview.stringValue = balance.displayValue
                connect.isEnabled = true
            } else if interactive {
                preview.stringValue = ""
                connect.isEnabled = false
                unreadableSince = allowed && !view.isLoading ? (unreadableSince ?? .now) : nil
            } else if ContinuousClock.now >= deadline {
                if view.isLoading { throw CreditFailure.network }
                throw allowed ? CreditFailure.malformedResponse : loginError
            }
            if interactive {
                let unreadable = unreadableSince.map { $0.duration(to: .now) >= .seconds(15) } ?? false
                let message = unreadable ? CreditFailure.malformedResponse.message : help
                if instructions.stringValue != message { instructions.stringValue = message }
            }
            previousSnapshot = text
            confirmed = false
        }
        throw CancellationError()
    }

    private func load(_ view: WKWebView) {
        failure = nil
        confirmed = false
        committed = false
        previousSnapshot = nil
        view.load(URLRequest(url: service.settingsURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25))
    }

    @objc private func confirm() { confirmed = true }

    // A federated sign-in can land on a provider home page. The user can
    // return to the dashboard without starting another sign-in.
    @objc private func returnToDashboard() {
        guard let view = webView else { return }
        let request = generation
        Task {
            do {
                try await checkConnectivity()
                if request == generation { load(view) }
            } catch let error as CreditFailure {
                if request == generation { failure = error }
            } catch {
                return
            }
        }
    }

    private func present(_ view: WKWebView) {
        let visible = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1100, height: 820)
        let frame = NSRect(x: 0, y: 0, width: min(1040, visible.width - 36), height: min(740, visible.height - 56))
        let window = NSWindow(contentRect: frame,
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.minSize = NSSize(width: 650, height: 440)
        window.title = title
        window.isReleasedWhenClosed = false
        window.delegate = self
        instructions.stringValue = help
        let reload = NSButton(title: service.name, target: self, action: #selector(returnToDashboard))
        reload.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: service.name)
        reload.imagePosition = .imageLeading
        reload.toolTip = service.settingsURL.absoluteString
        preview.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        preview.stringValue = ""
        connect.isEnabled = false
        let header = NSStackView(views: [reload, instructions])
        if let vault = LoginAssistance.bitwardenButton() { header.addArrangedSubview(vault) }
        header.addArrangedSubview(LoginAssistance.helpButton())
        header.addArrangedSubview(preview)
        header.addArrangedSubview(connect)
        header.spacing = 12
        instructions.setContentHuggingPriority(.defaultLow, for: .horizontal)
        instructions.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [header, view])
        stack.orientation = .vertical
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        window.contentView = stack
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24),
            header.widthAnchor.constraint(equalTo: view.widthAnchor)
        ])
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func closeDashboard(disconnecting: Bool = false) {
        generation = nil
        previousSnapshot = nil
        committed = false
        webView?.uiDelegate = nil
        webView?.stopLoading()
        webView?.removeFromSuperview()
        if disconnecting {
            webView = nil
        } else {
            // Park the tab locally so no dashboard scripts keep running
            // between gated requests. Only disconnect removes stored login.
            webView?.load(URLRequest(url: URL(string: "about:blank")!))
        }
        window?.delegate = nil
        window?.close()
        window = nil
        for popup in popups {
            popup.delegate = nil
            (popup.contentView as? WKWebView)?.stopLoading()
            popup.close()
        }
        popups.removeAll()
    }

    func windowWillClose(_ notification: Notification) {
        guard let closed = notification.object as? NSWindow else { return }
        if closed === window {
            signIn?.cancel()
            window = nil
            closeDashboard()
            onCancel?()
        } else {
            popups.removeAll { $0 === closed }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.request.url?.absoluteString == "about:blank" { return .allow }
        guard let request = generation else { return .cancel }
        guard action.targetFrame?.isMainFrame != false else { return .allow }
        guard action.request.url?.scheme == "https" else { return .cancel }
        if webView === self.webView, action.navigationType == .reload, let requestGate {
            let allowed = await requestGate.allowsOpenAIRequest()
            guard generation == request else { return .cancel }
            if !allowed {
                failure = .vpnUnavailable
                return .cancel
            }
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if webView === self.webView { committed = webView.url?.scheme == "https" }
        if let host = webView.url?.host { webView.window?.title = "\(title) — \(host)" }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === self.webView, (error as NSError).code != NSURLErrorCancelled { failure = .network }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFailProvisionalNavigation: navigation, withError: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === self.webView { failure = .network }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard window != nil, webView === self.webView else { return nil }
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.navigationDelegate = self
        popup.uiDelegate = self
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 720),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        sheet.contentView = popup
        sheet.title = title
        sheet.delegate = self
        popups.append(sheet)
        sheet.center()
        sheet.makeKeyAndOrderFront(nil)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        popups.first(where: { $0.contentView === webView })?.close()
    }
}
