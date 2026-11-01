import Foundation

enum CreditService: String, CaseIterable, Identifiable, Sendable {
    case tripoStudio, elevenLabs, vidiq
    var id: String { rawValue }
    var name: String {
        switch self {
        case .tripoStudio: "Tripo Studio"
        case .elevenLabs: "ElevenLabs"
        case .vidiq: "vidIQ"
        }
    }
    var settingsURL: URL {
        switch self {
        case .tripoStudio: URL(string: "https://studio.tripo3d.ai/")!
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

    var displayValue: String {
        if unlimited { return L10n.text("credits_unlimited") }
        guard let remaining else { return "—" }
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
    // Studio's public plan configuration, checked 2026-11-01. Unknown/legacy
    // and team plans deliberately have no guessed cap (team seats vary).
    static func tripo(_ type: String?) -> (name: String?, cap: Decimal?) {
        guard let type else { return (nil, nil) }
        let normalized = type.replacingOccurrences(of: "_annually", with: "")
            .replacingOccurrences(of: "_annual", with: "")
        switch normalized {
        case "basic": return ("Free", 200)
        case "starter": return ("Starter", 750)
        case "professional": return ("Professional", 3000)
        case "professional_6k": return ("Professional 6K", 6000)
        case "professional_12k": return ("Professional 12K", 12000)
        case "premium": return ("Max", 25000)
        case "team": return ("Team", nil)
        default: return (type.replacingOccurrences(of: "_", with: " ").capitalized, nil)
        }
    }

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
    var message: String {
        switch self {
        case .authentication: L10n.text("credits_auth_error")
        case .network: L10n.text("credits_network_error")
        case .rateLimited: L10n.text("credits_rate_limited")
        case .malformedResponse: L10n.text("credits_format_error")
        case .keychain: L10n.text("credits_keychain_error")
        case .signInRequired: L10n.text("credits_sign_in_required")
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
