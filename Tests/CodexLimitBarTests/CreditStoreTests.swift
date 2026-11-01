import Foundation
import XCTest
@testable import CodexLimitBar

@MainActor
final class CreditStoreTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var credentials: MemoryCredits!
    private var provider: FakeCreditProvider!
    private var tripo: FakeTripo!
    private var store: CreditStore!

    override func setUp() async throws {
        suite = "credit-tests-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        credentials = MemoryCredits()
        provider = FakeCreditProvider()
        tripo = FakeTripo()
        store = CreditStore(credentials: credentials, provider: provider, tripo: tripo, defaults: defaults)
    }
    override func tearDown() async throws {
        store.stop()
        defaults.removePersistentDomain(forName: suite)
    }

    func testUnconnectedServicesAreHiddenAndNeverQueried() async {
        await store.refreshAll()
        XCTAssertTrue(store.visibleServices.isEmpty)
        XCTAssertTrue(provider.calls.isEmpty)
        XCTAssertEqual(tripo.fetchCount, 0)
        XCTAssertEqual(credentials.readCount, 0)
    }

    func testSortsByTotalBalanceAndKeepsStableOrderForEqualBalances() async {
        provider.balances[.elevenLabs] = CreditBalance(remaining: 130780)
        provider.balances[.vidiq] = CreditBalance(remaining: 1728)
        _ = await store.connect(.elevenLabs, key: "test")
        _ = await store.connect(.vidiq, key: "test")
        store.connectTripo()
        tripo.onBalance?(CreditBalance(remaining: 24280))
        XCTAssertEqual(store.visibleServices, [.elevenLabs, .tripoStudio, .vidiq])
        provider.balances[.vidiq] = CreditBalance(remaining: 24280)
        await store.refresh(.vidiq)
        XCTAssertEqual(store.visibleServices, [.elevenLabs, .tripoStudio, .vidiq])
        provider.balances[.vidiq] = CreditBalance(remaining: nil, unlimited: true)
        await store.refresh(.vidiq)
        XCTAssertEqual(store.visibleServices, [.vidiq, .elevenLabs, .tripoStudio])
    }

    func testConnectVerifiesThenPersistsOnlySelectedService() async {
        let success = await store.connect(.elevenLabs, key: " example-key ")
        XCTAssertTrue(success)
        XCTAssertEqual(store.visibleServices, [.elevenLabs])
        XCTAssertEqual(credentials.keys[.elevenLabs], "example-key")
        XCTAssertEqual(store.states[.elevenLabs]?.balance?.remaining, 123)
        await store.refreshAll()
        XCTAssertEqual(provider.calls, [.elevenLabs, .elevenLabs])
        let restored = CreditStore(credentials: credentials, provider: provider, tripo: FakeTripo(), defaults: defaults)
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

    func testTripoOnlyAppearsAfterRealBalanceAndDisconnectClearsSession() async {
        store.connectTripo()
        XCTAssertTrue(store.visibleServices.isEmpty)
        tripo.onBalance?(CreditBalance(remaining: 0))
        XCTAssertEqual(store.visibleServices, [.tripoStudio])
        XCTAssertEqual(store.states[.tripoStudio]?.balance?.remaining, 0)
        await store.disconnect(.tripoStudio)
        tripo.onBalance?(CreditBalance(remaining: 100))
        XCTAssertTrue(store.visibleServices.isEmpty)
        XCTAssertEqual(tripo.disconnectCount, 1)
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

@MainActor private final class FakeTripo: TripoBalanceProviding {
    var onBalance: ((CreditBalance) -> Void)?
    var onCancel: (() -> Void)?
    var fetchCount = 0
    var disconnectCount = 0
    func openSignIn() {}
    func fetchBalance() async throws -> CreditBalance { fetchCount += 1; return CreditBalance(remaining: 17) }
    func disconnect() async { disconnectCount += 1 }
}
