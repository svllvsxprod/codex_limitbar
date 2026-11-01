import SwiftUI

struct CreditBalancesView: View {
    @ObservedObject var store: CreditStore
    var body: some View {
        if !store.visibleServices.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.text("credits_heading"))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(store.visibleServices) { service in
                    let state = store.states[service] ?? CreditAccountState()
                    CreditBalanceRow(service: service, state: state)
                }
            }
        }
    }
}

private struct CreditBalanceRow: View {
    let service: CreditService
    let state: CreditAccountState
    @State private var showingDetails = false

    private var balanceColor: Color {
        guard state.failure == nil else { return .orange }
        guard let fraction = state.balance?.allowance?.remainingFraction else { return .secondary }
        switch fraction {
        case ...0.2: return .red
        case ...0.5: return .orange
        default: return .green
        }
    }

    private var detail: String {
        var lines: [String] = []
        if let failure = state.failure { lines.append(failure.message) }
        if let balance = state.balance {
            if let allowance = balance.allowance {
                lines.append(L10n.format("credits_remaining_format", allowance.remainingSummary))
            }
            if let extra = balance.additionalCredits, extra > 0 {
                lines.append(L10n.format("credits_additional_format", extra.formatted()))
            }
            if let date = balance.renewsAt, date > Date() {
                lines.append(L10n.format("credits_renewal_format", date.formatted(date: .abbreviated, time: .shortened)))
            }
            lines.append(L10n.format("credits_checked_format", balance.fetchedAt.formatted(date: .abbreviated, time: .shortened)))
            if balance.planInferred { lines.append(L10n.text("credits_plan_inferred")) }
            if service == .tripoStudio, balance.allowance != nil { lines.append(L10n.text("credits_tripo_allowance_note")) }
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        Button { showingDetails.toggle() } label: {
            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    CreditServiceIcon(service: service)
                    Text(service.name).font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 4)
                    if state.failure != nil {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    } else if state.isRefreshing {
                        ProgressView().controlSize(.mini)
                    }
                    Text(state.balance?.displayValue ?? "—")
                        .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(state.failure == nil ? Color.primary : .orange)
                }.frame(height: 26)
                HStack(spacing: 8) {
                    Text(state.balance?.planName ?? L10n.text(state.balance?.unlimited == true ? "credits_unlimited" : "credits_period"))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let allowance = state.balance?.allowance {
                        Text(L10n.format("credits_remaining_format", allowance.remainingSummary)).monospacedDigit()
                    } else {
                        Text(L10n.text(state.balance?.unlimited == true ? "credits_no_limit" : "credits_cap_unavailable"))
                    }
                }
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .frame(height: 14)
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        if let allowance = state.balance?.allowance {
                            Capsule().fill(balanceColor)
                                .frame(width: geometry.size.width * allowance.remainingFraction)
                        }
                    }
                }.frame(height: 4)
                .accessibilityHidden(true)
                HStack(spacing: 6) {
                    if let balance = state.balance, let extra = balance.additionalCredits,
                       let total = balance.remaining, extra >= 0, extra <= total {
                        Text(L10n.format("credits_pool_format", (total - extra).formatted()))
                        Spacer(minLength: 4)
                        Text(L10n.format("credits_extra_short_format", extra.formatted()))
                    } else {
                        Text(L10n.text(state.balance?.unlimited == true ? "credits_no_limit" : "credits_period_balance"))
                        Spacer()
                    }
                }
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .frame(height: 14)
            }
            .padding(10)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .help(detail)
        .accessibilityHint(L10n.text("credits_details"))
        .popover(isPresented: $showingDetails, arrowEdge: .leading) {
            VStack(alignment: .leading, spacing: 8) {
                Text(service.name).font(.headline)
                Text(detail.isEmpty ? L10n.text("credits_cap_unavailable") : detail)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(16).frame(width: 300, alignment: .leading)
        }
    }
}

struct CreditSettingsView: View {
    @ObservedObject var store: CreditStore
    let back: () -> Void
    @State private var editing: CreditService?
    @State private var key = ""
    @State private var disconnecting: Set<CreditService> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.text("credits_settings")).font(.headline)
            Text(L10n.text("credits_settings_description"))
                .font(.caption).foregroundStyle(.secondary)
            ForEach(CreditService.allCases) { service in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        CreditServiceIcon(service: service)
                        Text(service.name).font(.subheadline.weight(.semibold))
                        Spacer()
                        if store.connecting.contains(service) {
                            ProgressView().controlSize(.small)
                        } else if store.connected.contains(service) {
                            Text(L10n.text("credits_connected")).font(.caption).foregroundStyle(.green)
                        }
                    }
                    Text(L10n.text("credits_" + service.rawValue + "_description"))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if service == .tripoStudio {
                        HStack {
                            Button(L10n.text(store.connected.contains(service) ? "credits_sign_in_again" : "credits_connect")) {
                                store.connectTripo()
                            }.disabled(disconnecting.contains(service))
                            disconnectButton(service)
                        }
                    } else if editing == service {
                        SecureField(L10n.text("credits_api_key"), text: $key)
                            .textFieldStyle(.roundedBorder)
                            .disabled(store.connecting.contains(service))
                        HStack {
                            Button(L10n.text("credits_save")) {
                                let submittedKey = key
                                Task {
                                    if await store.connect(service, key: submittedKey) {
                                        key = ""
                                        editing = nil
                                    }
                                }
                            }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.connecting.contains(service))
                            Button(L10n.text("cancel")) {
                                store.cancelConnection(service)
                                key = ""
                                editing = nil
                            }
                        }
                        Link(L10n.text("credits_get_key"), destination: service.settingsURL)
                            .font(.caption)
                    } else {
                        HStack {
                            Button(L10n.text(store.connected.contains(service) ? "credits_change_key" : "credits_connect")) {
                                key = ""
                                editing = service
                            }.disabled(!store.connecting.isEmpty || disconnecting.contains(service))
                            disconnectButton(service)
                        }
                    }
                    if let failure = store.states[service]?.failure {
                        Text(failure.message).font(.caption).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if service != CreditService.allCases.last { Divider() }
            }
            Button(L10n.text("back_to_limits"), action: back)
        }
        .onDisappear { key = "" }
    }

    @ViewBuilder private func disconnectButton(_ service: CreditService) -> some View {
        if store.connected.contains(service) {
            Button(L10n.text("credits_disconnect")) {
                disconnecting.insert(service)
                Task {
                    await store.disconnect(service)
                    disconnecting.remove(service)
                }
            }.disabled(disconnecting.contains(service))
        }
    }
}

/// Keep the familiar compact panel, adding scrolling only when content exceeds
/// the screen height (for example, all three connections expanded with errors).
struct MenuContentScrollView<Content: View>: View {
    @State private var contentHeight: CGFloat = 1
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .background(GeometryReader { geometry in
                    Color.clear.preference(key: MenuContentHeight.self, value: geometry.size.height)
                })
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(contentHeight, max(200, (NSScreen.main?.visibleFrame.height ?? 800) - 210)))
        .onPreferenceChange(MenuContentHeight.self) { contentHeight = max(1, $0) }
    }
}

private struct MenuContentHeight: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
