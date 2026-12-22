import Foundation
import JavaScriptCore
import XCTest
@testable import CodexLimitBar

final class OpenAIBillingTests: XCTestCase {
    // Run the same isolated page extractor on synthetic visible text. No WebKit
    // profile, network access or signed-in account is required.
    private func extract(_ text: String, url: URL = CreditService.openAIBilling.settingsURL) throws -> CreditBalance? {
        let context = try XCTUnwrap(JSContext())
        context.setObject(["origin": "\(url.scheme!)://\(url.host!)", "pathname": url.path],
                          forKeyedSubscript: "location" as NSString)
        context.setObject(["body": ["innerText": text]], forKeyedSubscript: "document" as NSString)
        let result = try XCTUnwrap(context.evaluateScript(OpenAIBilling.readScript))
        XCTAssertNil(context.exception)
        guard !result.isNull else { return nil }
        return try OpenAIBilling.parse(XCTUnwrap(result.toString()))
    }

    func testAPICreditsAndOnlyNextExpiringGrant() throws {
        let result = try XCTUnwrap(extract("""
        Free trial
        API credit balance
        $1,204.75

        Next expiration: $49.50 on Mar 7, 2031. View credit grants
        Wallet balance
        $99.00
        Auto recharge
        $100.00
        """))
        XCTAssertEqual(result.remaining, Decimal(string: "1204.75"))
        XCTAssertEqual(result.currencyCode, "USD")
        XCTAssertEqual(result.expiringAmount, Decimal(string: "49.50"))
        XCTAssertEqual(result.expiresAt, Calendar(identifier: .gregorian).date(from: DateComponents(year: 2031, month: 3, day: 7)))
        XCTAssertNil(result.renewsAt)
        XCTAssertNil(result.allowance)
    }

    func testRussianWebKitCurrencyAndReversedExpirationOrder() throws {
        let result = try XCTUnwrap(extract("""
        API credit balance
        1\u{202F}203,50\u{00A0}$

        Ближайшее истечение срока действия кредитов: 17 янв. 2031 г., сумма: 100,00\u{00A0}$.
        Просмотр начисленных кредитов
        Wallet balance
        0,00 $
        """))
        XCTAssertEqual(result.remaining, Decimal(string: "1203.50"))
        XCTAssertEqual(result.expiringAmount, 100)
        XCTAssertEqual(result.expiresAt, Calendar(identifier: .gregorian).date(from: DateComponents(year: 2031, month: 1, day: 17)))
        XCTAssertEqual(try extract("API credit balance 204,00 $")?.remaining, 204)
        XCTAssertEqual(try extract("Баланс кредитов API\n−7,50 $")?.remaining, Decimal(string: "-7.50"))
        XCTAssertNil(try extract("API credit balance\nNext expiration: $15.00 on Jan 3, 2031.\nWallet balance\n0,00 $"))
        XCTAssertNil(try extract("API credit balance\n200,00 €"))
    }

    func testNegativeAndZeroBalancesAreValid() throws {
        XCTAssertEqual(try extract("Credit balance\n$0.00")?.remaining, 0)
        XCTAssertEqual(try extract("API credit balance: −$3.40")?.remaining, Decimal(string: "-3.40"))
        XCTAssertEqual(try extract("API credit balance\n$-1.25")?.remaining, Decimal(string: "-1.25"))
    }

    func testNeverSubstitutesBudgetWalletOrMalformedText() throws {
        for text in [
            "Wallet balance\n$70.25\nMonthly budget\n$800.00",
            "API credit balance\nAdd to credit balance\n$5.00",
            "API credit balance\n$1,2.00",
            "API credit balance\n€134",
            "API credit balance\n$1.00\nAPI credit balance\n$2.00",
            "API credit balance\n$3.00 / $50.00"
        ] {
            XCTAssertNil(try extract(text))
        }
        XCTAssertThrowsError(try OpenAIBilling.parse(#"{"remaining":"18.05USD"}"#))
        let credit = try XCTUnwrap(extract("API credit balance\n$5\nNext expiration: $50 on Jan 1, 2031."))
        XCTAssertNil(credit.expiresAt)
        XCTAssertNil(credit.expiringAmount)
    }

    func testOnlyThePlatformBillingOverviewIsRead() throws {
        XCTAssertTrue(OpenAIBilling.permits(CreditService.openAIBilling.settingsURL))
        for url in ["https://platform.openai.com.example.org/settings/organization/billing",
                    "https://platform.openai.com/settings/organization/billing/credit-grants",
                    "http://platform.openai.com/account/billing"] {
            let location = try XCTUnwrap(URL(string: url))
            XCTAssertFalse(OpenAIBilling.permits(location))
            XCTAssertNil(try extract("API credit balance\n$8.50", url: location))
        }
    }

    @MainActor
    func testProviderProfilesReopenWithSeparateStableIdentifiers() {
        let billingID = OpenAIBillingSession().profileID
        let qwenID = QwenCloudSession().profileID
        XCTAssertNotEqual(billingID, qwenID)
        XCTAssertEqual(billingID, OpenAIBillingSession().profileID)
        XCTAssertEqual(qwenID, QwenCloudSession().profileID)
    }

    @MainActor
    func testBlockedConnectivityStopsBeforeCreatingAWebView() async {
        let session = OpenAIBillingSession(requestGate: PublicServiceConnectivityGate { _ in false })
        do {
            _ = try await session.fetchBalance()
            XCTFail("Expected the connectivity gate to block the dashboard.")
        } catch {
            XCTAssertEqual(error as? CreditFailure, .vpnUnavailable)
        }
        var failure: CreditFailure?
        session.onFailure = { failure = $0 }
        session.openSignIn()
        let deadline = ContinuousClock.now + .seconds(2)
        while failure == nil && ContinuousClock.now < deadline { await Task.yield() }
        XCTAssertEqual(failure, .vpnUnavailable)
    }
}
