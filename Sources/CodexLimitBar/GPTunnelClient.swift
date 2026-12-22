import Foundation

/// https://docs.gptunnel.ru/getting-started/balance/
@MainActor
enum GPTunnelClient {
    static func fetch(apiKey: String, session: URLSession) async throws -> CreditBalance {
        // No useWalletBalance override: a business key reports its organization's account.
        var request = URLRequest(url: URL(string: "https://gptunnel.ru/v1/balance")!)
        request.setValue(apiKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        try CreditAPIClient.check(response)
        return try parse(data)
    }

    nonisolated static func parse(_ data: Data) throws -> CreditBalance {
        struct Account: Decodable {
            let object: String
            let balance: Decimal
            let orgId: String?
        }
        guard let account = try? JSONDecoder().decode(Account.self, from: data),
              account.object == "balance" else { throw CreditFailure.malformedResponse }

        // Negative balances are valid. creditLimit is borrowing capacity, not money
        // in the wallet or a recurring plan allowance. No account IDs leave the parser.
        let label = account.orgId == nil ? "credits_gptunnel_personal" : "credits_gptunnel_organization"
        return CreditBalance(remaining: account.balance, planName: L10n.text(label), currencyCode: "RUB")
    }
}
