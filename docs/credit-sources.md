# Credit balance integrations

Each connection is optional. The app activates it after the first successful balance check. It only polls connected services, every three minutes, after wake and on manual refresh. On failure the last successful balance remains visible with a warning. Disconnecting a service hides its card, clears its local key or website session and invalidates outstanding requests.

## QwenCloud

Sign in to [Analytics → Token Plan → Individual](https://home.qwencloud.com/analytics/token-plan/individual?region=ap-southeast-1) in the Singapore region. The app reads the plan name and the **In-plan Quota** section. The bar represents `Remaining / Total` using the values displayed by the account. This preserves fractional credits and works across plans without a fixed allowance table. **Reset time** is the next quota reset reported by the service.

The [Token Plan usage guide](https://docs.qwencloud.com/token-plan/token-plan-usage-quota) distinguishes subscription quota, Credit Packs and Pay-As-You-Go billing. The subscription bar excludes both the separate packs and the Pay-As-You-Go balance.

## OpenAI API

Sign in to the desired organization's [Billing → Overview](https://platform.openai.com/settings/organization/billing/overview). This requires access to [API billing settings](https://help.openai.com/en/articles/9039756-managing-billing-for-chatgpt-and-the-api-platform). The app runs the same connectivity check as for Codex before opening and refreshing Billing.

The card reads **API credit balance** in USD, accepting the older **Credit balance** label as well. It excludes the gift card **Wallet balance** and does not estimate remaining funds from costs or Codex usage. If **Next expiration** includes a valid date and amount, the card identifies the portion that expires on that date. No API key or admin key is required.

## GPTunnel

The app requests [`GET https://gptunnel.ru/v1/balance`](https://docs.gptunnel.ru/getting-started/balance/) with the API key in the `Authorization` header. It uses the account associated with the key, without a `useWalletBalance` override. An `orgId` identifies an organization account. A null value indicates a personal account.

The card shows the signed `balance` in RUB. It excludes bonuses and the separate borrowing limit (`creditLimit`).

## ElevenLabs subscriptions

The app calls [`GET https://api.elevenlabs.io/v1/user/subscription`](https://elevenlabs.io/docs/api-reference/user/subscription/get) with the key in `xi-api-key`. The response supplies the tier, current allowance and next refill date (`next_character_count_reset_unix`). Remaining included credits are `max(0, character_limit - character_count)`. Paid overage cannot increase that remainder. The response does not distinguish purchases from rollover credits.

## vidIQ

The app authenticates to `https://mcp.vidiq.com/mcp` using a bearer API key. It starts a [Streamable HTTP MCP session](https://modelcontextprotocol.io/specification/2025-03-26/basic/transports), sends the initialized notification and calls only the free `vidiq_balance` tool. The parser supports JSON and SSE responses with either structured or text results. See [vidIQ MCP](https://support.vidiq.com/en/articles/15082430-vidiq-mcp) and [API key authentication](https://vidiq.com/gemini-cli/).

The total (`totalCredits`) already includes `addOnCredits`. The bar shows `renewableCredits / maxRenewableCredits`. The next refill date applies only to the renewable pool. The app preserves unlimited plans and labels plan names inferred from the [published allowance table](https://support.vidiq.com/en/articles/13928456-features-credits-by-plan). The 6,000-credit allowance can mean Max or Coaching. Unknown allowances work without a guessed plan name.

## Storage and transport

GPTunnel, ElevenLabs and vidIQ keys are stored per service in the local macOS Keychain after successful verification. For those providers the app uses an ephemeral URLSession with bounded timeouts, no cookies, no URL cache and no redirects. It never forwards Codex credentials to them.

QwenCloud and OpenAI API use separate persistent WebKit profiles owned by the app. Users sign in directly to the provider. The app does not import browser sessions from Safari or Chrome. Website layout changes, expired sessions or interactive verification may interrupt automatic refresh. A missing or ambiguous balance is an error and never becomes zero.

Standard Edit menu shortcuts work in secure fields and WebKit sign-in windows through the native responder chain. The Paste button reads text on demand. The app does not monitor the clipboard or read the Bitwarden vault. WebKit supplies missing autocomplete hints on supported sign-in forms without accessing field values. The password manager must support the credential type in macOS. Browser extensions in Chrome do not run in these WebKit profiles.

## Presentation

Cards sort by descending numeric balance across all units, with unlimited first and missing balances last. Ties retain provider order. No currency or credit conversion takes place. Bars show **remaining** period credits, matching Codex. Monetary balances appear without a bar. Card details include the last successful check and, when available, refill or expiration information.

## Service marks

The app bundles the marks locally so opening the menu requires no logo downloads. The marks belong to their respective owners.

- QwenCloud uses its [site SVG](https://img.alicdn.com/imgextra/i2/O1CN01wHlGmF1rS8bDEWSXV_!!6000000005629-55-tps-28-28.svg).
- OpenAI API reuses the [existing menu bar mark](../Sources/CodexLimitBar/Resources/limitbar-mark.svg).
- GPTunnel uses its [site icon](https://gptunnel.ru/assets/favicon.svg) on a white background.
- ElevenLabs uses the [official symbol](https://11labs-nonprd-15f22c1d.s3.eu-west-3.amazonaws.com/a2ea339b-8b5e-41bb-b706-24eda8a4c9e3/elevenlabs-symbol.svg) from its [brand resources](https://elevenlabs.io/brand).
- vidIQ uses its [site icon](https://vidiq.com/favicons/apple-icon-120x120.png).
