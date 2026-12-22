import Foundation

@MainActor
final class QwenCloudSession: DashboardBalanceSession {
    init() {
        super.init(
            service: .qwenCloud,
            profileID: UUID(uuidString: "94100614-9B0C-4A9A-AE10-D472370E4E13")!,
            title: L10n.text("credits_qwen_login_title"),
            help: L10n.text("credits_qwen_login_help"),
            loginError: .signInRequired,
            readScript: QwenCloud.readScript,
            parse: QwenCloud.parse,
            permits: QwenCloud.permits
        )
    }
}

enum QwenCloud {
    static func permits(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "home.qwencloud.com" &&
            (url.port == nil || url.port == 443) && url.user == nil && url.password == nil &&
            url.path == "/analytics/token-plan/individual"
    }

    // The Individual Token Plan is distinct from the pay-as-you-go account.
    // Only numeric quota fields, the plan label and its local reset time leave WebKit.
    static let readScript = #"""
    (() => {
      if (location.origin !== 'https://home.qwencloud.com' ||
          !/^\/analytics\/token-plan\/individual\/?$/.test(location.pathname)) return null;
      const lines = (document.body?.innerText || '').split(/\n/)
        .map(s => s.trim().replace(/\s+/g, ' ')).filter(Boolean);
      const heading = /^(?:In-plan Quota|套餐额度)$/;
      const i = lines.findIndex(s => heading.test(s));
      if (i < 0 || lines.slice(i + 1).some(s => heading.test(s))) return null;
      const details = lines.slice(0, i).join(' ');
      const plan = /(?:Individual Plan|个人版) (Lite|Essential|Standard|Pro)(?: 套餐)?(?: |$)/.exec(details);
      if (!plan || !/(?:Status Active|状态 生效中)(?: |$)/.test(details)) return null;

      // The compact layout puts Reset time after the amounts. Neither the
      // subscription expiry nor a pack expiry is a quota reset.
      function card(index) {
        const text = lines.slice(index + 1, index + 8).join(' ');
        const amounts = text.replace(/^(?:Reset time|重置时间|Expiry date|到期时间) (?:[\d-]+ [\d:]+|-) /, '');
        const match = /^(?:Remaining|剩余量) ([\d,.]+)(?: ?[(（]\d+(?:\.\d+)?%[)）])? (?:Total|总量) ([\d,.]+)(?= |$)/.exec(amounts);
        if (!match) return null;
        const reset = /(?:Reset time|重置时间) (\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)(?: |$)/.exec(text);
        return {remaining: match[1], total: match[2], reset: reset && reset[1]};
      }
      const quota = card(i);
      if (!quota) return null;
      const extras = [];
      const seen = new Set();
      for (let j = i + 1; j < lines.length; j++) {
        if (/^(?:Usage Details|用量详情)$/.test(lines[j])) break;
        if (!/^(?:Bonus Quota|赠送额度|(?:Credit Pack|加油包) \d+)$/.test(lines[j])) continue;
        const extra = card(j);
        if (!extra || seen.has(lines[j])) return null;
        seen.add(lines[j]);
        extras.push(extra);
      }
      return JSON.stringify({plan: plan[1], quota, extras});
    })()
    """#

    static func parse(_ json: String) throws -> CreditBalance {
        struct Pool: Decodable {
            let remaining: String
            let total: String
            let reset: String?

            func allowance() throws -> CreditAllowance {
                func amount(_ text: String) -> Decimal? {
                    guard text.wholeMatch(of: /(?:[0-9]{1,3}(?:,[0-9]{3}){1,5}|[0-9]{1,18})(?:\.[0-9]{1,2})?/) != nil else {
                        return nil
                    }
                    return Decimal(string: text.replacingOccurrences(of: ",", with: ""), locale: Locale(identifier: "en_US_POSIX"))
                }
                guard let left = amount(remaining), let cap = amount(total),
                      let allowance = CreditAllowance(remaining: left, limit: cap) else {
                    throw CreditFailure.malformedResponse
                }
                return allowance
            }
        }
        struct Snapshot: Decodable {
            let plan: String
            let quota: Pool
            let extras: [Pool]
        }
        guard json.utf8.count <= 1024,
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: Data(json.utf8)),
              ["Lite", "Essential", "Standard", "Pro"].contains(snapshot.plan),
              snapshot.extras.count <= 6 else { throw CreditFailure.malformedResponse }
        let allowance = try snapshot.quota.allowance()
        let extra = try snapshot.extras.reduce(Decimal.zero) { try $0 + $1.allowance().remaining }
        var reset: Date?
        if let text = snapshot.quota.reset {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .current
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            reset = formatter.date(from: text)
        }
        return CreditBalance(remaining: allowance.remaining + extra, renewsAt: reset,
                             planName: snapshot.plan, allowance: allowance,
                             additionalCredits: extra > 0 ? extra : nil)
    }
}
