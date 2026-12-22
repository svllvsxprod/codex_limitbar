import Foundation
import XCTest
@testable import CodexLimitBar

final class GPTunnelClientTests: XCTestCase {
    func testOrganizationDebtExcludesCreditLimit() throws {
        let response = Data(#"{"orgId":"org","userId":"owner","object":"balance","balance":-51.54,"creditLimit":15000}"#.utf8)
        let result = try GPTunnelClient.parse(response)
        XCTAssertEqual(result.remaining, Decimal(string: "-51.54"))
        XCTAssertEqual(result.currencyCode, "RUB")
        XCTAssertEqual(result.planName, L10n.text("credits_gptunnel_organization"))
        XCTAssertNil(result.allowance)
        XCTAssertNil(result.additionalCredits)
    }

    func testZeroIsDistinctFromAnInvalidOrMissingBalance() throws {
        let empty = Data(#"{"orgId":null,"object":"balance","balance":0,"creditLimit":0}"#.utf8)
        XCTAssertEqual(try GPTunnelClient.parse(empty).remaining, 0)
        for response in [
            #"{"error":{"message":"Unauthorized"}}"#,
            #"{"object":"balance","creditLimit":5000}"#,
            #"{"object":"balance","balance":null}"#,
            #"{"object":"balance","balance":"120.50"}"#,
            #"{"object":"payment","balance":120.50}"#
        ] {
            XCTAssertThrowsError(try GPTunnelClient.parse(Data(response.utf8))) { error in
                XCTAssertEqual(error as? CreditFailure, .malformedResponse)
            }
        }
    }

    @MainActor
    func testReadOnlyBalanceRequestAndInvalidKey() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GPTunnelStub.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let client = CreditAPIClient(session: session)
        let result = try await client.fetch(service: .gptunnel, apiKey: "test-only")
        XCTAssertEqual(result.remaining, Decimal(string: "120.50"))
        XCTAssertEqual(result.planName, L10n.text("credits_gptunnel_personal"))
        do {
            _ = try await client.fetch(service: .gptunnel, apiKey: "invalid")
            XCTFail("An unauthorized response must not replace the saved balance.")
        } catch {
            XCTAssertEqual(error as? CreditFailure, .authentication)
        }
    }
}

private final class GPTunnelStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.absoluteString, "https://gptunnel.ru/v1/balance")
        XCTAssertNil(request.httpBody)
        let authorized = request.value(forHTTPHeaderField: "Authorization") == "test-only"
        let response = HTTPURLResponse(url: request.url!, statusCode: authorized ? 200 : 401,
                                       httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if authorized {
            let body = #"{"orgId":null,"userId":"owner","object":"balance","balance":120.5,"creditLimit":0}"#
            client?.urlProtocol(self, didLoad: Data(body.utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}
