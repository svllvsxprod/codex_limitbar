import Foundation
import JavaScriptCore
import XCTest
@testable import CodexLimitBar

final class QwenCloudTests: XCTestCase {
    private let dashboard = """
    Individual Plan
    Essential
    Last updated 2031-05-03 12:35:00
    Status
    Active
    Remaining days
    5 days
    Expiry date
    2031-05-08 12:00:00
    Auto-renew
    In-plan Quota
    Reset time 2031-05-07 11:20:00
    Remaining
    12,345.6 (30.9%)
    Total
    40,000
    """

    // Exercise the production page reader without a network connection or browser profile.
    private func extract(_ text: String, url: URL = CreditService.qwenCloud.settingsURL) throws -> CreditBalance? {
        let context = try XCTUnwrap(JSContext())
        context.setObject(["origin": "\(url.scheme!)://\(url.host!)", "pathname": url.path],
                          forKeyedSubscript: "location" as NSString)
        context.setObject(["body": ["innerText": text]], forKeyedSubscript: "document" as NSString)
        let result = try XCTUnwrap(context.evaluateScript(QwenCloud.readScript))
        XCTAssertNil(context.exception)
        guard !result.isNull else { return nil }
        return try QwenCloud.parse(XCTUnwrap(result.toString()))
    }

    func testIndividualPlanUsesActualQuotaAndLocalResetNotExpiry() throws {
        let result = try XCTUnwrap(extract(dashboard + "\nRenew\nUpgrade\nCredit Pack\nNo Credit Packs\nUsage Details"))
        XCTAssertEqual(result.planName, "Essential")
        XCTAssertEqual(result.remaining, Decimal(string: "12345.6"))
        XCTAssertEqual(result.allowance?.remaining, result.remaining)
        XCTAssertEqual(result.allowance?.limit, 40_000)
        XCTAssertNil(result.additionalCredits)
        let date = DateComponents(timeZone: .current, year: 2031, month: 5, day: 7, hour: 11, minute: 20)
        XCTAssertEqual(result.renewsAt, Calendar(identifier: .gregorian).date(from: date))
    }

    func testBonusAndActivePacksAreSeparateFromPlanCapacity() throws {
        let result = try XCTUnwrap(extract(dashboard + "\n" + """
        Bonus Quota
        Expiry date 2031-05-07 11:20:00
        Remaining
        30 (60.0%)
        Total
        50
        Credit Pack
        2 available
        Last updated 2031-05-03 12:35:00
        Credit Pack 2
        Remaining
        900.01
        Total
        1,000.00
        Status
        Active
        Credit Pack 1
        Remaining
        0.00
        Total
        500.00
        Status
        Active
        Usage Details
        Credit Pack 3
        Remaining
        999,999.00
        Total
        1,000,000.00
        """))
        XCTAssertEqual(result.remaining, Decimal(string: "13275.61"))
        XCTAssertEqual(result.additionalCredits, Decimal(string: "930.01"))
        XCTAssertEqual(result.allowance?.remaining, Decimal(string: "12345.6"))
        XCTAssertEqual(result.allowance?.limit, 40_000)
    }

    func testZeroQuotaAndChineseLayout() throws {
        let result = try XCTUnwrap(extract("""
        个人版
        Lite 套餐
        状态
        生效中
        套餐额度
        剩余量
        0（0%）
        总量 5,000
        重置时间 2031-04-12 14:00:00
        """))
        XCTAssertEqual(result.planName, "Lite")
        XCTAssertEqual(result.remaining, 0)
        XCTAssertEqual(result.allowance?.remainingFraction, 0)
        XCTAssertNotNil(result.renewsAt)
    }

    func testNeverUsesPercentageOnlyExpiredOrUnrelatedBalances() throws {
        for text in [
            "Remaining\n999\nTotal\n1,000",
            dashboard.replacingOccurrences(of: "Active", with: "Expired"),
            dashboard.replacingOccurrences(of: "12,345.6 (30.9%)", with: "30.9%"),
            dashboard.replacingOccurrences(of: "In-plan Quota", with: "Bonus Quota"),
            dashboard + "\n" + dashboard
        ] {
            XCTAssertNil(try extract(text))
        }
        for value in ["12,34", "40,001", "3.4.5"] {
            XCTAssertThrowsError(try extract(dashboard.replacingOccurrences(of: "12,345.6", with: value))) {
                XCTAssertEqual($0 as? CreditFailure, .malformedResponse)
            }
        }
    }

    func testOnlyQwenIndividualDashboardIsRead() throws {
        XCTAssertTrue(QwenCloud.permits(CreditService.qwenCloud.settingsURL))
        for url in ["https://home.qwencloud.com.example.org/analytics/token-plan/individual",
                    "https://home.qwencloud.com/analytics/token-plan/team",
                    "http://home.qwencloud.com/analytics/token-plan/individual"] {
            let location = try XCTUnwrap(URL(string: url))
            XCTAssertFalse(QwenCloud.permits(location))
            XCTAssertNil(try extract(dashboard, url: location))
        }
    }
}
