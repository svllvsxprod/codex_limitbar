# Credit balance integrations

Each connection is opt-in. Disconnected providers are neither rendered nor polled. Successful verification precedes key persistence and connection activation. Balances are not persisted to disk; an in-memory previous result remains visibly stale after a failed refresh. Disconnect invalidates in-flight work so late responses cannot restore a removed connection.

## ElevenLabs subscriptions

`GET https://api.elevenlabs.io/v1/user/subscription`, authenticated with `xi-api-key`. Remaining included credits are `max(0, character_limit - character_count)`. `next_character_count_reset_unix` supplies the renewal date. Missing required fields are an error, not zero. Paid overage extensions are not prepaid credits and are not added.

Source: [ElevenLabs subscription reference](https://elevenlabs.io/docs/api-reference/user/subscription/get).

## vidIQ

`https://mcp.vidiq.com/mcp`, authenticated with an API key in `Authorization: Bearer`. The client initializes a Streamable HTTP MCP session, sends the initialized notification and calls only the free `vidiq_balance` tool. Both JSON and SSE responses are supported, including structured and text results. `totalCredits` already includes add-ons. `type: unlimited` is preserved; null is never converted to zero. The renewal date applies only to renewable credits.

Sources: [vidIQ MCP](https://support.vidiq.com/en/articles/15082430-vidiq-mcp), [API key authentication](https://vidiq.com/gemini-cli/), [MCP transport](https://modelcontextprotocol.io/specification/2025-03-26/basic/transports).

## Tripo Studio

Studio and developer API credits are separate. This integration opens the Studio website in a dedicated persistent WebKit profile. Users complete their own login. It observes the website’s GET `/v2/studio/user/profile/payment` response and reads `data.wallet.total_credit`. The endpoint and field were verified against Studio’s public JavaScript on 2026-11-01; this is an internal website interface, not a stable public API.

Only numeric wallet balances and the validated membership type cross the WebKit bridge. Authentication remains inside the website session; passwords, bearer tokens, cookies and unrelated profile fields are not sent to the native message handler. Refresh replays only the observed payment GET within that page, and reloads the website once after an authorization failure to allow its normal session renewal. Closing an unfinished connection clears its isolated local session. Disconnect clears that app-owned WebKit profile without touching Safari or Chrome.

Source: [Tripo Studio and API credit separation](https://www.tripo3d.ai/help/api-plugins/tripo-studiotripo-api). Website changes, sign-in restrictions or interactive verification can require the user to reconnect. No API wallet fallback is used.

## Storage and transport

API keys use a dedicated Keychain service, one account per provider, local to this device. Only connected-service identifiers go into preferences. API requests use an ephemeral URLSession with cookies and URL cache disabled, bounded timeouts and no redirects, so credentials cannot be forwarded to another origin. These services are independent of the existing OpenAI connectivity gate and never receive ChatGPT credentials.

## Allowances and presentation

All connected cards share one layout and sort by total remaining credits descending; unlimited comes first, missing balances last, ties use stable provider order. The bars show **remaining** period credits, matching Codex: full means the allowance is available. Known period and extra pools are separate. Dates are in card details, explicitly distinguishing next refill from last successful balance check.

- ElevenLabs: `tier` supplies the name, `character_count / character_limit` supplies usage. Use the actual account allowance, not a fixed tier cap. The response does not separate purchased/rollover pools, so no extra balance is invented. Overage may exceed the displayed cap; the remaining balance and bar clamp to zero.
- vidIQ: `(maxRenewableCredits - renewableCredits) / maxRenewableCredits` supplies usage. `addOnCredits` remains separate. MCP does not supply the name: labels are disclosed as inferred from the [published allowance table](https://support.vidiq.com/en/articles/13928456-features-credits-by-plan), checked 2026-11-01. 6,000 is ambiguous (Max / Coaching); unknown allowances still work without a guessed name.
- Tripo: match `member.type` to Studio's published plan configuration (2026-11-01): basic 200; starter 750; professional 3,000; professional_6k 6,000; professional_12k 12,000; premium (Max) 25,000. Annual variants have the same monthly allowance. The expiring wallet pool is compared with this allowance; non-expiring credits stay separate. This mapping is disclosed in card details. Unknown/legacy/team caps are left unavailable (team seats vary); expiring credits exceeding the mapped allowance also suppress the bar rather than invent usage. Mapping will need review when Studio changes plans.

Sources: [Studio plans](https://www.tripo3d.ai/product-doc/getting-started/pricing-credits), Studio public `CEBpg2hY.js` plan configuration. No checkout or purchase calls are made.

Standard Edit-menu key equivalents route through the native responder chain, including SwiftUI secure fields and WebKit login windows. No global keyboard interceptor or clipboard storage is used.

## Service marks

Icons are bundled locally, so opening the menu makes no logo-network requests. They identify third-party services; their respective owners retain the trademarks.

- ElevenLabs: official symbol from [brand resources](https://elevenlabs.io/brand), `https://11labs-nonprd-15f22c1d.s3.eu-west-3.amazonaws.com/a2ea339b-8b5e-41bb-b706-24eda8a4c9e3/elevenlabs-symbol.svg`.
- Tripo: official `i-tripo:tripo` SVG displayed in the Studio header, retrieved from its computed CSS on 2026-11-01. Original vector path and colours preserved.
- vidIQ: official site icon, `https://vidiq.com/favicons/apple-icon-120x120.png`.
