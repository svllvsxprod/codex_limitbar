import Foundation
import XCTest
@testable import CodexLimitBar

final class CreditResponseParserTests: XCTestCase {
    func testElevenLabsUsesAccountAllowanceRatherThanHardcodedTier() throws {
        let balance = try CreditResponseParser.elevenLabs(Data(#"{"tier":"creator","character_count":20000,"character_limit":150000,"next_character_count_reset_unix":1893456000}"#.utf8))
        XCTAssertEqual(balance.planName, "Creator")
        XCTAssertEqual(balance.remaining, 130000)
        XCTAssertEqual(balance.allowance?.limit, 150000)
        XCTAssertEqual(balance.allowance?.used, 20000)
        XCTAssertNil(balance.additionalCredits)
    }

    func testVidiqBonusDoesNotReducePlanUsage() throws {
        let balance = try CreditResponseParser.vidiq(Data(#"{"type":"limited","totalCredits":1800,"renewableCredits":1500,"maxRenewableCredits":2000,"addOnCredits":300}"#.utf8))
        XCTAssertEqual(balance.remaining, 1800)
        XCTAssertEqual(balance.allowance?.used, 500)
        XCTAssertEqual(balance.allowance?.remainingFraction, 0.75)
        XCTAssertEqual(balance.additionalCredits, 300)
        XCTAssertEqual(balance.planName, "Boost")
        XCTAssertTrue(balance.planInferred)
    }

    func testVidiqUnknownAndUnlimitedPlansAreNotGuessed() throws {
        let custom = try CreditResponseParser.vidiq(Data(#"{"type":"limited","totalCredits":900,"renewableCredits":900,"maxRenewableCredits":1700}"#.utf8))
        XCTAssertNil(custom.planName)
        XCTAssertEqual(custom.allowance?.limit, 1700)
        let unlimited = try CreditResponseParser.vidiq(Data(#"{"type":"unlimited"}"#.utf8))
        XCTAssertNil(unlimited.allowance)
        XCTAssertEqual(CreditPlans.vidiq(cap: 6000), "Max / Coaching")
    }

    func testUsageBarHandlesOverageZeroAndInvalidCaps() {
        XCTAssertEqual(CreditAllowance(used: 120, limit: 100)?.remainingFraction, 0)
        XCTAssertEqual(CreditAllowance(remaining: 100, limit: 100)?.remainingFraction, 1)
        XCTAssertNil(CreditAllowance(used: 0, limit: 0))
        XCTAssertNil(CreditAllowance(remaining: 200, limit: 100))
        XCTAssertNil(CreditAllowance(used: -1, limit: 100))
    }

    func testElevenLabsSubscriptionRemainingAndOverage() throws {
        let balance = try CreditResponseParser.elevenLabs(Data(#"{"character_count":2500,"character_limit":10000,"next_character_count_reset_unix":1800000000}"#.utf8))
        XCTAssertEqual(balance.remaining, 7500)
        XCTAssertEqual(balance.renewsAt, Date(timeIntervalSince1970: 1800000000))
        let overage = try CreditResponseParser.elevenLabs(Data(#"{"character_count":11000,"character_limit":10000}"#.utf8))
        XCTAssertEqual(overage.remaining, 0)
    }

    func testMissingOrInvalidElevenLabsDataIsNotZero() {
        for json in [#"{}"#, #"{"character_limit":10000}"#, #"{"character_count":null,"character_limit":10000}"#, #"{"character_count":-1,"character_limit":10000}"#] {
            XCTAssertThrowsError(try CreditResponseParser.elevenLabs(Data(json.utf8)))
        }
    }

    func testVidiqTotalIncludesAddOnsWithoutDoubleCounting() throws {
        let data = Data(#"{"type":"limited","totalCredits":1800,"renewableCredits":1500,"maxRenewableCredits":2000,"addOnCredits":300,"renewableResetsAt":"2026-11-20T00:00:00.000Z"}"#.utf8)
        let balance = try CreditResponseParser.vidiq(data)
        XCTAssertEqual(balance.remaining, 1800)
        XCTAssertNotNil(balance.renewsAt)
    }

    func testVidiqUnlimitedAndMissingBalances() throws {
        let balance = try CreditResponseParser.vidiq(Data(#"{"type":"unlimited","totalCredits":null,"renewableCredits":null}"#.utf8))
        XCTAssertTrue(balance.unlimited)
        XCTAssertNil(balance.remaining)
        XCTAssertThrowsError(try CreditResponseParser.vidiq(Data(#"{"type":"limited","totalCredits":null}"#.utf8)))
    }

    func testMCPStructuredAndTextResults() throws {
        let body: [String: Any] = ["type": "limited", "totalCredits": 42]
        let structured = try CreditResponseParser.vidiqRPC(["result": ["structuredContent": body]])
        let text = try CreditResponseParser.vidiqRPC(["result": ["content": [["type": "text", "text": #"{"type":"limited","totalCredits":42}"#]]]])
        XCTAssertEqual(structured.remaining, text.remaining)
        XCTAssertEqual(text.remaining, 42)
        XCTAssertThrowsError(try CreditResponseParser.vidiqRPC(["result": ["isError": true, "structuredContent": body]]))
    }

    func testRPCIgnoresNotificationsAndOtherIDs() throws {
        XCTAssertNil(try CreditResponseParser.rpcEvent(#"{"jsonrpc":"2.0","method":"notifications/message","params":{}}"#, id: 2))
        XCTAssertNil(try CreditResponseParser.rpcEvent(#"{"id":1,"result":{}}"#, id: 2))
        XCTAssertNotNil(try CreditResponseParser.rpcEvent(#"{"id":2,"result":{}}"#, id: 2))
        XCTAssertThrowsError(try CreditResponseParser.rpcEvent(#"{"id":2,"error":{"code":-1}}"#, id: 2))
    }
}
