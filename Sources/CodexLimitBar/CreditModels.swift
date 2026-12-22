import Foundation

enum CreditService: String, CaseIterable, Identifiable, Sendable {
    case qwenCloud, openAIBilling, gptunnel, elevenLabs, vidiq
    var usesBrowser: Bool { self == .qwenCloud || self == .openAIBilling }
    var isMonetary: Bool { self == .openAIBilling || self == .gptunnel }
    var id: String { rawValue }
    var name: String {
        switch self {
        case .qwenCloud: "QwenCloud"
        case .openAIBilling: "OpenAI API"
        case .gptunnel: "GPTunnel"
        case .elevenLabs: "ElevenLabs"
        case .vidiq: "vidIQ"
        }
    }
    var settingsURL: URL {
        switch self {
        case .qwenCloud: URL(string: "https://home.qwencloud.com/analytics/token-plan/individual?region=ap-southeast-1")!
        case .openAIBilling: URL(string: "https://platform.openai.com/settings/organization/billing/overview")!
        case .gptunnel: URL(string: "https://gptunnel.ru/profile")!
        case .elevenLabs: URL(string: "https://elevenlabs.io/app/settings/api-keys")!
        case .vidiq: URL(string: "https://app.vidiq.com/account/settings/mcp")!
        }
    }
}

struct CreditBalance: Equatable, Sendable {
    let remaining: Decimal?
    var unlimited = false
    var renewsAt: Date?
    var fetchedAt = Date()
    var planName: String?
    var planInferred = false
    var allowance: CreditAllowance?
    var additionalCredits: Decimal?
    var currencyCode: String?
    var expiresAt: Date?
    var expiringAmount: Decimal?

    var expirationSummary: String? {
        guard let expiresAt, let expiringAmount, let currencyCode else { return nil }
        return L10n.format("credits_expiration_format", expiringAmount.formatted(.currency(code: currencyCode)),
                           expiresAt.formatted(date: .abbreviated, time: .omitted))
    }

    var displayValue: String {
        if unlimited { return L10n.text("credits_unlimited") }
        guard let remaining else { return "—" }
        if let currencyCode { return remaining.formatted(.currency(code: currencyCode)) }
        return remaining.formatted(.number.precision(.fractionLength(0...2)))
    }
}

/// A known period budget. Extra credit pools must not change its denominator.
struct CreditAllowance: Equatable, Sendable {
    let used: Decimal
    let limit: Decimal

    init?(used: Decimal, limit: Decimal) {
        guard used >= 0, limit > 0 else { return nil }
        self.used = used
        self.limit = limit
    }

    init?(remaining: Decimal, limit: Decimal) {
        guard remaining >= 0, remaining <= limit else { return nil }
        self.init(used: limit - remaining, limit: limit)
    }

    var remaining: Decimal { max(0, limit - used) }
    var remainingFraction: Double { NSDecimalNumber(decimal: remaining / limit).doubleValue }
    var remainingSummary: String { "\(remaining.formatted()) / \(limit.formatted())" }
}

enum CreditPlans {
    // MCP provides the actual allowance, but no plan name. These labels are
    // an explicitly disclosed match against vidIQ's published allowance table.
    static func vidiq(cap: Decimal?) -> String? {
        switch cap {
        case 150: "Free"
        case 1000: "Pro"
        case 2000, 2500, 3000: "Boost"
        case 6000: "Max / Coaching"
        case 8000, 10000: "Max"
        default: nil
        }
    }
}

enum CreditFailure: Error, Equatable, Sendable {
    case authentication, network, rateLimited, malformedResponse, keychain, signInRequired
    case billingSignInRequired, vpnUnavailable
    var message: String {
        switch self {
        case .authentication: L10n.text("credits_auth_error")
        case .network: L10n.text("credits_network_error")
        case .rateLimited: L10n.text("credits_rate_limited")
        case .malformedResponse: L10n.text("credits_format_error")
        case .keychain: L10n.text("credits_keychain_error")
        case .signInRequired: L10n.text("credits_sign_in_required")
        case .billingSignInRequired: L10n.text("credits_billing_sign_in_required")
        case .vpnUnavailable: L10n.text("failure_vpn_unavailable")
        }
    }
}

struct CreditAccountState: Equatable {
    var balance: CreditBalance?
    var isRefreshing = false
    var failure: CreditFailure?
}

@MainActor
protocol CreditBalanceProviding {
    func fetch(service: CreditService, apiKey: String) async throws -> CreditBalance
}

protocol CreditCredentialStoring: Sendable {
    func load(_ service: CreditService) throws -> String?
    func save(_ key: String, for service: CreditService) throws
    func delete(_ service: CreditService) throws
}

@MainActor
protocol BrowserBalanceProviding: AnyObject {
    var onBalance: ((CreditBalance) -> Void)? { get set }
    var onCancel: (() -> Void)? { get set }
    var onFailure: ((CreditFailure) -> Void)? { get set }
    func openSignIn()
    func fetchBalance() async throws -> CreditBalance
    func disconnect() async
}
