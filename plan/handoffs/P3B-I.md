# P3B-I: the ChatGPT plan (under way)

ADR-0004 was amended first. OpenAI's pages were read again on 2026-12-27 (sign-in, models and inference, limitations, errors).

**Built, on Linux, against a pretended OpenAI:**
- `Plan/ChatGPTAccount.swift`: signing in (state, nonce, PKCE, our own client ID), the ID token's signature and claims, renewing once however many ask, signing out with a word to OpenAI. Tokens only in the vault. The token goes to `api.openai.com` and to no other host.
- `OpenAIFormat` for a plan: none of the refused fields, no computer tool, our tools in one group, the picture in the function's result.
- "Limit reached", "not eligible", "not allowed" and "sign in again" end the task in words. Nothing steps in for the plan (`ModelError.plan`, `mayWorkElsewhere` is false).

**Not done:** the part on the Mac (the listener on 127.0.0.1, the browser, Settings with "Continue with ChatGPT", "Manage usage" and "Sign out"), the list of models from `/v1/models`, the consent text, and the accuracy of clicks. `Provider.chatGPT` is in no list, so nobody can choose it.

**Not known:** whether any of it works with a real account. That test is the user's.
