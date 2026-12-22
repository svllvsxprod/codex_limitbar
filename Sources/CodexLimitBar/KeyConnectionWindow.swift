import AppKit
import SwiftUI

/// Transient menu popovers close when the user switches to a password manager.
/// Keep the key editor alive in its own window until confirmed or cancelled.
@MainActor
final class KeyConnectionWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private weak var store: CreditStore?
    private var service: CreditService?

    func show(_ service: CreditService, store: CreditStore) {
        guard !service.usesBrowser else { return }
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        self.service = service
        self.store = store
        let editor = KeyConnectionEditor(service: service, store: store) { [weak self] in self?.window?.close() }
        let controller = NSHostingController(rootView: editor)
        controller.sizingOptions = [.preferredContentSize, .minSize]
        let window = NSWindow(contentViewController: controller)
        window.title = L10n.format("credits_key_for_format", service.name)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        if let service, store?.connecting.contains(service) == true { store?.cancelConnection(service) }
        window = nil
        service = nil
    }
}

private struct KeyConnectionEditor: View {
    let service: CreditService
    @ObservedObject var store: CreditStore
    let close: () -> Void
    @State private var key = ""
    @FocusState private var focused: Bool
    private var busy: Bool { store.connecting.contains(service) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                CreditServiceIcon(service: service)
                Text(service.name).font(.headline)
                Spacer()
                Link(L10n.text("credits_get_key"), destination: service.settingsURL)
            }
            Text(L10n.text("credits_" + service.rawValue + "_description"))
            HStack {
                SecureField(L10n.format("credits_key_for_format", service.name), text: $key)
                    .textContentType(.password)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .accessibilityIdentifier("api-key-" + service.rawValue)
                Button(L10n.text("edit_paste")) {
                    if let pasted = NSPasteboard.general.string(forType: .string) {
                        key = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                        focused = true
                    }
                }
            }
            .disabled(busy)
            Text(L10n.text("credits_key_advice"))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                if LoginAssistance.bitwarden != nil {
                    Button(L10n.text("open_bitwarden")) { LoginAssistance.openBitwarden() }
                }
                Button(L10n.text("autofill_settings")) { LoginAssistance.showSettings() }
            }.controlSize(.small)
            if let failure = store.states[service]?.failure {
                Text(failure.message).font(.caption).foregroundStyle(.orange)
            }
            Divider()
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(L10n.text("cancel"), action: close).keyboardShortcut(.cancelAction)
                Button(L10n.text("credits_save")) {
                    Task {
                        if await store.connect(service, key: key) {
                            key = ""
                            close()
                        }
                    }
                }
                .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
                .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
        .padding(20)
        .frame(width: 448)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { focused = true }
        .onDisappear { key = "" }
    }
}
