import Foundation
@preconcurrency import UserNotifications

struct ResetReminder: Sendable {
    let id: String
    let title: String
    let body: String
    let fireAt: Date
    let expiresAt: Date
}

private let notificationID = "codex.announced-reset"

@MainActor
protocol ResetNotificationCenter: AnyObject {
    func requestAccess() async -> Bool
    func isAuthorized() async -> Bool
    func hasPendingReset() async -> Bool
    func clearReset()
    func schedule(_ request: UNNotificationRequest) async throws
}

extension UNUserNotificationCenter: ResetNotificationCenter {
    func requestAccess() async -> Bool {
        (try? await requestAuthorization(options: [.alert, .sound])) == true
    }

    func isAuthorized() async -> Bool {
        let settings = await notificationSettings()
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    func hasPendingReset() async -> Bool {
        await pendingNotificationRequests().contains { $0.identifier == notificationID }
    }

    func clearReset() {
        removePendingNotificationRequests(withIdentifiers: [notificationID])
        removeDeliveredNotifications(withIdentifiers: [notificationID])
    }

    func schedule(_ request: UNNotificationRequest) async throws {
        try await add(request)
    }
}

@MainActor
final class ResetNotifications: NSObject, UNUserNotificationCenterDelegate {
    private struct Entry: Codable {
        let id: String
        let fireAt: Date
        let expiresAt: Date

        func matches(_ reminder: ResetReminder) -> Bool {
            id == reminder.id && expiresAt == reminder.expiresAt
        }
    }

    private let center: (any ResetNotificationCenter)?
    private let defaults: UserDefaults
    private let clock: () -> Date
    private let storageKey = "local.svllvsx.codex-limitbar.reset-reminders"
    private var lastUpdate: Task<Void, Error>?
    private var revision = 0

    init(
        center: (any ResetNotificationCenter)? = Bundle.main.bundleIdentifier == "local.svllvsx.codex-limitbar"
            ? UNUserNotificationCenter.current() : nil,
        defaults: UserDefaults = .standard,
        clock: @escaping () -> Date = Date.init
    ) {
        self.center = center
        self.defaults = defaults
        self.clock = clock
        super.init()
        (center as? UNUserNotificationCenter)?.delegate = self
    }

    func requestAccess() async -> Bool { await center?.requestAccess() ?? false }
    func isAuthorized() async -> Bool { await center?.isAuthorized() ?? false }

    func reconcile(_ reminder: ResetReminder?) async throws {
        // A refresh, an updated lead time and disabling alerts can race across await points.
        // Serialize writes and skip superseded work before submitting a system request.
        revision += 1
        let current = revision
        let previous = lastUpdate
        let update = Task {
            _ = await previous?.result
            guard current == revision, let center else { return }
            let authorized = reminder == nil ? false : await center.isAuthorized()
            let pending = authorized ? await center.hasPendingReset() : false
            guard current == revision else { return }
            try await apply(authorized ? reminder : nil, to: center, pending: pending)
        }
        lastUpdate = update
        defer { if current == revision { lastUpdate = nil } }
        try await update.value
    }

    private func apply(_ reminder: ResetReminder?, to center: any ResetNotificationCenter, pending: Bool) async throws {
        let now = clock()
        let entries = defaults.data(forKey: storageKey)
            .flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
        // Dismissing a notification removes it from Notification Center. Keep a receipt
        // until the reset itself, even across restarts and temporary gaps in the feed.
        let sent = entries.filter { $0.fireAt <= now && $0.expiresAt > now }
        guard let reminder, reminder.expiresAt > now, reminder.fireAt < reminder.expiresAt else {
            center.clearReset()
            if entries.count != sent.count { try save(sent) }
            return
        }
        if sent.contains(where: { $0.matches(reminder) }) {
            if entries.contains(where: { $0.fireAt > now }) {
                center.clearReset()
                try save(sent)
            }
            return
        }
        if pending, entries.contains(where: { $0.matches(reminder) && $0.fireAt == reminder.fireAt }) {
            return
        }

        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.userInfo = ["expiresAt": reminder.expiresAt.timeIntervalSince1970]
        let delay = reminder.fireAt.timeIntervalSince(now)
        let trigger = delay > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false) : nil
        let request = UNNotificationRequest(identifier: notificationID, content: content, trigger: trigger)
        // The fixed identifier replaces a pending request even if the post ID changed.
        do {
            try await center.schedule(request)
        } catch {
            center.clearReset()
            try save(sent)
            throw error
        }
        try save(sent + [Entry(id: reminder.id, fireAt: reminder.fireAt, expiresAt: reminder.expiresAt)])
    }

    private func save(_ entries: [Entry]) throws {
        try defaults.set(JSONEncoder().encode(entries), forKey: storageKey)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        if let expiration = notification.request.content.userInfo["expiresAt"] as? Double,
           expiration <= Date().timeIntervalSince1970 { return [] }
        return [.banner, .list, .sound]
    }
}
