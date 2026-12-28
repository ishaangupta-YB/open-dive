# P3B-I: the ChatGPT plan (under way)

ADR-0004 was amended first. OpenAI's pages were read again on 2026-12-27 (sign-in, models and inference, limitations, errors).

**Built, on Linux, against a pretended OpenAI:**
- `Plan/ChatGPTAccount.swift`: signing in (state, nonce, PKCE, our own client ID), the ID token's signature and claims, renewing once however many ask, signing out with a word to OpenAI. Tokens only in the vault. The token goes to `api.openai.com` and to no other host.
- `OpenAIFormat` for a plan: none of the refused fields, no computer tool, our tools in one group, the picture in the function's result.
- "Limit reached", "not eligible", "not allowed" and "sign in again" end the task in words. Nothing steps in for the plan (`ModelError.plan`, `mayWorkElsewhere` is false).

## Owner’s Mac, 2026-12-29

On macOS 26.6.2, build 819 reached the real OpenAI consent screen. Safari refused the return to 127.0.0.1 in HTTPS-Only mode. Opening that pending page through Safari’s **Develop → Open Page With → Google Chrome** completed the login. The app showed “Using ChatGPT plan”. The owner approved one built-in connection test. Under **Another model…**, `gpt-6.3-astra` answered in 3.3 seconds. Never copy a return URL into a ticket, a screenshot or a log.

The installed picker still showed the three bundled names after sign-in. The actual account response size is unknown. A local server reproduced a failure with a 400 KB catalog. The HTTP client cut off the JSON after about 256 KiB and parsing returned an empty list. The app silently showed the bundled names.

This branch offers Google Chrome in setup and Settings when installed, distinguishes a missing callback from denial, and leaves the Mac’s default browser alone. Keep the [required HTTP callback](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) on 127.0.0.1. The catalog now has its own 4 MiB limit, decodes only picker fields and follows the [account’s model order and visibility](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference). The UI identifies built-in suggestions and offers a refresh. The API key and plan pickers include [GPT-6.3 Astra](https://developers.openai.com/api/docs/models/gpt-6.3-astra) among the suggestions. It has strict trust and is never the automatic helper.

The isolated Settings preview showed Chrome and Astra, opened a pending sign-in, and returned to the same choices after cancellation. Direct inspection of Chrome was unavailable. No second account authorization, real catalog fetch from the patched build, screen task, accuracy test, live refresh or sign-out was attempted. The button still lacks OpenAI’s logo. Keep the installed copy until ready to deal with the change of signature and Mac permissions described in DEVIN.md.

`swift test --no-parallel` with live flags unset on Swift 6.4.4 passed all seven test runs. Individual results were 813 passed and 197 skipped. The summaries count skipped tests. The existing test for quitting while work is stuck intentionally leaves a continuation unresumed. The macOS 27.3 SDK newly isolated the audio delegate on the main actor, so `Player` now explicitly keeps playback on its own queue. The live microphone and audio tests were off.
