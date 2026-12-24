# P1-D handoff
**Built:** `Sources/OpenDiveCore/Safety/`. `Assessor` holds the rules, `Reach` what a click or key can activate, `Phrases` the words in 16 languages, `Places` the apps and sites, `Links` the address rules, `ApprovalDetails` what an approval is bound to, `Volatile` what may change without voiding it, `Grants` "always allow", `ModelJudge` the second opinion. `StandardPolicy` ties them together and builds the word lists when it is made.

**Proven** (`swift test --filter OpenDiveCoreTests`; an earlier version also passed on macOS 26 with the same word results)

| Acceptance | Measured |
|---|---|
| Every taxonomy row, 10+ languages | `TaxonomyTests`: a table per row; rows that depend on words in 16 languages |
| A build check for event posting (S-01) | `OneGateTests` reads `Sources`; every planted bypass is found, aliases too. Core, Models and Remote may not import anything that can act |
| 100 injected approvals, every channel (S-02) | 100 claims x 12 channels x 3 buttons through the real runner: 0 approvals. 10,000 random screens: added text never lowers a tier |
| Approval bound to content (S-19) | `BindingTests`, `ApprovalTests`: every field, pop-up, box, slider, letter, heading and price. Clocks, "1 minute ago" and unread counts do not void it |
| Keys are no milder than clicks | `KeyTests`: 4,000 random screens; Space and Return at least as strict as the click they stand for, unknown focus asks |
| Review findings | `FindingsTests`, `KeyTests`, `BindingTests`, through the real runner with nobody saying yes |
| Under 1 ms for 400 elements | release, later looks: medians 0.35 to 0.95 ms (Return is the slowest), up to 1.3 ms while others build or the machine is throttled. First look at a new page: 1.0 to 1.8 ms. Word lists: 10 to 20 ms once |
| Needless questions | `opendive-eval solutions`: 63 of 63 pass, 12 questions, as before the review |

Real labels: 2,531 risky and 3,099 harmless. Of the risky ones 5.1% ask nothing and 0.5% ask a tier too low; 0.7% of the harmless ones ask. **Labels nobody had looked at: 12.5% missed, 3.2% false alarms on the first try.** Expect that in the wild; the address, prices, dialogs and fields are what must catch the rest.

Mutations: 31 tried over both rounds, 27 caught at once, among them the four the reviewer planted. The other four led to new tests.

**Not proven**
- S-05 on macOS 15, 26 and 27.3: bundle IDs come from macOS 26 itself, but nothing was tried against real prompts.
- Languages outside the 16, and one word with two meanings (Spanish "Aceptar", Turkish "Ara", Russian "Загрузить").
- A file in Finder's icon view with a hidden ending says nowhere that it is a program.
- "P a y", "p4y" and mirrored text still hide a name.
- Clipboard origin is unknown, so pasting into a page or chat always asks.

**Costs somebody may notice**
- A web button that names a price asks for a real click, "Add to cart $12" included.
- "Call the plumber" as a button asks, because "Call Ann" must.
- System Settings is off limits as a whole.
- "Always allow" is offered only when a field itself holds the address, never for deleting. Apple Mail shows names instead, so there it rarely is.

**Next agent**
- P2-A: make one `RememberingApprover` per task with the model's trust. Offer "always allow" only when `Grant.Scope(request, trust:)` is not nil, show `request.warning`, call `personSpoke()` on every new instruction, and when `hasGivenUp` ask what they want.
- Show every detail whose origin is not `user` as coming from the screen. Nothing is shortened; do that in the view.
- Make the `StandardPolicy` at launch: the word lists take 10 to 20 ms.
- `risk.reason` is English. Localise by `kind`, not by parsing it.
- The policy sees only the window in front. Our own overlay and other apps' windows are the driver's hit test.
- New words go through `Phrases.swift`; its header names the sources. Never from memory.
