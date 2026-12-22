import Foundation
import XCTest
@testable import CodexLimitBar

@MainActor
final class CreditStoreTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var credentials: MemoryCredits!
    private var provider: FakeCreditProvider!
    private var qwen: FakeBrowser!
    private var billing: FakeBrowser!
    private var store: CreditStore!

    override func setUp() async throws {
        suite = "credit-tests-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        credentials = MemoryCredits()
        provider = FakeCreditProvider()
        qwen = FakeBrowser()
        billing = FakeBrowser()
        store = CreditStore(credentials: credentials, provider: provider, qwen: qwen, billing: billing, defaults: defaults)
    }
    override func tearDown() async throws {
        store.stop()
        defaults.removePersistentDomain(forName: suite)
    }

    func testUnconnectedServicesAreHiddenAndNeverQueried() async {
        await store.refreshAll()
        XCTAssertTrue(store.visibleServices.isEmpty)
        XCTAssertTrue(provider.calls.isEmpty)
        XCTAssertEqual(qwen.fetchCount, 0)
        XCTAssertEqual(billing.fetchCount, 0)
        XCTAssertEqual(credentials.readCount, 0)
    }

    func testSortsByTotalBalanceAndKeepsStableOrderForEqualBalances() async {
        provider.balances[.elevenLabs] = CreditBalance(remaining: 9000)
        provider.balances[.vidiq] = CreditBalance(remaining: 1000)
        _ = await store.connect(.elevenLabs, key: "test")
        _ = await store.connect(.vidiq, key: "test")
        store.signIn(.qwenCloud)
        qwen.onBalance?(CreditBalance(remaining: 2000))
        XCTAssertEqual(store.visibleServices, [.elevenLabs, .qwenCloud, .vidiq])
        provider.balances[.vidiq] = CreditBalance(remaining: 2000)
        await store.refresh(.vidiq)
        XCTAssertEqual(store.visibleServices, [.elevenLabs, .qwenCloud, .vidiq])
        provider.balances[.vidiq] = CreditBalance(remaining: nil, unlimited: true)
        await store.refresh(.vidiq)
        XCTAssertEqual(store.visibleServices, [.vidiq, .elevenLabs, .qwenCloud])
    }

    func testConnectVerifiesThenPersistsOnlySelectedService() async {
        let success = await store.connect(.elevenLabs, key: " example-key ")
        XCTAssertTrue(success)
        XCTAssertEqual(store.visibleServices, [.elevenLabs])
        XCTAssertEqual(credentials.keys[.elevenLabs], "example-key")
        XCTAssertEqual(store.states[.elevenLabs]?.balance?.remaining, 123)
        await store.refreshAll()
        XCTAssertEqual(provider.calls, [.elevenLabs, .elevenLabs])
        let restored = CreditStore(credentials: credentials, provider: provider, qwen: FakeBrowser(), billing: FakeBrowser(), defaults: defaults)
        XCTAssertEqual(restored.visibleServices, [.elevenLabs])
    }

    func testInvalidKeyDoesNotCreateConnectionOrPersistSecret() async {
        provider.failure = .authentication
        let success = await store.connect(.vidiq, key: "invalid")
        XCTAssertFalse(success)
        XCTAssertTrue(store.visibleServices.isEmpty)
        XCTAssertTrue(credentials.keys.isEmpty)
        XCTAssertEqual(store.states[.vidiq]?.failure, .authentication)
    }

    func testRefreshFailurePreservesBalanceAndMarksItStale() async {
        _ = await store.connect(.vidiq, key: "key")
        provider.failure = .network
        await store.refresh(.vidiq)
        XCTAssertEqual(store.states[.vidiq]?.balance?.remaining, 123)
        XCTAssertEqual(store.states[.vidiq]?.failure, .network)
        XCTAssertFalse(store.states[.vidiq]?.isRefreshing ?? true)
    }

    func testDisconnectHidesServiceDeletesKeyAndStopsRequests() async {
        _ = await store.connect(.vidiq, key: "key")
        await store.disconnect(.vidiq)
        await store.refreshAll()
        XCTAssertTrue(store.visibleServices.isEmpty)
        XCTAssertNil(credentials.keys[.vidiq])
        XCTAssertNil(store.states[.vidiq])
        XCTAssertEqual(provider.calls.count, 1)
    }

    func testLateConnectionResultCannotUndoCancellation() async {
        provider.suspend = true
        let connection = Task { await store.connect(.vidiq, key: "key") }
        while provider.pending == nil { await Task.yield() }
        store.cancelConnection(.vidiq)
        provider.pending?.resume(returning: CreditBalance(remaining: 999))
        provider.pending = nil
        let success = await connection.value
        XCTAssertFalse(success)
        XCTAssertTrue(store.visibleServices.isEmpty)
        XCTAssertTrue(credentials.keys.isEmpty)
    }

    func testOldConnectionsKeepWorkingAndRemovedServiceIsPruned() async {
        let key = "credits.connected-services"
        defaults.set(["elevenLabs", "tripoStudio", "vidiq"], forKey: key)
        let restored = CreditStore(credentials: credentials, provider: provider, qwen: qwen, billing: billing, defaults: defaults)
        XCTAssertEqual(restored.visibleServices, [.elevenLabs, .vidiq])
        XCTAssertEqual(defaults.stringArray(forKey: key), ["elevenLabs", "vidiq"])
        await restored.refreshAll()
        XCTAssertEqual(qwen.fetchCount + billing.fetchCount, 0)
    }

    func testMoneyAndWebConnectionsStayIndependent() async {
        store.signIn(.openAIBilling)
        billing.onBalance?(CreditBalance(remaining: 30, currencyCode: "USD"))
        provider.balances[.gptunnel] = CreditBalance(remaining: -3, currencyCode: "RUB")
        _ = await store.connect(.gptunnel, key: "example")
        XCTAssertEqual(store.visibleServices, [.openAIBilling, .gptunnel])
        await store.refreshAll()
        XCTAssertEqual(billing.fetchCount, 1)
        XCTAssertEqual(credentials.readCount, 1)
        XCTAssertEqual(qwen.fetchCount, 0)
        await store.disconnect(.openAIBilling)
        XCTAssertEqual(billing.disconnectCount, 1)
        XCTAssertEqual(qwen.disconnectCount, 0)
        XCTAssertEqual(store.visibleServices, [.gptunnel])
    }

    func testBrowserFailureDoesNotConnectAndKeyCannotBeUsedInstead() async {
        let accepted = await store.connect(.openAIBilling, key: "example")
        XCTAssertFalse(accepted)
        store.signIn(.openAIBilling)
        billing.onFailure?(.vpnUnavailable)
        XCTAssertTrue(store.visibleServices.isEmpty)
        XCTAssertEqual(store.states[.openAIBilling]?.failure, .vpnUnavailable)
        XCTAssertTrue(provider.calls.isEmpty)
    }

    func testQwenOnlyAppearsAfterRealBalanceAndDisconnectClearsSession() async {
        store.signIn(.qwenCloud)
        XCTAssertTrue(store.visibleServices.isEmpty)
        qwen.onBalance?(CreditBalance(remaining: 0))
        XCTAssertEqual(store.visibleServices, [.qwenCloud])
        XCTAssertEqual(store.states[.qwenCloud]?.balance?.remaining, 0)
        await store.disconnect(.qwenCloud)
        qwen.onBalance?(CreditBalance(remaining: 100))
        XCTAssertTrue(store.visibleServices.isEmpty)
        XCTAssertEqual(qwen.disconnectCount, 1)
    }
}

// Only accessed by the main-actor store and these main-actor tests.
private final class MemoryCredits: CreditCredentialStoring, @unchecked Sendable {
    var keys: [CreditService: String] = [:]
    var readCount = 0
    func load(_ service: CreditService) throws -> String? { readCount += 1; return keys[service] }
    func save(_ key: String, for service: CreditService) throws { keys[service] = key }
    func delete(_ service: CreditService) throws { keys[service] = nil }
}

@MainActor private final class FakeCreditProvider: CreditBalanceProviding {
    var balances: [CreditService: CreditBalance] = [:]
    var calls: [CreditService] = []
    var failure: CreditFailure?
    var suspend = false
    var pending: CheckedContinuation<CreditBalance, Error>?
    func fetch(service: CreditService, apiKey: String) async throws -> CreditBalance {
        calls.append(service)
        if let failure { throw failure }
        if suspend { return try await withCheckedThrowingContinuation { pending = $0 } }
        return balances[service] ?? CreditBalance(remaining: 123)
    }
}

@MainActor private final class FakeBrowser: BrowserBalanceProviding {
    var onBalance: ((CreditBalance) -> Void)?
    var onCancel: (() -> Void)?
    var onFailure: ((CreditFailure) -> Void)?
    var fetchCount = 0
    var disconnectCount = 0
    func openSignIn() {}
    func fetchBalance() async throws -> CreditBalance { fetchCount += 1; return CreditBalance(remaining: 17) }
    func disconnect() async { disconnectCount += 1 }
}
