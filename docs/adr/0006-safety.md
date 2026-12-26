# ADR-0006: Safety decided by code, not by the model

**Status:** Accepted, baseline implemented in `Policy.swift` · **Evidence:** research/notes/09

## Context
Adaptive attacks broke most of 12 published prompt and detector defences more than 90% of the time. People approve 93% of prompts, so asking often protects nobody.

## Decision
Every effect passes one local gate with fixed tiers:

| Tier | Examples | Who decides |
|---|---|---|
| Run | read, scroll, open an app | agent |
| Run, undoable | edit a draft | agent, shown |
| Confirm | send, delete, submit, unknown button | person, voice allowed |
| Confirm physically | pay, install, erase | real click or Touch ID, never voice |
| Never | passwords, terminals, security settings, our own windows | person does it themselves |

- Only the user's own speech or typing grants authority. Screen text can raise a tier and never lower one.
- Hidden characters are stripped, and secure fields are masked before an image is encoded.
- Password managers are never read, captured or controlled.
- Local models start in the strictest profile: an undefended 8B vision model was compromised 92% of the time.

## Consequences
- Terminal automation is off. Turning it on is a deliberate later feature.
- Labels alone can be faked by a page, so P1-D adds address, amount and position signals.

## Amendment, 2026-12-26: "Never ask me"
The user asked for a setting that never asks. `Preferences.neverAsks`, off by default, answers both "Confirm" tiers with `ApprovalMethod.standing`: sending, deleting, paying, installing and erasing then happen without a question.

It does not change:
- **The "Never" tier.** Passwords, terminals, security settings and our own windows stay closed, so the agent cannot turn the setting on for itself.
- **Warnings of the AI service.** They are always put to the person. Google's terms forbid answering them automatically (research/notes/09).
- **The rest of the gate.** The target is checked again, a pause or stop still counts, and nothing goes ahead while nobody could stop it.
- **The record.** The history says ", without asking you", and the spending limits hold.

The price: a page or an email that fools the model can then send, pay or delete, and nobody is asked. So the person turns it on themselves with Touch ID or their password, after reading that sentence, and the bar shows it while a task runs. Turning it off counts from the next step. The choice is stored with the other preferences, so another program running as the same user could set it; unlike a grant it has to outlast a restart.

**Tried in the real app on a Mac:** it is off at first. "Never Ask" in the alert brings the box of macOS; Cancel there leaves the switch off, stores nothing, and Settings comes back to the front. Everything after a yes is covered by tests in which the proof is answered for. **Not tried:** a real fingerprint or password, because the test Mac's password is not known, and the setting on real mail, payments or files.

## Amendment, 2026-12-26: three choices of how much is asked
The user was asked at every step of a search, with a model of `strict` trust: before every "Next", every button without a name, and every address with a query. "Always Allow" was never offered with such a model. Asking that often protects nobody (see Context).

`Preferences.approvals`:

| Choice | Asks before |
|---|---|
| `everything` | as before: every risky step, and every step of which nobody can say what it does |
| `important`, the default | paying, sending, deleting, installing, sharing, uploading, signing, accounts and permissions, a filled-in form (`RiskAssessment.isImportant`) |
| `never` | nothing. See the amendment above; Touch ID or the password turns it on |

- The tiers and the gate are unchanged. An unclear step still counts as "Confirm"; the session answers it itself, and the history says ", without asking you".
- When two reasons weigh the same, the important one is kept, so it cannot hide behind an unclear one.
- A search for the person's own words is no longer a question. A number, an address or many words of the model's own in it still are.
- **"Always allow in this session"** now also covers unclear steps, signing in and terms, for one app and site, and models of strict trust. Never deleting, paying, installing or permissions. A yes given to a model that is hard to fool does not count for one that is not.

The price: a weak model that a page has fooled can press "Next" or an unnamed button without a question. It cannot send, pay or delete that way as long as the screen says so.
