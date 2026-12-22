import Foundation
import UserNotifications
import XCTest
@testable import CodexLimitBar

@MainActor
final class ResetNotificationsTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var center: FakeResetCenter!
    private var now = Date(timeIntervalSince1970: 1_800_000_000)
    private var notifications: ResetNotifications!

    override func setUp() async throws {
        suite = "reset-notifications-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        center = FakeResetCenter()
        restart()
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func restart() {
        notifications = ResetNotifications(center: center, defaults: defaults, clock: { [unowned self] in now })
    }

    private func reminder(_ id: String = "101", lead: TimeInterval = 60, expires: TimeInterval = 600) -> ResetReminder {
        ResetReminder(id: id, title: id, body: "Upcoming reset",
                      fireAt: now.addingTimeInterval(lead), expiresAt: now.addingTimeInterval(expires))
    }

    func testSilentAuthorizationCheckAndRevocationCancelPending() async throws {
        try await notifications.reconcile(reminder())
        XCTAssertNotNil(center.pending)
        center.authorized = false
        let status = await notifications.isAuthorized()
        XCTAssertFalse(status)
        try await notifications.reconcile(reminder())
        XCTAssertNil(center.pending)
        XCTAssertEqual(center.permissionPrompts, 0)
        let granted = await notifications.requestAccess()
        XCTAssertFalse(granted)
        XCTAssertEqual(center.permissionPrompts, 1)
    }

    func testRepeatsAfterDeliveryOrRestartAreIgnored() async throws {
        let event = reminder()
        try await notifications.reconcile(event)
        let trigger = try XCTUnwrap(center.pending?.trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertEqual(trigger.timeInterval, 60)
        XCTAssertFalse(trigger.repeats)
        restart()
        try await notifications.reconcile(event)
        now.addTimeInterval(90)
        center.pending = nil
        restart()
        try await notifications.reconcile(event)
        try await notifications.reconcile(nil)
        try await notifications.reconcile(event)
        XCTAssertEqual(center.requests.count, 1)
    }

    func testAlreadyInsideLeadWindowAndChangedDeadline() async throws {
        let event = reminder(lead: -30)
        try await notifications.reconcile(event)
        XCTAssertNil(center.requests.first?.trigger)
        restart()
        try await notifications.reconcile(event)
        try await notifications.reconcile(reminder(lead: -10))
        XCTAssertEqual(center.requests.count, 1)
        try await notifications.reconcile(reminder(expires: 1_200))
        XCTAssertEqual(center.requests.count, 2)
        XCTAssertNotNil(center.pending)
    }

    func testPendingIsReplacedOrRepairedUntilDelivery() async throws {
        try await notifications.reconcile(reminder())
        try await notifications.reconcile(reminder(lead: 120))
        try await notifications.reconcile(reminder("202"))
        XCTAssertEqual(Set(center.requests.map(\.identifier)).count, 1)
        XCTAssertEqual(center.pending?.content.title, "202")
        center.pending = nil
        try await notifications.reconcile(reminder("202"))
        XCTAssertEqual(center.requests.count, 4)
        try await notifications.reconcile(nil)
        XCTAssertNil(center.pending)
        try await notifications.reconcile(reminder(lead: -20, expires: -10))
        try await notifications.reconcile(reminder(lead: 610, expires: 600))
        XCTAssertEqual(center.requests.count, 4)
    }

    func testFailureDoesNotMarkNotificationAsDelivered() async throws {
        center.failScheduling = true
        do {
            try await notifications.reconcile(reminder(lead: 0))
            XCTFail("Expected a scheduling error")
        } catch is FakeResetCenter.Failure {}
        center.failScheduling = false
        try await notifications.reconcile(reminder(lead: 0))
        XCTAssertEqual(center.requests.count, 1)
    }

    func testCancellationWinsOverInFlightSchedule() async throws {
        center.pauseScheduling = true
        let refresh = Task { try await notifications.reconcile(reminder()) }
        while center.continuation == nil { await Task.yield() }
        let cancellation = Task { try await notifications.reconcile(nil) }
        await Task.yield()
        center.continuation?.resume()
        try await refresh.value
        try await cancellation.value
        XCTAssertNil(center.pending)
    }
}

@MainActor
private final class FakeResetCenter: ResetNotificationCenter {
    struct Failure: Error {}
    var authorized = true
    var failScheduling = false
    var pauseScheduling = false
    var permissionPrompts = 0
    var pending: UNNotificationRequest?
    var requests: [UNNotificationRequest] = []
    var continuation: CheckedContinuation<Void, Never>?

    func requestAccess() async -> Bool {
        permissionPrompts += 1
        return authorized
    }
    func isAuthorized() async -> Bool { authorized }
    func hasPendingReset() async -> Bool { pending != nil }
    func clearReset() { pending = nil }
    func schedule(_ request: UNNotificationRequest) async throws {
        if failScheduling { throw Failure() }
        if pauseScheduling { await withCheckedContinuation { continuation = $0 } }
        pending = request.trigger == nil ? nil : request
        requests.append(request)
    }
}
