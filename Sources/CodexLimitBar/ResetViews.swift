import SwiftUI

struct ResetBanner: View {
    @ObservedObject var monitor: ResetMonitor

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let tracker = monitor.report?.tracker ?? .codexResets
            if let announcement = monitor.report?.announcement, announcement.expiresAt > context.date {
                VStack(alignment: .leading, spacing: 6) {
                    Label(announcement.title, systemImage: "megaphone.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    HStack(spacing: 4) {
                        Text(announcement.timing)
                        Spacer(minLength: 0)
                        if let date = announcement.scheduledFor {
                            Text(date, style: .relative).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    Text(L10n.text(monitor.unavailable ? "reset_stale" : "reset_eligibility"))
                        .font(.caption2).foregroundStyle(monitor.unavailable ? Color.orange : .secondary)
                    HStack {
                        Link("@thsottiaux ↗", destination: announcement.postURL)
                        Spacer()
                        attribution(tracker)
                    }
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.085), in: RoundedRectangle(cornerRadius: 9))
            } else {
                HStack(spacing: 6) {
                    Image(systemName: monitor.unavailable ? "wifi.exclamationmark" : "megaphone")
                    Text(L10n.text(monitor.unavailable ? "reset_unavailable" :
                        monitor.report == nil ? "reset_checking" : "reset_none"))
                    Spacer(minLength: 0)
                    attribution(tracker)
                }
                .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func attribution(_ tracker: ResetTracker) -> some View {
        Link(tracker.name + " ↗", destination: tracker.site)
            .font(.caption2).foregroundStyle(.secondary)
            .help(tracker.site.absoluteString)
    }
}

struct ResetPreferences: View {
    @ObservedObject var monitor: ResetMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.text("reset_notifications"))
                Spacer()
                Toggle(L10n.text("reset_notifications"), isOn: Binding(
                    get: { monitor.enabled },
                    set: { value in Task { await monitor.setEnabled(value) } }
                ))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                .disabled(monitor.requesting)
            }
            .frame(minHeight: 32)
            if monitor.enabled {
                Picker(L10n.text("reset_notify_before"), selection: Binding(
                    get: { monitor.minutes },
                    set: { value in Task { await monitor.setMinutes(value) } }
                )) {
                    ForEach(ResetMonitor.choices, id: \.self) { value in
                        Text(L10n.format("reset_minutes_format", value)).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
            }
            Text(L10n.text("reset_notifications_help"))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if monitor.denied {
                Text(L10n.text("reset_notifications_denied"))
                    .font(.caption).foregroundStyle(.orange)
                Button(L10n.text("reset_open_settings")) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                }
            } else if monitor.schedulingFailed {
                Text(L10n.text("reset_notifications_failed"))
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }
}
