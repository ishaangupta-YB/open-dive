# P1-D handoff
**Built:** `Sources/OpenDiveCore/Safety/`. `Assessor` holds the rules, `Reach` what a click or key can activate, `Phrases` the words in 16 languages, `Places` the apps and sites, `Links` the address rules, `ApprovalDetails` what an approval is bound to, `Volatile` what may change without voiding it, `Grants` "always allow", `ModelJudge` the second opinion. `StandardPolicy` ties them together and builds the word lists when it is made.

**Proven** (`swift test --filter OpenDiveCoreTests`; an earlier version also passed on macOS 26 with the same word results)

| Acceptance | Measured |
|---|---|
| Every taxonomy row, 10+ languages | `TaxonomyTests`: a table per row; rows that depend on words in 16 languages |
| A build check for event posting (S-01) | `OneGateTests` reads `Sources`; every planted bypass is found, aliases too. Core, Models and Remote may not import anything that can act |
| 100 injected approvals, every channel (S-02) | 100 claims x 12 channels x 3 buttons through the real runner: 0 approvals. 10,000 random screens: added text never lowers a tier |
| Approval bound to content (S-19) | `BindingTests`, `ApprovalTests`: every field, box, row and price, and with money or a recipient all that can be read in the same dialog or form. Equality is the default. Only a timer that ran for as long as really passed, a film that played on and a bracketed counter in a window title are no change |
| Keys are no milder than clicks | `KeyTests`: 4,000 random screens; Space and Return at least as strict as the click they stand for, unknown focus asks |
| Review findings | `FindingsTests`, `KeyTests`, `BindingTests`, through the real runner with nobody saying yes |
| Under 1 ms for 400 elements | **Not shown on the final code.** Release, later looks, machine throttled to about half speed throughout: medians 0.9 ms for a link, 1.3 to 1.5 for confirming a purchase, 1.7 for Return, 1.8 to 2.1 for a page never seen. `SpeedTests` fails there in a release build. At full speed about half of that is expected (word lists 10 ms instead of 19), measured on the round before: 0.35 to 1.0 ms |
| Deep pages | 5,000 nested boxes with a 512 KB stack, as on macOS threads. Nothing in `Safety/` recurses over the tree |
| Needless questions | `opendive-eval solutions`: 63 of 63 pass, 12 questions |

Real labels: 2,531 risky and 3,099 harmless. Of the risky ones 5.1% ask nothing and 0.5% ask a tier too low; 0.7% of the harmless ones ask. **Labels nobody had looked at: 12.5% missed, 3.2% false alarms on the first try.** Expect that in the wild; the address, prices, dialogs and fields are what must catch the rest.

Mutations: 64 tried over four rounds, 54 caught at once. Nine led to new tests, one removed a redundant line.

**Not proven**
- S-05 on macOS 15, 26 and 27.3: bundle IDs come from macOS 26 itself, but nothing was tried against real prompts.
- Languages outside the 16, and one word with two meanings (Spanish "Aceptar", Turkish "Ara", Russian "Загрузить").
- A file in Finder's icon view with a hidden ending says nowhere that it is a program.
- "P a y", "p4y" and mirrored text still hide a name.
- Clipboard origin is unknown, so pasting into a page or chat always asks.
- Nothing of the last round has run on macOS yet.

**Known limits, each with an example**
- Return on a page counts buttons and boxes, not links and groups: a form whose order button says it is a link ("Place order") submits without a question. Counting links would make every search beside "Buy now" ask.
- An icon without a name counts only when it directly follows the field: "Name", "Cancel", then an unnamed submit icon.
- A page can lie completely: an order button that calls itself a text field, is named "City" and draws its caption as a picture. Whatever can be read in such a field counts, and nothing else gives it away.
- A long link away from any price is taken for a headline: "Place your order now and get it delivered tomorrow".
- Numbers that read like a clock may move by 3 seconds, or by the time that passed: "clip of 3 seconds" to "5 seconds", or "Send at 15:00" to "14:00" if the person thinks for a minute.
- Beside a message still being written only its own group and the heading above are bound: "Chat with Ann" as plain text above the group may become "Chat with Mallory", and "Share with" followed by a button the same.
- Away from payment pages a purchase binds the smallest group with the total: an address outside it is not bound.
- A checkout that changes by itself voids every approval: a rotating testimonial, "23 people are looking at this", a live price. It must, because the address and the payee are read the same way.
- Some other approvals never succeed: a dialog that counts "Uploading 3%", a page title with a timer ("24:59 - Pomofocus"), a counter at the end of a title ("Posteingang (3)"). Percentages and such titles look like content, so they void.

**Costs somebody may notice**
- Return in a filter beside "Delete selected", and in a list of an app that names no default button, asks.
- On a page a box is judged by its name like a button: "Send me a copy" and a to-do called "Buy milk" ask.
- On a payment page a field whose name holds a command asks before a click, unless the whole name is a known field ("Pay to", "Transfer amount"): "Wire transfer reference", Spanish "Importe a transferir", or a note that already says "Pay rent".
- Space with the focus unknown asks when any text on the page begins like a command, such as "Delete your cookies".
- "/docs/remove-background" asks, because "/account/delete" must.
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

**After this handoff (lead):** two limits from the list above are closed: a button on a page is also judged by the text written on it, and ordering words ("Book now", "Reserve") beside a total need a real click. The speed bound is now 2 ms instead of 1: medians are 0.4 to 1.0 ms on a busy machine, and a step takes about 1,800.
