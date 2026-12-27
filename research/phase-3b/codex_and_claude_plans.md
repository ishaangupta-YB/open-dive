# Running Open Dive on the user's own ChatGPT/Codex plan and own Claude plan (state: 2026-12-27)

Evidence labels: **[doc]** = vendor page read at the source on 2026-12-27. **[tested]** = run here on Linux against a local fake server, with `codex-cli 0.180.0` and `claude 2.1.358`; no real account, model or plan was used. **[code]** = read in a repository. **[second-hand]** = press or blog. Anything about how the terms apply to Open Dive is an engineer's reading, not legal advice.

## 1. OpenAI: is it allowed, how is it done, what are the limits?

### Takeaway
**Yes, clearly allowed for a free, open-source, locally running app.** The right route is "Sign in with ChatGPT" (SIWC) with our own registration, calling the public Responses API directly from our own loop. It does not need Codex installed. Codex app-server is a documented second route, but it is heavier and its custom tools are experimental.

### Cited Findings

**Permission and terms**
- "For open-source developers: Let users run AI workloads in your tools with their ChatGPT plan, without requiring them to provide an API key. The open-source sign-in flow registers your client and issues OAuth credentials for eligible Responses API requests, without a client secret or partner API key." and "ChatGPT plan usage is available to all open-source partners and selected private clients." — [SIWC quickstart](https://developers.openai.com/siwc/quickstart) [doc]
- "The ChatGPT plan usage integration described here is available for open-source tools and personal projects that run locally. If you're building a paid or remotely hosted app, join the waitlist". OpenAI's own example is an open-source *desktop utility*. — [Cookbook](https://developers.openai.com/cookbook/articles/sign-in-with-chatgpt) [doc]
- The binding text is the **Sign in with ChatGPT Terms, effective 4 November 2026** — [terms](https://openai.com/policies/sign-in-with-chatgpt-terms/) [doc]. The points that shape our design, quoted:
  - "Use your app's own name during sign-in and activation. Do not impersonate OpenAI, another application or entity, or another open-source project."
  - "Obtain and use SIWC access and refresh tokens … only through OpenAI's supported sign-in flow and as authorized by the user."
  - "Any persistent storage of Authentication Tokens must be local and under the user's control, not in a remote or managed environment."
  - "Requests must originate from the user's local runtime or a remote runtime only that user controls."
  - "Obtain express consent before background use."
  - "Use the user's plan only for the application they connected. Do not provide general-purpose API access for other tools or unrelated requests."
  - "No charge. Users must be able to use their ChatGPT plan through SIWC without paying you or upgrading to a paid version of your application."
  - Forbidden: rotating accounts, splitting usage, pooling, reselling or sharing usage or tokens, "Using one user's subscription to fulfill another user's requests."
  - A privacy notice must be shown before personal data is processed; security flaws must be reported to OpenAI. "We may suspend or disable your application's access".
  - Section 5: use OpenAI names, logos and buttons only as authorised, and do not imply endorsement.
- Reusing the Codex login through app-server is the older route: "If you've built a local or open-source application using Codex app-server authentication, you can continue using it, though we recommend migrating to Sign in with ChatGPT … App-server authentication has never been permitted for commercial or hosted services." — [app-server docs, Auth endpoints](https://learn.chatgpt.com/docs/app-server) [doc]
- Registration is dynamic; there is no form for open source. The first sign-in sends `client_id=dynamic_agent_client`; OpenAI returns a client ID issued to that user and workspace. — [Registration and sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) [doc]

**Who and how much**
- The sources disagree on eligible plans. The [help centre](https://help.openai.com/en/articles/20001542-using-your-chatgpt-plan-in-other-apps-and-sites) (updated 8 days before reading) names Go, Plus, Pro and Business for *commercial* apps and adds "Supported open-source tools remain available to all ChatGPT users." The [quickstart](https://developers.openai.com/siwc/quickstart) says Plus and Pro. In Business, an admin must set "Use ChatGPT plan" to Allowed. So do not hard-code plans: let the request decide.
- "For ChatGPT Plus users, the five-hour usage limit is shared across all apps … The five-hour usage limit does not apply for Pro users." Users can cap each app by a weekly percentage. — [Accounts and sessions](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions) [doc]
- OpenAI's *estimates* of local Codex messages per five hours on Plus: GPT-6.3 Astra 18-150, GPT-6.2 Sol 17-180, GPT-6.1 Sol 15-160, GPT-6.1 Terra 35-285, GPT-6 Luna 350-3,000. "Weekly limits may also apply." — [Pricing](https://learn.chatgpt.com/docs/pricing) [doc]
- openSkydive tried the sign-in on 2026-12-26 with one account: "OpenAI allowed the plan and listed nine models." — `openSkydive: docs/chatgpt-plan.md`, [repository](https://github.com/ThinkFlowLab/openSkydive) [code]

**What works on this route** — all from [Preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) [doc]
- Required: `store: false`, `stream: true`, `input` as an array.
- Images: "Text, images, and files are supported when the selected model accepts them."
- Tools: "Group function/custom tools in namespaces or supply them through `additional_tools` input items."
- **Not available: "native computer use"**, hosted MCP, file search, Code Interpreter, image generation, Responses `tool_search`, audio and video input, the transcription API.
- **Fields that must be omitted**: `background`, `conversation`, `max_output_tokens`, `max_tool_calls`, `metadata`, `moderation`, `multi_agent`, `prompt`, `prompt_cache_retention`, `safety_identifier`, `temperature`, `top_logprobs`, `top_p`, `truncation`, `user`.
- No `previous_response_id` over HTTP. "WebSocket continuation can reference only responses from the same authenticated connection".

**Wire details for a Swift implementation** — [sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [sessions](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions), [token reference](https://developers.openai.com/siwc/token-sharing-open-source/token-reference), [inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference) [doc]
1. Create a host ID once per installation: `urn:uuid:<uuid4>`. Keep it across sign-ins.
2. Listen on `http://127.0.0.1:<port>/auth/callback` (never `localhost`; only the port may vary), then open the system browser at `https://auth.openai.com/api/accounts/authorize` with: `client_id=dynamic_agent_client`, `agent_name_hint=<Brand name>` (first time only), `ext_agent_host_id`, `response_type=code`, `redirect_uri`, `scope=openid profile email offline_access resource.invoke chatgpt.tokens.use.direct`, `resource=https://api.openai.com/v1`, fresh `state`, `nonce`, PKCE `S256`.
3. Check `state`. Save the issued `client_id` (`oaiapp_…`) from the callback. POST the code as a form to `https://auth.openai.com/api/accounts/oauth/token` with that client ID, `code_verifier`, the same `redirect_uri` and `resource`. No secret.
4. Verify the ID token's signature (JWKS), issuer, audience (= issued client ID), expiry and nonce. **Then check that the granted scopes contain `chatgpt.tokens.use.direct`**; a valid sign-in alone does not allow plan use.
5. Access token: 1 hour. Refresh token: 30 days, rotating. Replace both together, and serialise refreshes.
6. `GET https://api.openai.com/v1/models` with the token returns `models[]`; show those with `visibility == "list"`, and send `slug`.
7. `POST https://api.openai.com/v1/responses` with `Authorization: Bearer <token>`. Success only on `response.completed`. Never use ChatGPT's `backend-api`.
8. Sign out: POST the refresh token to the `revocation_endpoint` from the OpenID configuration.
- Errors to map ([errors](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery)): `subscription_sharing_usage_limit_exceeded` (429, may also arrive as `response.failed` mid-stream), `…_user_not_eligible` (403, do not loop through sign-in), `…_unsupported_capability` (400, read `error.param`), `…_usage_unavailable` / `…_user_unavailable` (503, back off), plain `{"detail": …}` bodies with 401/403/503. A 403 can mean the region.
- "OpenAI does not silently switch the request to another billing path."

**Interface duties** — [UI/UX guidelines](https://developers.openai.com/siwc/ui-ux-guidelines) [doc]
- Button "Continue with ChatGPT" in approved styling; one-time message "You're using your ChatGPT plan" with "Got it"; "Using ChatGPT plan" near the model picker; "Manage usage" → `https://chatgpt.com/settings/usage`; on a limit, "Manage usage" is the primary action.

### Inferences
- Open Dive qualifies as long as it is free, Apache-2.0 and local. A later paid tier or a hosted relay would need OpenAI's approval first.
- The direct route is the fastest one: same HTTP path as an API key, no extra process, no harness prompt. Our loop, policy and history stay as they are.
- **Our present `OpenAIFormat` would be refused** [code, `Sources/OpenDiveModels/OpenAIFormat.swift`]: it sends `{"type":"computer"}`, `computer_call` items and `max_output_tokens`. A plan variant must drop these three, use our own point tools (`Tool.points` in `Tools.swift`), group the tools in a namespace, and put the screenshot into `function_call_output.output` as `[{"type":"input_text"…},{"type":"input_image","image_url":"data:…"}]`. Codex itself sends that exact output shape [tested]. The rest (`store:false`, `include: reasoning.encrypted_content`, `reasoning.effort`) can stay; Codex sends those too [tested].
- Clicking accuracy must be measured again, because the native computer tool is not available.
- Voice cannot run on the plan. Speech needs a local model or its own key.
- A run handed to Open Dive by another agent must not silently spend the ChatGPT plan ("Connected application only"). Whether it would break the terms is unclear, so leave it off.
- Tokens in the Keychain satisfy "local and under the user's control"; the documentation's example uses a 0600 file, and nothing forbids the Keychain.

### Gaps
- No live request was made, so latency, allowed `service_tier` ("Fast") and real messages per task are unknown. One computer task is many requests; the per-message estimates cannot be turned into tasks per day without measuring.
- Tools: OpenAI says to use namespaces; openSkydive sends plain top-level function tools with `strict: false` and reports success with `gpt-6.3-astra` [code, `bridge/openskydive_bridge/chatgpt_client.py`, `docs/models.md`]. Follow the documentation and test both.
- No list of supported countries was found.
- The WebSocket form of this route is only mentioned, not documented for third parties.
- Whether a free but closed-source app qualifies is asked on [OpenAI's forum](https://community.openai.com/t/sign-in-with-chatgpt-are-free-closed-source-local-apps-eligible/1423994); not relevant to us, and the page could not be read.

## 2. Codex app-server, `codex exec`, SDK

### Takeaway
App-server can do what we need (images in, custom tools, images in tool results, streaming, interrupt), and its own overhead is only milliseconds. But custom tools are experimental, and a normal thread hides them behind a JavaScript tool and adds shell-like and sub-agent tools. Use it only as an optional second adapter, with `isolatedDynamicTools`.

### Cited Findings
- `dynamicTools` on `thread/start` and `item/tool/call` "are experimental APIs" and need `capabilities.experimentalApi: true`. Stable input items are `text`, `image` (URL, data URLs work [tested]) and `localImage`. `turn/steer` adds input to a running turn; `turn/interrupt` ends it with status `interrupted`. — [app-server docs](https://learn.chatgpt.com/docs/app-server) [doc]
- `isolatedDynamicTools: true` starts "a fresh ephemeral thread without inherited instructions, MCP or built-in tools"; it needs `ephemeral: true`, `environments: []`, explicit `baseInstructions` and `developerInstructions`, and only standalone functions. It cannot be resumed, and "Older servers may ignore the request field", so wait for `isolatedDynamicTools: true` in the answer. — [app-server README](https://github.com/openai/codex/blob/main/codex-rs/app-server/README.md) (commit b78f3a1, 2026-12-27) [doc]
- Every model in Codex's own catalogue except `gpt-5.5` is marked `tool_mode: code_mode_only`; all accept images. — [models.json](https://github.com/openai/codex/blob/main/codex-rs/models-manager/models.json) [code]
- [tested] First request with one custom tool, model `gpt-6.1-sol`, read-only sandbox, no environments:

| Thread | Tools the model saw | Request size |
| --- | --- | --- |
| normal | `functions.exec` (runs JavaScript; our tool is only reachable inside it), `wait`, `request_user_input_async`, `clock.sleep`, six sub-agent tools | 26 kB |
| `isolatedDynamicTools` | only `functions.act` | 2.6 kB |

- [tested] Process start to `initialize` answer 105-125 ms, `thread/start` 6-13 ms, tool result to next `item/tool/call` 5-7 ms including the fake model. The model's own time comes on top.
- [tested] Images returned as `{"type":"inputImage","imageUrl":"data:image/png;base64,…"}` reach the model inside the tool result.
- With SIWC, app-server gets the token through the child's environment (`env_key="ACCESS_TOKEN"`, `requires_openai_auth=false`, `supports_websockets=false`, `base_url="https://api.openai.com/v1"`), and "Restart app-server with the updated `ACCESS_TOKEN`" at every renewal, so hourly. — [SIWC: Codex app-server](https://developers.openai.com/siwc/token-sharing-open-source/codex-app-server) [doc]
- `clientInfo.name` identifies the app to OpenAI and should match `agent_name_hint`. — same page [doc]
- `account/read` returns account type, email and `planType`; `account/rateLimits/read` returns `usedPercent`, `windowDurationMins`, `resetsAt`. — [app-server docs](https://learn.chatgpt.com/docs/app-server) [doc]
- The Python SDK "reuses your Codex login" and ships its own runtime. — [SDK README](https://github.com/openai/codex/blob/main/sdk/python/README.md) [doc]. SDKs exist for Python and TypeScript only [code].

Minimal exchange, newline-delimited JSON on stdio, as run here:
```json
→ {"method":"initialize","id":0,"params":{"clientInfo":{"name":"open_dive","title":"Open Dive","version":"0.1"},"capabilities":{"experimentalApi":true}}}
→ {"method":"initialized"}
→ {"method":"thread/start","id":1,"params":{"model":"gpt-6.1-sol","approvalPolicy":"never","sandbox":"read-only","ephemeral":true,"environments":[],"isolatedDynamicTools":true,"baseInstructions":"…","developerInstructions":"…","dynamicTools":[{"type":"function","name":"act","description":"…","inputSchema":{"type":"object","properties":{"kind":{"type":"string"}},"required":["kind"],"additionalProperties":false}}]}}
→ {"method":"turn/start","id":2,"params":{"threadId":"…","effort":"low","input":[{"type":"image","url":"data:image/png;base64,…"},{"type":"text","text":"…"}]}}
← {"method":"item/tool/call","id":0,"params":{"threadId":"…","turnId":"…","callId":"c1","namespace":"functions","tool":"act","arguments":{"kind":"click"}}}
→ {"id":0,"result":{"success":true,"contentItems":[{"type":"inputText","text":"done"},{"type":"inputImage","imageUrl":"data:image/png;base64,…"}]}}
← item/agentMessage/delta … turn/completed   (only status "completed" is success)
→ {"method":"turn/interrupt","id":3,"params":{"threadId":"…","turnId":"…"}}
```
- Trap found while testing: **server requests and client requests number their `id`s separately**. Server request `id: 0` is not an answer to our request 0. Tell them apart by the presence of `method`.
- Approvals for shell and file work arrive as `item/commandExecution/requestApproval` and `item/fileChange/requestApproval`; answers are `accept`, `acceptForSession`, `decline`, `cancel`. — [app-server docs](https://learn.chatgpt.com/docs/app-server) [doc]

Finding an existing install without touching credentials: look for `codex` on the login shell's PATH and in known folders, run `codex --version`, start `codex app-server`, send `account/read` with `refreshToken: false`. Never open `~/.codex/auth.json`.

### Inferences
- `codex exec` is a one-shot coding run and fits a live screen loop worse than app-server; there is no reason to build on it.
- A normal thread is unsuitable for a desktop agent: ten times the prompt, sub-agents, and one model reply may run several of our calls from JavaScript without a look at the screen in between. Our policy gate would still see each call, but verification between steps would depend on our tool refusing stale screens.
- Reusing the shared `~/.codex` login works and is tolerated for local open source, but OpenAI recommends SIWC, and signing in there changes the account for the user's other tools. Do not offer sign-in through it.

### Gaps
- `turn/interrupt` was not timed here; only documented.
- No compatibility promise for experimental methods was found. Check for the fields at run time, and generate the schema with `codex app-server generate-json-schema --experimental`.

## 3. Anthropic: what is allowed, not allowed, unclear?

### Takeaway
**Open Dive may not offer Claude login, touch Claude tokens or route its requests through a Pro/Max plan.** Running the user's own unmodified `claude` as our hidden model engine is not clearly allowed, and Anthropic's December help text points against it. The clean answers are: an API key (Max, Ultra and Team subscribers now get monthly API credit for one) and the reverse route, in which the user's Claude Code drives Open Dive over MCP.

### Cited Findings

**Explicitly not allowed**
- "Anthropic does not permit third-party developers to offer Claude.ai login into their own applications, or to route requests through Free, Pro, Max, or Ultra plan credentials on behalf of their users. Moreover, developers may not collect, store, or intermediate Claude.ai credentials or session tokens — sign-in to a Claude account must complete through Anthropic's own flow." — [Claude Code legal and compliance](https://code.claude.com/docs/en/legal-and-compliance) (undated, read 2026-12-27) [doc]
- "If you're building a product, application, or tool for others, use API key authentication … Applications that misrepresent their identity to Anthropic's servers, attempt to route third-party traffic against subscription limits, or otherwise violate applicable terms or policies are prohibited and may be enforced against." — [Log in to your Claude account](https://support.claude.com/en/articles/13189465-log-in-to-your-claude-account) (modified 2026-12-16) [doc]
- "Unless previously approved, Anthropic does not allow third party developers to offer claude.ai login or rate limits for their products, including agents built on the Claude Agent SDK." — [Agent SDK overview](https://code.claude.com/docs/en/agent-sdk/overview) [doc]
- Consumer Terms (effective 8 October 2025) forbid: "Except when you are accessing our Services via an Anthropic API Key or where we otherwise explicitly permit it, to access the Services through automated or non-human means, whether through a bot, script, or otherwise", and "To develop any products or services that compete with our Services". Sharing account credentials is also barred. — [Consumer Terms](https://www.anthropic.com/legal/consumer-terms) [doc]

**Explicitly allowed**
- API keys, for any app. — both pages above.
- "Nor does it prevent an end user from signing in to the unmodified Claude Code binary with their own Claude subscription, including where a platform hosts Claude Code". Conditions for offering Claude Code *in a product*: Commercial Terms, unmodified binary, no login method removed, each user pays Anthropic directly. — [legal and compliance](https://code.claude.com/docs/en/legal-and-compliance) [doc]
- The user's own `claude -p` and Agent SDK on a plan: "when you're signed in with your Claude plan, the Claude Agent SDK and `claude -p` still draw from your subscription limits" (update 7 October 2026); "Claude Agent SDK, `claude -p`, and third-party app usage still draw from your subscription limits" (update 15 June 2026, headed "We've paused the previously-announced changes"). — [Agent SDK with your Claude plan](https://support.claude.com/en/articles/15036540-use-the-claude-agent-sdk-with-your-claude-plan) (modified 2026-10-30) [doc]. This describes billing. It is not a permission for app developers.
- **Monthly API credit**: Max $100, Ultra $200, Team $20 or $100 per seat (pooled, at most $500). Not for Free, Pro or Enterprise. The user links a Console organisation once and gets the credit there; it covers the Claude API and works with an ordinary API key. Unused credit expires each cycle; "Usage is never charged to your Claude plan." — [Monthly API credits](https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans) [doc]

**Unclear**
- "Anthropic may at its discretion allow paid subscribers who have enabled usage credits to use certain third-party tools to access Anthropic services included in paid subscription plans, but reserves the right to draw use of such third-party tools from usage credits rather than subscription limits. Users are responsible for any usage credit charges incurred this way." — [Log in to your Claude account](https://support.claude.com/en/articles/13189465-log-in-to-your-claude-account) [doc]. No list of permitted tools was found.
- So three official texts pull in different directions for "our app starts the user's signed-in `claude -p` as its engine": sign-in to the unmodified binary is fine; third-party usage is described as drawing on the plan; but routing third-party traffic against subscription limits is prohibited.
- "Advertised usage limits for Pro, Max, and Ultra plans assume ordinary, individual usage of Claude Code and the Agent SDK." — [legal and compliance](https://code.claude.com/docs/en/legal-and-compliance) [doc]

**Not a solution: linked billing.** An app can bill a user's Console organisation without a key, but "Claude subscription plans (Pro, Max, Ultra, Team, and Enterprise) can't be linked", the monthly credits cannot pay for it, and requests run in *our* organisation with a client secret, so it needs a server. — [for users](https://support.claude.com/en/articles/18467148-use-your-claude-platform-account-in-a-third-party-app), [for platforms](https://support.claude.com/en/articles/18467110) [doc]

**Enforcement so far**
- January 2026: Anthropic engineer Thariq Shihipar said the company had acted against third-party tools "spoofing the Claude Code harness". — [The Register, 2026-02-20](https://www.theregister.com/software/2026/02/20/anthropic-clarifies-ban-on-third-party-tool-access-to-claude/5014546) [second-hand]
- 4 April 2026: subscription limits stopped covering third-party harnesses, starting with OpenClaw; use moved to separately paid extra usage. — [The Next Web](https://thenextweb.com/news/anthropic-openclaw-claude-subscription-ban-cost), [Hacker News thread quoting the notice](https://news.ycombinator.com/item?id=47633396) [second-hand]
- One report says that even a first-party `claude -p` started by a third-party tool got errors. — [DEV post](https://dev.to/purpledoubled/anthropic-is-tightening-the-screws-first-party-harness-access-now-blocked-too-574n) [second-hand, not confirmed]

### Inferences
- **Recommendation: do not ship a "Claude plan" provider.** Offer "Claude API key", and tell Max, Ultra and Team users about their monthly credit. Offer "Use Open Dive from Claude Code" for people who want their plan to pay.
- If the owner still wants `claude -p` as an engine, ask Anthropic in writing first (the legal page names [contact sales](https://www.anthropic.com/contact-sales) for such questions). Shipping it behind a hidden switch would not change the rule.
- Commercial Terms D.4 bars using the services "to build a competing product or service" — [Commercial Terms](https://www.anthropic.com/legal/commercial-terms) (effective 17 June 2025). That applies to key users as well. It has the same uncertain reach as noted in `research/notes/09-safety-privacy-legal.md`.
- That earlier note's quotes about Claude and SIWC are confirmed at the source. Section C of note 03 is right in substance and now has a primary source: the SIWC Terms. Its open item "treat Anthropic as API-key only unless their terms say otherwise" stands.

### Gaps
- No staff statement was found that clearly approves or forbids an app starting an unmodified `claude -p` on the user's plan.
- The April notice was read only through others.

## 4. Driving an installed `claude` headless (technical facts; use only with an API key or after approval)

### Takeaway
Technically it works well: only our tools, images in and out, streaming, one long-lived process, interrupt within milliseconds. The harness adds about 0.2 s at start and 12-35 ms per step. The obstacle is permission, not technology.

### Cited Findings
Command as run here [tested]:
```bash
claude -p --input-format stream-json --output-format stream-json --verbose --include-partial-messages \
  --tools "" --strict-mcp-config --mcp-config <file> --allowedTools mcp__opendive__act \
  --permission-mode dontAsk --setting-sources "" --disable-slash-commands \
  --no-session-persistence --model claude-haiku-5-5 --system-prompt-file <file>
```
(The test passed the MCP config and system prompt inline; files keep them out of `ps`. `ENABLE_TOOL_SEARCH=false` was set so that the tool loads at once.)
- [tested] The model saw exactly one tool, `mcp__opendive__act`. The first request was 2.5 kB. Claude Code adds "You are a Claude agent, built on Anthropic's Claude Agent SDK." and a short environment note to our system prompt.
- [tested] Start to `system/init` 168 ms with a small MCP server; steps against the instant fake model 12-35 ms apart; a second user message in the same process reached the model in about 5 ms. `claude --version` 8-9 ms.
- [tested] Image blocks work in user messages (`{"type":"image","source":{"type":"base64",…}}`) and in MCP results (`{"type":"image","data":…,"mimeType":"image/png"}`); both reach the model as pictures.
- [tested] Cancel: write `{"type":"control_request","request_id":"i1","request":{"subtype":"interrupt"}}` to stdin. Answer after 6 ms, `result` after 10 ms. Whether the same process then takes the next message was not tested; it exited with code 1 once stdin was closed. This message is what the SDKs use; the CLI pages do not document it.
- Flags: `--tools ""` disables all built-in tools, `--strict-mcp-config` ignores other MCP servers, `--resume`/`--session-id` for sessions (not with `--no-session-persistence`), `--effort`, `--max-turns`, `--max-budget-usd`, `--permission-prompt-tool`. — [CLI reference](https://code.claude.com/docs/en/cli-reference) [doc]
- Login check without credentials: `claude auth status` prints JSON (`loggedIn`, `authMethod`: `none`, `claude.ai`, `oauth_token`, `api_key`, `api_key_helper`, `third_party`) and exits 0 or 1. — same page [doc]
- **`--bare` "doesn't use your subscription login"** and "will become the default for `-p` in a future release". — [headless docs](https://code.claude.com/docs/en/headless) [doc]
- Without `--bare`, `claude -p` runs hooks and MCP servers from the working directory "even in a folder you've never trusted". — same page [doc]
- For other languages than Python and TypeScript, Anthropic's advice is to "run the CLI as a subprocess". — [Agent SDK overview](https://code.claude.com/docs/en/agent-sdk/overview) [doc]
- An `ANTHROPIC_API_KEY` in the environment wins over the login [tested: `apiKeySource: ANTHROPIC_API_KEY`], so a child must get a clean, explicit environment or it may bill the wrong account.

### Inferences
- With an API key there is no reason to start `claude`: our direct `AnthropicFormat` is simpler and we control caching and history.
- The plan route through `-p` may stop working when `--bare` becomes the default. That is a second reason not to build on it.

### Gaps
- Real model latency was not measured. Keychain prompts when a different app starts `claude` on macOS were not tested.

## 5. How do existing apps do it?

### Takeaway
OpenAI has publicly listed open-source tools that use SIWC. For Claude, careful projects refuse the plan, run the user's own Claude Code and leave the terms to the user, or use MCP.

### Cited Findings

| App | ChatGPT plan | Claude plan |
| --- | --- | --- |
| **openSkydive** (522d0ff, 2026-12-27) [code] | Own SIWC registration (`dynamic_agent_client`, name "openSkydive"), direct `POST /v1/responses`, tokens in the system keychain, no fallback to an API key when the plan is used up. No Codex needed. | Shown as "Claude plan — not available yet" and cannot be picked (`tests/plansNotYet.test.ts`). Claude Code can drive it over MCP. |
| **open-skydive** (Valen), **opensky** (Kamal) [code, earlier audit in note 03] | Codex `app-server`; shared `~/.codex` login. Older route; OpenAI recommends SIWC. | none |
| **OpenClaw, OpenCode, Pi, T3** | [Listed by OpenAI](https://learn.chatgpt.com/docs/sign-in-with-chatgpt) as open-source integrations [doc] | OpenClaw was the first one cut off from plan limits in April 2026 [second-hand] |
| **Amp Code, Conductor, Devin, Kilo Code, Notion, Vercel, Warp** and others | Listed partners with plan usage, same page [doc] | not checked |
| **Zed** | "Codex owns its own authentication and billing" | "Claude Agent owns its own authentication and billing"; the user runs `/login` in the agent; "Billing, legal terms, retention, and data handling are between you and the agent provider." — [Zed docs](https://zed.dev/docs/ai/external-agents) [doc, via page summary] |

- ACP adapters exist for both: [claude-agent-acp](https://github.com/agentclientprotocol/claude-agent-acp) and [codex-acp](https://github.com/zed-industries/codex-acp). They wrap the vendors' own agents.

### Inferences
- ACP does not solve the permission question; it only standardises the pipe. It is made for editors hosting a coding agent, and adds a Node layer. Not worth it for Open Dive now.
- An official listing by OpenAI is realistic for us and useful as a trust sign. How to get listed was not found.

### Gaps
- No Anthropic statement approving Zed's or anybody else's integration was found.

## 6. The reverse direction: Open Dive as an MCP server

### Takeaway
**This is the cleanest way to let a Claude plan pay**, and it works with Codex, Claude Code and other clients. The user runs Claude Code itself, in the ordinary way; we never see a login. It is slower to start talking to and has no Open Dive voice loop, so it complements our own agent and does not replace it. The plan already has this as task P5-C (features F-49; S-36, S-37).

### Cited Findings
- MCP servers are a documented feature of both clients: [Claude Code MCP](https://code.claude.com/docs/en/mcp), [Codex MCP](https://learn.chatgpt.com/docs/extend/mcp) [doc].
- openSkydive's design [code, `docs/mcp.md`]: the app binary itself with `--mcp` speaks stdio and connects to the running app on 127.0.0.1 with a token; off by default. Two ways: *Drive* (`begin`, `observe`, `act`, `finish`: caller's model, no key) and *Hand off* (`run_task`: the app's own model). `--mcp --print-config` prints ready entries. A task ends when its client disconnects.
- Client facts that shape the server:
  - Codex: `tool_timeout_sec` is **60 by default**; a step that waits for approval needs more (openSkydive uses 600). `default_tools_approval_mode`: `auto`, `prompt`, `writes`, `approve`. — [Codex MCP](https://learn.chatgpt.com/docs/extend/mcp) [doc]
  - Claude Code: tools are deferred behind tool search unless the tool sets `_meta["anthropic/alwaysLoad"]: true`; descriptions and server instructions are cut at 4,096 characters; `_meta["anthropic/requiresUserInteraction"]: true` forces a prompt every time, also in `bypassPermissions`; stdio servers have no per-request timer. — [Claude Code MCP](https://code.claude.com/docs/en/mcp), [environment variables](https://code.claude.com/docs/en/env-vars) [doc]
  - Images: Claude Code shows PNG, JPEG, GIF and WebP inline, may scale them down, **and saves the original to `~/.claude/projects/…/tool-results`**. Results are limited to 25,000 tokens by default. — same pages [doc]

Setup lines to print:
```bash
claude mcp add open-dive -- "/Applications/Open Dive.app/Contents/MacOS/<binary>" --mcp
```
```toml
[mcp_servers.open-dive]            # ~/.codex/config.toml
command = "/Applications/Open Dive.app/Contents/MacOS/<binary>"
args = ["--mcp"]
tool_timeout_sec = 600
```

### Inferences
- Minimum tool set: `begin(goal)`, `look()` (elements plus picture), `act(one step, screen id)`, `finish`, `stop`, `status`. One step per call, each naming the screen it was planned on, so `Proof` can refuse stale ones. `look` gets `readOnlyHint`. Send element text plus a reduced picture to stay under the output limits.
- Because the client may scale the picture, return coordinates as a declared 0-1000 or labelled convention, not raw pixels, and still convert only through `Viewport`.
- *Hand off* must not use the ChatGPT plan by default (see section 1). Allow it with API keys and local models.
- Screenshots landing in another program's folder is a privacy fact the user must be told; our private-window masking has to run before the picture leaves us.

### Gaps
- Whether Codex keeps MCP pictures in its session files was not checked. Per-step latency through real clients was not measured.

## 7. Security: whose rules apply, and how our gate stays the only way to an effect

### Takeaway
The vendor's sandbox protects against the *vendor's* tools; it does not see clicks. Our gate must therefore sit behind the tool handler, in the app process, and treat every caller as an untrusted planner.

### Cited Findings
- Codex sandbox and approvals cover its shell and file tools; dynamic tools are executed by the client ("client-executed dynamic tool invocations"). — [app-server docs](https://learn.chatgpt.com/docs/app-server) [doc]
- `--allowedTools` means "Tools that execute without prompting"; it is no safety check of the arguments. — [CLI reference](https://code.claude.com/docs/en/cli-reference) [doc]
- Open Dive's own rules: every effect goes through `TaskRunner` and its policy, only `InputPoster` posts events, screen text never lowers a risk tier. — `CLAUDE.md` [code]
- SIWC: never put tokens in URLs or logs; keep them out of browser storage; redact authorisation URLs with `id_token_hint`. — [Accounts and sessions](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions#credential-security) [doc]

### Inferences
1. **One gate.** Direct SIWC, app-server and MCP all produce `Decision` values that go into `TaskRunner`. No adapter gets a reference to the driver or `InputPoster`.
2. **Approval happens in our window**, never through MCP elicitation, the client's prompt, or a model's word. A client can be set to approve everything. An external agent must not be able to change the mode or answer our question.
3. **Two injection paths**: text on the screen steers the model, and a repository or web page steers the outside agent that calls us. Mark our tool results as untrusted screen content, clean them with `ScreenText`, and do not count the caller's `goal` as the person's own words for risk purposes unless they confirmed it in our window.
4. **An outside coding agent also has a shell.** With screen access it can combine both, for example read a one-time code and use it. We cannot gate its shell. So: opt-in per client, visible overlay, protected apps and terminals blocked as usual, Esc and mouse takeover always win.
5. **Built-in tools off** when we host a harness: `isolatedDynamicTools`, or `--tools ""` with `--strict-mcp-config --setting-sources ""`, and verify it from the start message (`tools` in Claude's `system/init`; the `isolatedDynamicTools: true` reply). Refuse to run otherwise. Use an empty private working directory.
6. **Secrets**: nothing secret in arguments, because any local process can read them. Pass a token through the environment of the one child that needs it or a 0600 file; environments are readable by the same user, so prefer the direct route, where the token never leaves our process. Give children a short list of variables and never our API keys.
7. **MCP access**: Unix socket in a 0700 folder or loopback plus a random token per client, revocable, off by default. The stdio shim holds no permission of its own; the running app does the work and owns the macOS grants.
8. **Stopping** may not wait for the harness: stop input locally first, then send interrupt, then kill the child after a short limit.

### Gaps
- No measured injection success rate through these particular harnesses was found.

## 8. Recommended design and order

### Takeaway
Build in this order: **(1) ChatGPT plan by SIWC, direct; (2) Claude API key with monthly credit guidance; (3) Open Dive as MCP server for Claude Code and Codex; (4) Codex app-server only if a measured need appears. No Claude plan login, and no hidden `claude -p` engine without written approval.**

### Cited Findings
- The facts behind each step are cited in sections 1-7. The present seams are `ModelClient` and `WireFormat` [code, `Sources/OpenDiveCore/Contracts.swift`, `Sources/OpenDiveModels/WireFormat.swift`, `Sources/OpenDiveModels/ProviderClient.swift`], and MCP is task P5-C in `plan/tasks.json`, not started. The [help page](https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans) covers step 2.

### Inferences

| Step | Work | Accept when |
| --- | --- | --- |
| 1a | `ChatGPTAccount` (Linux-testable: URLs, PKCE, state, token and error parsing, single-flight refresh). Mac part: loopback listener, system browser, Keychain. Use the name from `Brand` for `agent_name_hint` | Fake-server tests: declined consent, missing scope, wrong state or nonce, rotated token, two refreshes at once, revoked |
| 1b | `OpenAIPlanFormat`: no computer tool, none of the forbidden fields, namespace tools, picture in the function result; the credential is read per request, not a fixed key | Recorded request contains none of the forbidden fields; one live task with the owner's account |
| 1c | Model list from `/v1/models`; "Using ChatGPT plan", "Manage usage", limit message, sign out; **no silent switch to a paid key** | Matches OpenAI's UI guidelines |
| 1d | Measure: click accuracy with point tools, time to first action, requests per task, share of the Plus limit | Numbers per model; then choose the suggested model |
| 2 | Claude API key card with the credit text and link | Text checked against Anthropic's page |
| 3 | `--mcp` stdio shim, socket to the app, per-client consent, `begin/look/act/finish/stop/status`, `--print-config` (P5-C) | Same `TaskRunner` tests pass when a hostile MCP client calls; the client cannot approve its own step |
| 4 (optional) | `CodexAppServerClient: ModelClient` with `isolatedDynamicTools`; look for the reply flag, otherwise refuse | Only if it beats step 1 in measurements, or a user needs a feature only Codex has |

- "Uses my installed Codex" can be met without risk by step 3. For step 1 an installed Codex is not needed, and saying so in the settings avoids confusion.
- Refactoring needed: `ProviderClient` holds a fixed `APIKey?`. Replace it by a credential source that can refresh and can say "limit reached", "not eligible" or "sign in again".

**What the settings must say (draft)**
- *ChatGPT plan:* "Use your ChatGPT plan. You sign in with OpenAI in your browser; Open Dive never sees your password or your chats. Your tasks, and pictures of your screen, go to OpenAI under your account and count toward your plan's limits, which all your apps share. Voice is not included. When the limit is reached the task stops; nothing is charged to an API key." Buttons: Continue with ChatGPT, Manage usage, Sign out. No claim of partnership with OpenAI.
- *Claude:* "Claude plans (Pro, Max) cannot be used inside other apps. Use a Claude API key. If you have Max, Ultra or Team, your plan may include monthly API credit: claim it under claude.ai → Settings → Billing, then paste a key from that organisation." Next to it: "Already using Claude Code? Let it drive Open Dive, on your own plan."
- *Agents (MCP):* "Off by default. A connected agent can ask to see your screen and act on it. Open Dive still asks you about risky steps, and Esc stops everything. Pictures may be stored by that agent; Claude Code keeps them in its own folder. That agent's provider, terms and limits apply."
- Say "Works with Claude Code" and "Works with Codex" in plain text only, no logos: Anthropic allows accurate plain-text mention but not its names or logos in our product or feature name ([legal page](https://code.claude.com/docs/en/legal-and-compliance)).

### Gaps
- Decisions only the owner can make: whether to ask Anthropic for written approval; whether Open Dive stays free (a paid version changes the OpenAI answer); a live test with a real ChatGPT Plus or Pro account on a Mac.
- A lawyer should confirm the readings of "competing product" and "connected application only".
