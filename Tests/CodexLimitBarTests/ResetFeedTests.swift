import XCTest
@testable import CodexLimitBar

final class ResetFeedTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_893_456_000) // 2030-01-01 UTC
    private let event = """
    {"status":"scheduled","id":"123","reset_type":"regular",
     "announced_at":"2029-12-31T23:50:00.125Z","scheduled_for":"2030-01-01T02:00:00Z",
     "source":{"type":"x_post","author":"thsottiaux","url":"https://x.com/thsottiaux/status/123"}}
    """

    private func parse(_ scheduled: String) throws -> ResetAnnouncement? {
        let json = """
        {"data":{"scheduled_reset":\(scheduled),"latest_reset":\(event),"active_watch":\(event)},
         "meta":{"generated_at":"2030-01-01T00:00:00Z"}}
        """
        return try ResetFeed.parse(Data(json.utf8), now: now)
    }

    func testOnlyExplicitUpcomingPostSchedulesReminder() throws {
        let item = try XCTUnwrap(parse(event))
        XCTAssertEqual(item.postURL.absoluteString, "https://x.com/thsottiaux/status/123")
        XCTAssertEqual(item.kind, .regular)
        let reminder = try XCTUnwrap(item.reminder(minutes: 15, now: now))
        XCTAssertEqual(reminder.fireAt, now.addingTimeInterval(6300))
        XCTAssertNil(item.reminder(minutes: 15, now: item.expiresAt))
        XCTAssertNil(try parse("null"))
        for (from, to) in [("02:00", "00:00"), ("scheduled\"", "cancelled\""), ("x.com", "x.com.evil.invalid"),
                           ("thsottiaux", "someone"), ("x_post", "observed"), ("/123", "/link?fake=1")] {
            XCTAssertNil(try parse(event.replacingOccurrences(of: from, with: to)), to)
        }
    }

    func testTimeUnknownAndBankedHaveTheirOwnMeaning() throws {
        let undated = event.replacingOccurrences(of: "\"2030-01-01T02:00:00Z\"", with: "null")
            .replacingOccurrences(of: "regular", with: "banked")
        let item = try XCTUnwrap(parse(undated))
        XCTAssertEqual(item.kind, .banked)
        XCTAssertNil(item.scheduledFor)
        XCTAssertEqual(item.reminder(minutes: 15, now: now)?.fireAt, item.announcedAt)
        XCTAssertNil(try parse(undated.replacingOccurrences(of: "12-31", with: "12-29")))
    }

    func testStaleOrMalformedResponseIsNotNoNews() {
        for body in [
            #"{"data":{},"meta":{"generated_at":"2030-01-01T00:00:00Z"}}"#,
            #"{"data":{"scheduled_reset":null},"meta":{"generated_at":"2029-12-01T00:00:00Z"}}"#,
            #"{"data":{"scheduled_reset":null},"meta":{"generated_at":"2031-01-01T00:00:00Z"}}"#
        ] {
            XCTAssertThrowsError(try ResetFeed.parse(Data(body.utf8), now: now))
        }
        XCTAssertThrowsError(try parse(event.replacingOccurrences(of: "02:00:00", with: "no-time")))
    }

    @MainActor
    func testTrackerFallbackAndPermissionOptIn() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ResetStub.self]
        let session = URLSession(configuration: config)
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { session.invalidateAndCancel(); defaults.removePersistentDomain(forName: suite) }
        let delivery = TestDelivery()
        let monitor = ResetMonitor(feed: ResetFeed(session: session), notifications: delivery, defaults: defaults)
        await monitor.refresh()
        XCTAssertEqual(monitor.report?.tracker, .tiboSay)
        XCTAssertFalse(monitor.enabled)
        XCTAssertEqual(delivery.requests, 0)
        XCTAssertNil(delivery.scheduled)
        await monitor.setEnabled(true)
        XCTAssertEqual(delivery.requests, 1)
        let expiry = try XCTUnwrap(monitor.report?.announcement?.scheduledFor)
        XCTAssertEqual(delivery.scheduled?.fireAt, expiry.addingTimeInterval(-900))
        await monitor.setMinutes(30)
        XCTAssertEqual(delivery.scheduled?.fireAt, expiry.addingTimeInterval(-1800))
        await monitor.setEnabled(false)
        XCTAssertNil(delivery.scheduled)
    }
}

@MainActor
private final class TestDelivery: ResetNotifying {
    var requests = 0
    var scheduled: ResetReminder?
    func requestAccess() async -> Bool { requests += 1; return true }
    func isAuthorized() async -> Bool { true }
    func reconcile(_ reminder: ResetReminder?) async throws { scheduled = reminder }
}

private final class ResetStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
        XCTAssertTrue(request.value(forHTTPHeaderField: "User-Agent")?.contains("CodexLimitBar") == true)
        let primary = request.url?.absoluteString == "https://codex-resets.com/api/v1/status"
        if !primary { XCTAssertEqual(request.url?.absoluteString, "https://tibosay.com/api/codex/v1/status") }
        let response = HTTPURLResponse(url: request.url!, statusCode: primary ? 503 : 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let now = Date()
        let body = """
        {"data":{"scheduled_reset":{"status":"scheduled","reset_type":"regular",
          "announced_at":"\(now.ISO8601Format())","scheduled_for":"\(now.addingTimeInterval(3600).ISO8601Format())",
          "source":{"type":"x_post","author":"thsottiaux","url":"https://x.com/thsottiaux/status/111"}}},
          "meta":{"generated_at":"\(now.ISO8601Format())"}}
        """
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
