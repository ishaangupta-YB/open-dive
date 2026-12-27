# P3B-I: the ChatGPT plan (under way)

ADR-0004 was amended first. OpenAI's pages were read again on 2026-12-27 (sign-in, models and inference, limitations, errors).

**Built, on Linux, against a pretended OpenAI:**
- `Plan/ChatGPTAccount.swift`: signing in (state, nonce, PKCE, our own client ID), the ID token's signature and claims, renewing once however many ask, signing out with a word to OpenAI. Tokens only in the vault. The token goes to `api.openai.com` and to no other host.
- `OpenAIFormat` for a plan: none of the refused fields, no computer tool, our tools in one group, the picture in the function's result.
- "Limit reached", "not eligible", "not allowed" and "sign in again" end the task in words. Nothing steps in for the plan (`ModelError.plan`, `mayWorkElsewhere` is false).

**Written, not yet compiled on a Mac or run there:** the listener on 127.0.0.1 (`OpenDiveMac/Plan/SignInListener.swift`), opening the browser, `PlanRow` in Settings, Models ("Continue with ChatGPT", "Manage usage", "Sign out"), the list of models from `/v1/models`. `Provider.chatGPT` is in the list of providers, marked as not verified. OpenAI's guideline for the button shows their logo; ours has none.

**Not done:** the consent text for this way was not looked at in a picture, and the accuracy of clicks through our own tools instead of OpenAI's was not measured (it costs money or needs the user's plan).

**Not known:** whether any of it works with a real account. That test is the user's.
