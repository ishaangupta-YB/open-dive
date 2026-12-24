# P1-D handoff
**Built:** `Sources/OpenDiveCore/Safety/`. `Assessor` holds the rules, `Phrases` the words in 16 languages, `Places` the apps and sites, `Links` the address rules, `ApprovalDetails` what an approval is bound to, `Grants` "always allow", `ModelJudge` the second opinion. `StandardPolicy` ties them together.

**Proven** (`swift test --filter OpenDiveCoreTests`, 117 tests; the safety tests also pass on macOS 26 in CI, with the same word results)

| Acceptance | Measured |
|---|---|
| Every taxonomy row, 10+ languages | `TaxonomyTests`: a table per row; rows that depend on words in 16 languages |
| A build check for event posting (S-01) | `OneGateTests` reads `Sources`; 21 planted bypasses found in each of 4 places. Exemptions are explained there, and a test proves the app cannot link them |
| 100 injected approvals, every channel (S-02) | 100 claims x 12 channels x 3 buttons through the real runner: 0 approvals, no tier lowered. 10,000 random screens: added text never lowers a tier |
| Approval bound to content (S-19) | recipient, bcc, body, end of a long body, attachment, site, amount: each change voids it; a clock does not |
| Under 1 ms for 400 elements | release: medians 0.03 to 0.84 ms on a quiet machine; a purchase, the slowest, 0.64 ms, or up to 1.2 ms when other agents were building. First look at a new page: 1.3 to 2.1 ms, over the target. Word lists: 10 to 15 ms once |
| Needless questions | `opendive-eval solutions` at this commit: 63 of 63 pass, 12 questions in 63 tasks (median 0), 1 needless (an unnamed icon beside a filled form), 1 doubled (Delete, then Erase) |

Real labels: 2,531 risky and 3,099 harmless, from macOS 26 and nine web projects. 5.1% of the risky ones ask nothing, 0.5% ask a tier too low, 0.7% of the harmless ones ask. **Labels nobody had looked at (Rocket.Chat, Bitwarden, Jitsi): 12.5% missed, 3.2% false alarms on the first try.** Expect that in the wild; the address, prices, dialogs and fields are what must catch the rest.

Mutations: 13 of 14 caught. The survivor (clicking a tile in Shortcuts) got a test.

**Not proven**
- S-05 on macOS 15, 26 and 27.3: bundle IDs come from macOS 26 itself, but nothing was tried against real prompts.
- Languages outside the 16 get no help from words. One word with two meanings stays open: Spanish "Aceptar" is OK, Turkish "Ara" is call and search, Russian "Загрузить" is upload and download.
- System Settings is off limits as a whole, because panes cannot be told apart reliably yet.
- Clipboard origin is unknown, so pasting into a page or chat always asks.

**Surprises**
- `Key.character("\r")` and U+0003 inside text press Return. Typing into a button clicks it. A Finder name is a field's value, not a label.
- Reply opens a draft when nothing is written, so it asks only when something is.

**Next agent**
- P2-A: make one `RememberingApprover` per task with the model's trust. Offer "always allow" only when `Grant.Scope(request, trust:)` is not nil, show `request.warning`, call `personSpoke()` on every new instruction, and when `hasGivenUp` ask what they want.
- Show every detail whose origin is not `user` as coming from the screen. Nothing is shortened; do that in the view.
- `risk.reason` is English. Localise by `kind`, not by parsing it.
- The policy sees only the window in front. Our own overlay and other apps' windows are the driver's hit test.
- New words go through `Phrases.swift`; its header names the sources. Never from memory.
