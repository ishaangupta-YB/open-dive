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
