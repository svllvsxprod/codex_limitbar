import Foundation

enum ResetTracker: CaseIterable, Sendable {
    case codexResets, tiboSay

    var name: String { self == .codexResets ? "Codex Resets" : "TiboSay" }
    var site: URL { URL(string: self == .codexResets ? "https://codex-resets.com/" : "https://tibosay.com/")! }
    var endpoint: URL { site.appending(path: self == .codexResets ? "api/v1/status" : "api/codex/v1/status") }
}

struct ResetAnnouncement: Equatable, Sendable {
    enum Kind: String, Decodable { case regular, banked }
    let postID: String
    let kind: Kind
    let announcedAt: Date
    let scheduledFor: Date?

    var postURL: URL { URL(string: "https://x.com/thsottiaux/status/\(postID)")! }
    // Without a deadline, stop advertising an unconfirmed event after one day.
    var expiresAt: Date { scheduledFor ?? announcedAt.addingTimeInterval(86400) }
    var title: String { L10n.text(kind == .regular ? "reset_announced" : "reset_banked") }
    var timing: String {
        guard let scheduledFor else { return L10n.text("reset_time_unknown") }
        return L10n.format("reset_expected_format", scheduledFor.formatted(date: .abbreviated, time: .shortened))
    }

    func reminder(minutes: Int, now: Date) -> ResetReminder? {
        guard expiresAt > now else { return nil }
        return ResetReminder(id: postID, title: title, body: timing + " · @thsottiaux",
                             fireAt: scheduledFor?.addingTimeInterval(-Double(minutes * 60)) ?? announcedAt,
                             expiresAt: expiresAt)
    }
}

struct ResetReport: Equatable, Sendable {
    let tracker: ResetTracker
    let announcement: ResetAnnouncement?
    let checkedAt: Date
}

struct ResetFeed: Sendable {
    enum FeedError: Error { case invalidResponse, unavailable }

    private let session: URLSession

    init(session: URLSession? = nil) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 12
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        self.session = session ?? URLSession(configuration: configuration)
    }

    func fetch() async throws -> ResetReport {
        for tracker in ResetTracker.allCases {
            try Task.checkCancellation()
            do {
                var request = URLRequest(url: tracker.endpoint)
                request.setValue("CodexLimitBar/0.6.0 (+https://github.com/svllvsxprod/codex_limitbar)", forHTTPHeaderField: "User-Agent")
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                let (bytes, response) = try await session.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200, response.url == tracker.endpoint,
                      bytes.count <= 1_000_000 else { continue }
                let now = Date()
                return try ResetReport(tracker: tracker, announcement: Self.parse(bytes, now: now), checkedAt: now)
            } catch {
                try Task.checkCancellation()
            }
        }
        throw FeedError.unavailable
    }

    // Neither predictions nor the last completed reset can enter this path.
    private struct Envelope: Decodable {
        struct Payload: Decodable {
            let scheduledReset: Event?
            enum CodingKeys: String, CodingKey { case scheduledReset = "scheduled_reset" }
            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                // Explicit null means no event. A missing key means a broken feed.
                scheduledReset = try values.decode(Event?.self, forKey: .scheduledReset)
            }
        }

        struct Event: Decodable {
            struct Source: Decodable { let type: String, author: String?, url: String? }
            let status: String
            let reset_type: ResetAnnouncement.Kind
            let source: Source
            let announced_at: String
            let scheduled_for: String?
        }

        struct Metadata: Decodable { let generated_at: String }
        let data: Payload
        let meta: Metadata
    }

    static func parse(_ bytes: Data, now: Date) throws -> ResetAnnouncement? {
        func date(_ text: String) throws -> Date {
            if let value = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) { return value }
            return try Date.ISO8601FormatStyle().parse(text)
        }
        let envelope = try JSONDecoder().decode(Envelope.self, from: bytes)
        let generated = try date(envelope.meta.generated_at)
        guard (-300...900).contains(now.timeIntervalSince(generated)) else { throw FeedError.invalidResponse }
        guard let event = envelope.data.scheduledReset, event.status == "scheduled",
              event.source.type == "x_post", event.source.author == "thsottiaux",
              let url = event.source.url,
              let postID = url.split(separator: "/").last.map(String.init),
              !postID.isEmpty, postID.count <= 20, postID.utf8.allSatisfy({ (48...57).contains($0) }),
              url == "https://x.com/thsottiaux/status/" + postID else { return nil }
        let announced = try date(event.announced_at)
        let scheduled = try event.scheduled_for.map(date)
        guard announced <= generated.addingTimeInterval(300) else { throw FeedError.invalidResponse }
        let item = ResetAnnouncement(postID: postID, kind: event.reset_type, announcedAt: announced, scheduledFor: scheduled)
        guard item.expiresAt > now, item.expiresAt > announced else { return nil }
        return item
    }
}
