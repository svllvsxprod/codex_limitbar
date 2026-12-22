# Codex usage source

## Selected integration

The app requests:

```text
GET https://chatgpt.com/backend-api/wham/usage
```

This is the route used by the official open-source Codex backend client. The response reports `used_percent`, the window duration, and the Unix reset timestamp. The app computes remaining percentage as `100 - used_percent` and does not infer quota from token counts or billing data.

Authoritative references:

- Codex app-server protocol: https://github.com/openai/codex/tree/main/codex-rs/app-server
- Official `account/rateLimits/read` response types: https://github.com/openai/codex/blob/main/codex-rs/app-server-protocol/src/protocol/v2/account.rs
- Official backend route implementation: https://github.com/openai/codex/blob/main/codex-rs/backend-client/src/client/rate_limit_resets.rs

## Public reset announcements

The app checks [Codex Resets](https://codex-resets.com/) every five minutes using its [public status API](https://codex-resets.com/api/docs) at `https://codex-resets.com/api/v1/status`. If that source is unavailable, it tries [TiboSay](https://tibosay.com/cli) at `https://tibosay.com/api/codex/v1/status`. The requests do not include account identifiers, usage data or credentials.

The app reads `data.scheduled_reset` and requires a link to a post by [@thsottiaux](https://x.com/thsottiaux) on X. A null value means the feed lists no upcoming announcement. Forecasts, watches and completed resets do not trigger notifications. The main panel links to the tracker and the source post so users can check the wording and eligibility.

The [feed schema](https://codex-resets.com/api/openapi.json) distinguishes an automatic reset (`regular`) from a grant of a manual reset (`banked`). [OpenAI explains how these offers work](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex). An announcement cannot establish whether a particular account qualifies. It never changes the personal usage windows or available reset count in the app.

With reminders enabled and macOS notification permission granted, the app uses `scheduled_for` to schedule a local notification 5, 15, 30 or 60 minutes before the event. The default lead time is 15 minutes. If no time is available, the app sends a single announcement notice without guessing a deadline. Public feeds may report an event late or miss it entirely.

## Authentication order

1. App-owned ChatGPT OAuth stored in macOS Keychain.
2. Standard Codex auth at `~/.codex/auth.json`.
3. Local OpenCode OpenAI OAuth at `~/.local/share/opencode/auth.json`.

The app-owned session is created with the ChatGPT device authorization flow. The one-time code is copied to the pasteboard and the OpenAI device page opens in the default browser. Access and refresh tokens are stored as a non-synchronizing generic password in the user's macOS login Keychain with after-first-unlock accessibility.

The app refreshes only its own Keychain credential. The OpenCode fallback is unsupported by OpenAI and may break when OpenCode changes its local auth format. Codex Limit Bar only reads external auth files and never modifies or refreshes another application's credentials.

## Failure behavior

- Missing local auth: source unavailable.
- HTTP 401: authentication failure.
- HTTP 403: unsupported account or authorization failure.
- HTTP 429: rate limit.
- Other HTTP/transport errors: network failure.
- Unknown or empty usage payload: malformed response.

The last successful snapshot remains visible as stale data after a failed refresh.

After macOS wakes from sleep, the app schedules refreshes after 3 and 15 seconds so network and VPN routes have time to recover. A `401` response is retried once: app-owned credentials are refreshed through OpenAI OAuth, while an external fallback is only re-read from its owning client's file.

The app refreshes immediately after launch and then every 180 seconds in the background, including while the menu panel is closed.

The daily-spent metric is computed locally from positive changes in the primary Codex window's `used_percent`. Window resets do not subtract from the accumulated total. OpenAI does not provide a daily aggregate, so usage that occurs while the app is not observing cannot be reconstructed.

Before reading local auth or contacting OpenAI, each refresh concurrently probes YouTube, Speedtest, and WhatsApp with credential-free `HEAD` requests. If all three fail, the app reports that the VPN is unavailable and does not contact OpenAI. This is an explicit product heuristic, not cryptographic proof that a VPN tunnel is active.
