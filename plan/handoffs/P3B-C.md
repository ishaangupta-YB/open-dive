# P3B-C handoff: honest steps

**Built**
- `Runner/Effect.swift`: what a step hit, and the most telling differences between two screens. `StepOutcome.changed(Effect)` stands beside `verified`. The model reads `Clicked Button "Refresh". Changed: text "Refreshed." appeared.`
- A click at a coordinate or on something nameless is never certain. The model must look once more before it may finish, and the history says "Something changed" instead of "Done".
- "No effect seen" stays with the task: a summary that does not mention it is sent back once. When the effect comes later than we waited (0.8 s), the next turn sees it and the doubt is gone.
- Circles, the same steps over and over, looking only, and four fruitless steps bring the stronger model **before** the task ends. Not when the person, a rule or a restless screen was in the way. The bar says "Trying a stronger model", and a remark names it and says that it costs more.
- A control without a name is listed with its help text or identifier: `e7 Button "" (hint: "Print")`, cleaned, 60 characters.
- `Provider.isLocal` is said for each provider and no longer guessed from a missing key.

**Proven** (`scripts/test.sh EffectTests`, `EffectWords`)

| Acceptance | Test |
|---|---|
| The wrong button beside the nameless printer is never a success | `theWrongButtonBesideThePrinterIsNoSuccess` |
| A nameless control carries its hint | `aNamelessControlSaysWhatTheAppSaysAboutIt` |
| Covered or disabled is refused with the reason | disabled: `aDisabledControlIsRefusedWithTheReason`. Covered was there already: `TargetCheck.uncovered`, tested on the Mac by the driver's own tests |
| Circles reach the stronger model | `whoGoesInCirclesIsRelievedBeforeTheEnd`, `whoOnlyLooksIsRelievedToo` |
| An unproven step stays unproven | `anUnprovenStepIsNotForgottenATurnLater`, `aSlowEffectIsSeenWhenItComes` |
| No key does not mean "on this Mac" | `aProviderWithoutAKeyIsNotThereforeOnThisMac` |

Faults planted and caught: every click certain; `isLocal` true by default.

**Not proven**
- The words were not tried on Haiku or Luna. The free DeepSeek is the only model there is money for.
- What the stronger model cost is in the total, and not shown by itself.
- A named button that is the wrong one is certain to the code. Only the text of what changed can tell the model.

**Next agent**
- Words from the screen may stand in a tool's result, in quotes. They may not stand in a note of ours (`.note`): the model trusts those.

**Reviewed** on 2026-12-27 by the watching session, with build 697 (0.3.0): done. Open, and not of this task: `itIsAboveAFullScreenApp` failed in that whole run because TextEdit, still opening, said yes to full screen and stayed as it was (the test asks again now; 5 of 5); `everyCharacterArrivesExactlyOnce` once refused a field under the test window's own completion list; `readingIsFast` fails now and then when the virtual display goes silent.
