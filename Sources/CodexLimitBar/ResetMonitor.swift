import AppKit
import Foundation

@MainActor
protocol ResetNotifying: AnyObject {
    func requestAccess() async -> Bool
    func isAuthorized() async -> Bool
    func reconcile(_ reminder: ResetReminder?) async throws
}

extension ResetNotifications: ResetNotifying {}

@MainActor
final class ResetMonitor: NSObject, ObservableObject {
    static let choices = [5, 15, 30, 60]
    private static let minutesKey = "resets.leadMinutes"
    private static let enabledKey = "resets.notifications"
    private let defaults: UserDefaults
    private let notifications: any ResetNotifying
    private let feed: ResetFeed
    private var polling: Task<Void, Never>?

    @Published private(set) var report: ResetReport?
    @Published private(set) var unavailable = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var enabled: Bool
    @Published private(set) var minutes: Int
    @Published private(set) var requesting = false
    @Published private(set) var denied = false
    @Published private(set) var schedulingFailed = false

    init(feed: ResetFeed = ResetFeed(), notifications: any ResetNotifying = ResetNotifications(),
         defaults: UserDefaults = .standard) {
        self.feed = feed
        self.notifications = notifications
        self.defaults = defaults
        enabled = defaults.bool(forKey: Self.enabledKey)
        let saved = defaults.integer(forKey: Self.minutesKey)
        minutes = Self.choices.contains(saved) ? saved : 15
        super.init()
    }

    func start() {
        guard polling == nil else { return }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke),
            name: NSWorkspace.didWakeNotification, object: nil)
        polling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                do { try await Task.sleep(for: .seconds(300)) } catch { return }
            }
        }
    }

    @objc private func woke() { Task { await refresh() } }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            report = try await feed.fetch()
            unavailable = false
        } catch {
            unavailable = true
            // A brief interruption should not erase a recently verified reminder.
            if let report, Date().timeIntervalSince(report.checkedAt) < 900 { return }
            self.report = nil
        }
        await updateDelivery()
    }

    func setEnabled(_ value: Bool) async {
        guard !requesting else { return }
        requesting = true
        defer { requesting = false }
        enabled = value
        defaults.set(value, forKey: Self.enabledKey)
        denied = false
        if value { denied = !(await notifications.requestAccess()) }
        await updateDelivery()
    }

    func setMinutes(_ value: Int) async {
        guard Self.choices.contains(value) else { return }
        minutes = value
        defaults.set(value, forKey: Self.minutesKey)
        await updateDelivery()
    }

    func checkAccess() async {
        guard enabled, !requesting else { return }
        let shouldShowDenial = !(await notifications.isAuthorized())
        if enabled, denied != shouldShowDenial { await updateDelivery() }
    }

    private func updateDelivery() async {
        let allowed = enabled ? await notifications.isAuthorized() : false
        denied = enabled && !allowed
        let reminder = enabled && allowed ? report?.announcement?.reminder(minutes: minutes, now: Date()) : nil
        do {
            try await notifications.reconcile(reminder)
            schedulingFailed = false
        } catch {
            schedulingFailed = true
        }
    }
}
