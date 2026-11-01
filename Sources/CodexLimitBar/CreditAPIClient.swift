import Foundation

// API keys are never forwarded across redirects or placed in URLs.
private final class CreditRedirectPolicy: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class CreditAPIClient: CreditBalanceProviding {
    private let session: URLSession
    init(session: URLSession? = nil) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        self.session = session ?? URLSession(configuration: configuration, delegate: CreditRedirectPolicy(), delegateQueue: nil)
    }

    func fetch(service: CreditService, apiKey: String) async throws -> CreditBalance {
        do {
            switch service {
            case .elevenLabs:
                var request = URLRequest(url: URL(string: "https://api.elevenlabs.io/v1/user/subscription")!)
                request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
                let (data, response) = try await session.data(for: request)
                try Self.check(response)
                return try CreditResponseParser.elevenLabs(data)
            case .vidiq:
                return try await vidiq(apiKey)
            case .tripoStudio:
                throw CreditFailure.signInRequired
            }
        } catch let error as CreditFailure { throw error }
        catch is CancellationError { throw CancellationError() }
        catch { throw CreditFailure.network }
    }

    private static func check(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse else { throw CreditFailure.network }
        switch response.statusCode {
        case 200..<300: return
        case 401, 403: throw CreditFailure.authentication
        case 429: throw CreditFailure.rateLimited
        default: throw CreditFailure.network
        }
    }

    private func vidiq(_ key: String) async throws -> CreditBalance {
        let (hello, sessionID) = try await rpc(key: key, method: "initialize", id: 1, params: [
            "protocolVersion": "2025-03-26", "capabilities": [:],
            "clientInfo": ["name": "CodexLimitBar", "version": "0.5.0"]
        ])
        let version = (hello["result"] as? [String: Any])?["protocolVersion"] as? String ?? "2025-03-26"
        _ = try await rpc(key: key, method: "notifications/initialized", id: nil,
                          params: [:], sessionID: sessionID, version: version)
        let (response, _) = try await rpc(key: key, method: "tools/call", id: 2,
                                         params: ["name": "vidiq_balance", "arguments": [:]],
                                         sessionID: sessionID, version: version)
        return try CreditResponseParser.vidiqRPC(response)
    }

    private func rpc(key: String, method: String, id: Int?, params: [String: Any],
                     sessionID: String? = nil, version: String? = nil) async throws -> ([String: Any], String?) {
        var request = URLRequest(url: URL(string: "https://mcp.vidiq.com/mcp")!)
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let sessionID { request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id") }
        if let version { request.setValue(version, forHTTPHeaderField: "MCP-Protocol-Version") }
        var body: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
        if let id { body["id"] = id }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (bytes, response) = try await session.bytes(for: request)
        try Self.check(response)
        let http = response as! HTTPURLResponse
        let nextSession = http.value(forHTTPHeaderField: "Mcp-Session-Id") ?? sessionID
        guard let id else { return ([:], nextSession) }
        if http.mimeType == "text/event-stream" {
            var event: [String] = []
            var size = 0
            for try await line in bytes.lines {
                try Task.checkCancellation()
                size += line.utf8.count
                guard size < 1_000_000 else { throw CreditFailure.malformedResponse }
                if line.isEmpty {
                    if let result = try CreditResponseParser.rpcEvent(event.joined(separator: "\n"), id: id) {
                        return (result, nextSession)
                    }
                    event.removeAll()
                } else if line.hasPrefix("data:") {
                    event.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                }
            }
            if let result = try CreditResponseParser.rpcEvent(event.joined(separator: "\n"), id: id) {
                return (result, nextSession)
            }
            throw CreditFailure.malformedResponse
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1_000_000 else { throw CreditFailure.malformedResponse }
            data.append(byte)
        }
        guard let result = try CreditResponseParser.rpcEvent(String(decoding: data, as: UTF8.self), id: id) else {
            throw CreditFailure.malformedResponse
        }
        return (result, nextSession)
    }
}

enum CreditResponseParser {
    static func elevenLabs(_ data: Data) throws -> CreditBalance {
        struct Subscription: Decodable {
            let tier: String?
            let character_count: Decimal
            let character_limit: Decimal
            let next_character_count_reset_unix: Double?
        }
        guard let value = try? JSONDecoder().decode(Subscription.self, from: data),
              value.character_count >= 0, value.character_limit >= 0 else { throw CreditFailure.malformedResponse }
        return CreditBalance(remaining: max(0, value.character_limit - value.character_count),
                             renewsAt: value.next_character_count_reset_unix.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil },
                             planName: value.tier?.replacingOccurrences(of: "_", with: " ").capitalized,
                             allowance: CreditAllowance(used: value.character_count, limit: value.character_limit))
    }

    static func tripo(_ data: Data) throws -> CreditBalance {
        struct Response: Decodable {
            let code: Int
            let data: Payment
            struct Payment: Decodable {
                let wallet: Wallet
                let member: Member?
                struct Member: Decodable { let type: String? }
                struct Wallet: Decodable {
                    let total_credit: Decimal
                    let expiring_credit: Decimal?
                }
            }
        }
        guard let value = try? JSONDecoder().decode(Response.self, from: data),
              value.code == 0, value.data.wallet.total_credit >= 0 else { throw CreditFailure.malformedResponse }
        let wallet = value.data.wallet
        let plan = CreditPlans.tripo(value.data.member?.type)
        let periodRemaining = wallet.expiring_credit.flatMap { $0 >= 0 && $0 <= wallet.total_credit ? $0 : nil }
        let allowance = plan.cap.flatMap { cap in periodRemaining.flatMap { CreditAllowance(remaining: $0, limit: cap) } }
        return CreditBalance(remaining: wallet.total_credit, planName: plan.name,
                             allowance: allowance,
                             additionalCredits: periodRemaining.map { wallet.total_credit - $0 })
    }

    static func rpcEvent(_ text: String, id: Int) throws -> [String: Any]? {
        guard !text.isEmpty, let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["id"] as? Int == id else { return nil }
        guard object["error"] == nil, object["result"] != nil else { throw CreditFailure.malformedResponse }
        return object
    }

    static func vidiqRPC(_ object: [String: Any]) throws -> CreditBalance {
        guard let result = object["result"] as? [String: Any], result["isError"] as? Bool != true else {
            throw CreditFailure.authentication
        }
        if let structured = result["structuredContent"] as? [String: Any] {
            return try vidiq(JSONSerialization.data(withJSONObject: structured))
        }
        for block in result["content"] as? [[String: Any]] ?? [] {
            if block["type"] as? String == "text", let text = block["text"] as? String,
               let data = text.data(using: .utf8), let balance = try? vidiq(data) { return balance }
        }
        throw CreditFailure.malformedResponse
    }

    static func vidiq(_ data: Data) throws -> CreditBalance {
        struct Balance: Decodable {
            let type: String
            let totalCredits: Decimal?
            let renewableResetsAt: String?
            let renewableCredits: Decimal?
            let maxRenewableCredits: Decimal?
            let addOnCredits: Decimal?
        }
        guard let value = try? JSONDecoder().decode(Balance.self, from: data) else { throw CreditFailure.malformedResponse }
        if value.type == "unlimited" { return CreditBalance(remaining: nil, unlimited: true) }
        guard value.type == "limited", let total = value.totalCredits, total >= 0 else { throw CreditFailure.malformedResponse }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let reset = value.renewableResetsAt.flatMap { text -> Date? in
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: text)
        }
        let allowance = value.maxRenewableCredits.flatMap { cap in
            value.renewableCredits.flatMap { CreditAllowance(remaining: $0, limit: cap) }
        }
        let plan = CreditPlans.vidiq(cap: value.maxRenewableCredits)
        return CreditBalance(remaining: total, renewsAt: reset, planName: plan, planInferred: plan != nil,
                             allowance: allowance, additionalCredits: value.addOnCredits.flatMap { $0 >= 0 ? $0 : nil })
    }
}
