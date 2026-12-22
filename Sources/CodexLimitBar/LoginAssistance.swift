import AppKit
import AuthenticationServices
import WebKit

@MainActor
final class LoginAssistance: NSObject {
    private static let shared = LoginAssistance()

    static var bitwarden: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.bitwarden.desktop")
    }

    static func openBitwarden() {
        guard let bitwarden else { return }
        NSWorkspace.shared.openApplication(at: bitwarden, configuration: .init())
    }

    static func bitwardenButton() -> NSButton? {
        guard let bitwarden else { return nil }
        let image = NSWorkspace.shared.icon(forFile: bitwarden.path)
        image.size = NSSize(width: 18, height: 18)
        let button = NSButton(image: image, target: shared, action: #selector(showVault))
        button.toolTip = L10n.text("open_bitwarden")
        button.setAccessibilityLabel(L10n.text("open_bitwarden"))
        return button
    }

    @objc private func showVault() {
        Self.openBitwarden()
    }

    static func helpButton() -> NSButton {
        let label = L10n.text("autofill_settings")
        let image = NSImage(systemSymbolName: "key.fill", accessibilityDescription: label)!
        let button = NSButton(image: image, target: shared, action: #selector(openSettings))
        button.toolTip = L10n.text("autofill_help")
        button.setAccessibilityLabel(label)
        return button
    }

    @objc private func openSettings() {
        Self.showSettings()
    }

    static func showSettings() {
        Task { try? await ASSettingsHelper.openCredentialProviderAppSettings() }
    }

    static func configure(_ configuration: WKWebViewConfiguration) {
        let script = WKUserScript(source: autocompleteHints, injectionTime: .atDocumentEnd,
                                  forMainFrameOnly: true, in: .defaultClient)
        configuration.userContentController.addUserScript(script)
    }

    // Keep the provider's own fields and security choices. Supply missing HTML
    // semantics for native AutoFill without reading field values or the pasteboard.
    static let autocompleteHints = #"""
    (() => {
      const qwenSSO = location.origin === 'https://account.alibabacloud.com' &&
        new URLSearchParams(location.search).get('client_id') === 'qwencloud';
      if (!qwenSSO && !['https://auth.openai.com', 'https://auth0.openai.com',
            'https://account.qwencloud.com', 'https://login.qwencloud.com'].includes(location.origin)) return;
      if (/(?:signup|register|forgot|reset|create-account|change-password)/i.test(location.pathname)) return;
      function annotate() {
        for (const form of document.forms) {
          if (form.autocomplete === 'off' || form.querySelector('[autocomplete~="new-password"]')) continue;
          const passwords = form.querySelectorAll('input[type="password"]');
          if (passwords.length > 1) continue;
          const identity = form.querySelectorAll('input[type="email"],input[name="email"],input[name="username"],input[id="username"],input[placeholder="Email" i]');
          if (identity.length === 1 && identity[0].type !== 'hidden' && !identity[0].hasAttribute('autocomplete')) {
            identity[0].setAttribute('autocomplete', 'username');
          }
          if (qwenSSO) {
            const code = form.querySelector('input[placeholder="Verification Code" i]');
            if (code && !code.hasAttribute('autocomplete')) code.setAttribute('autocomplete', 'one-time-code');
          }
          if (passwords.length === 1 && !passwords[0].hasAttribute('autocomplete')) {
            passwords[0].setAttribute('autocomplete', 'current-password');
          }
        }
      }
      annotate();
      new MutationObserver(annotate).observe(document.documentElement, { childList: true, subtree: true });
    })()
    """#
}
