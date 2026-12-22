import Foundation

@MainActor
final class OpenAIBillingSession: DashboardBalanceSession {
    init(requestGate: any OpenAIRequestGating = PublicServiceConnectivityGate()) {
        super.init(service: .openAIBilling, profileID: UUID(uuidString: "E24A5CDD-1079-498B-827E-BC4D87140EA1")!,
                   title: L10n.text("credits_openai_login_title"), help: L10n.text("credits_openai_login_help"),
                   loginError: .billingSignInRequired, readScript: OpenAIBilling.readScript,
                   parse: OpenAIBilling.parse, permits: OpenAIBilling.permits, requestGate: requestGate)
    }
}

/// The API credit balance is separate from the gift-card wallet, costs, and Codex limits.
enum OpenAIBilling {
    static func permits(_ url: URL) -> Bool {
        guard url.scheme == "https", url.host == "platform.openai.com",
              url.port == nil || url.port == 443, url.user == nil, url.password == nil else { return false }
        return ["/settings/organization/billing", "/settings/organization/billing/overview",
                "/account/billing", "/account/billing/overview"].contains(url.path)
    }

    // Executed in WebKit's isolated client world. Return only the displayed USD
    // amount and optional grant expiration, never page contents or credentials.
    static let readScript = #"""
    (() => {
      if (location.origin !== 'https://platform.openai.com' ||
          !/^\/(?:settings\/organization|account)\/billing(?:\/overview)?\/?$/.test(location.pathname)) return null;
      const lines = (document.body?.innerText || '').split(/\n/)
        .map(s => s.trim().replace(/\s+/g, ' ')).filter(Boolean);
      const api = /^(?:API credit balance|Баланс (?:API-кредитов|кредитов API))\s*:?\s*/i;
      const label = lines.some(s => api.test(s)) ? api : /^(?:Credit balance|Баланс кредитов)\s*:?\s*/i;
      const indices = lines.map((s, i) => label.test(s) ? i : -1).filter(i => i >= 0);
      if (indices.length !== 1) return null;
      const i = indices[0];
      // Only consider the first amount directly after the balance label. A
      // localized expiration, payment method or gift-card wallet follows it.
      const card = lines.slice(i, i + 6).join(' ').replace(label, '');
      const usd = text => {
        const en = /^([-−]?)\s*\$\s*([-−]?)\s*(\d{1,3}(?:,\d{3})+|\d+)(\.\d{1,2})?(?=$|\s|\.(?!\d))/.exec(text);
        if (en && !(en[1] && en[2])) {
          return {value:(en[1] || en[2] ? '-' : '') + en[3].replace(/,/g, '') + (en[4] || ''), length:en[0].length};
        }
        const ru = /^([-−]?)\s*(\d{1,3}(?: \d{3})+|\d+)(,\d{1,2})?\s*\$(?=$|\s|\.(?!\d))/.exec(text);
        if (!ru) return null;
        return {value:(ru[1] ? '-' : '') + ru[2].replace(/ /g, '') + (ru[3] || '').replace(',', '.'), length:ru[0].length};
      };
      const balance = usd(card);
      if (!balance) return null;
      const tail = card.slice(balance.length).trim();
      if (/^(?:\/|of\b|из\b|\$|\d)/i.test(tail)) return null;
      const en = /^Next expiration:\s*(\$[\d,.]+) on ([A-Za-z]+ \d{1,2}, \d{4})(?:\.|$)/i.exec(tail);
      const ru = /^Ближайшее истечение срока действия кредитов:\s*(\d{1,2} [а-яё]+\.? \d{4})(?: г\.?)?,\s*сумма:\s*([\d ,]+\s*\$)/i.exec(tail);
      const expiring = en ? usd(en[1]) : ru ? usd(ru[2]) : null;
      return JSON.stringify({remaining:balance.value, expiring:expiring?.value, date:en ? en[2] : ru?.[1]});
    })()
    """#

    static func parse(_ json: String) throws -> CreditBalance {
        struct Snapshot: Decodable {
            let remaining: String
            let expiring: String?
            let date: String?
        }
        func amount(_ value: String) -> Decimal? {
            guard value.wholeMatch(of: /-?[0-9]{1,18}(?:\.[0-9]{1,2})?/) != nil else { return nil }
            return Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))
        }
        guard json.utf8.count <= 512,
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: Data(json.utf8)),
              let remaining = amount(snapshot.remaining) else { throw CreditFailure.malformedResponse }
        var balance = CreditBalance(remaining: remaining, planName: "OpenAI Platform", currencyCode: "USD")
        if let rawAmount = snapshot.expiring, let expiring = amount(rawAmount),
           expiring > 0, expiring <= remaining, let date = snapshot.date {
            let formatter = DateFormatter()
            let russian = date.first?.isNumber == true
            formatter.locale = Locale(identifier: russian ? "ru_RU" : "en_US_POSIX")
            formatter.dateFormat = russian ? "d MMM yyyy" : "MMM d, yyyy"
            if let expiration = formatter.date(from: date) {
                balance.expiresAt = expiration
                balance.expiringAmount = expiring
            }
        }
        return balance
    }
}
