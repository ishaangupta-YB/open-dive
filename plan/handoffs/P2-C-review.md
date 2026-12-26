# P2-C review

Reviewed c76217e on Linux. No Mac was available, so nothing here was compiled or run on macOS. No real key was used.

**Defects found and fixed.** Those with a test had it first, and it failed

| Severity | Defect | Test | Commit |
|---|---|---|---|
| High | Who agreed to Ollama "on this Mac" had also agreed to its cloud. With a model named "…cloud" the screen went to Ollama's servers without a new yes, and the live sign (S-29) said that nothing leaves this Mac. The cloud is now a receiver of its own, "Ollama Cloud", with facts from Ollama's page | `aYesToThisMacIsNoYesToTheCloud`, `aCloudModelHasItsOwnReceiverAndFacts` | 4aabd34 |
| High | Withdrawing did not end a request that was open. It ran on, and could be sent again up to three times after a lost connection. Settings promise that nothing is sent any more. The session now looks every 250 ms while a task runs | `consentTakenBackEndsARequestThatIsOpen` | 4aabd34 |
| Medium | Consent withdrawn during a pause: pressing "go on" took a new picture before anything asked | `consentTakenBackDuringAPauseMeansNoMoreLooks` | 4aabd34 |
| Medium | A hidden site was shown in the reader of Firefox and Edge, which name the page encoded inside their own address | `theReaderViewOfAHiddenSiteIsHidden` | bc97396 |
| Medium | Who pasted `https://www.bank.example` hid only that host. The login on another host of the bank was shown | `wwwStandsForTheWholeSite` | bc97396 |
| Medium | The facts about OpenRouter, the provider we start with, left out that it or the company behind it may keep requests on "Safety Retention" routes, and linked a page that says it is not about OpenRouter's own rules | `whatOpenRouterKeepsIsQuotedFromItsOwnRules` | e7f6ab6 |
| Low | Sandbase has four routes and one key. Replacing the key on one left "Works" on the others | `aNewKeyIsUntestedOnEveryRouteThatUsesIt` (Mac) | 2e81193 |
| Low | A Keychain error stayed on show after another provider was chosen | none | 2e81193 |

**To do on the next Mac:** `run 'DeskTests|SetupTests|ConsentTests|FirstRunTests'` for 2e81193. `ModelDesk.swift` was compiled on Linux, and the two new desk tests were played there with the old and the new file: they fail with the old one. The three view files were only parsed. In them the consent texts name the receiver, and the model step asks for the new yes when a cloud model is chosen.

**Checked without finding a defect**

| What | How |
|---|---|
| Nothing before the yes; another provider needs a new one; a stronger model of another company is refused | read, and the session's tests |
| Keys: only Keychain or environment, not in stored results, bound to one https host, redirects not followed, a key quoted in an error taken out | read, and the tests of models |
| Pane names | Apple's pages for macOS 15 and 26 and article 149699 say what we say. The 27.3 notes name "Device Control and Data Access" as what was split. Apple's guide for 27 says "Accessibility", and our row for 27.0 says both |
| `ProviderFacts` | all 17 sources opened again on 2026-12-26 and searched for what we say. Everything has support but the two sentences about OpenRouter above, for which the right page is linked now. The pages were not read to the end |
| Addresses: port, upper case, name and password, dot at the end, blob:, view-source:, broken paths, other alphabets | `HiddenSitesTests` |
| Preferences that do not decode | read: consent is then missing, never assumed. Setup starts again |

**Open**

| Severity | What |
|---|---|
| Medium | A page in `about:blank` that a hidden site opened and filled has no address that gives it away. Same for a frame of a hidden site in another page (in the handoff) |
| Medium | Something hidden in the middle of a task: `HistoryItem.hiding` cleans earlier screens of that app or site in front. It does not know private windows, single hidden windows, or a hidden site that stood behind in an earlier picture. Those can be sent again until the task ends. Read, not run |
| Low | `ViewingRules.whyHidden` takes an empty address for a known one, so such a window is shown. Whether any browser gives "" has to be seen on a Mac: hiding it blindly could hide every new tab |
| Low | A cloud model under another name (`ollama cp`) cannot be told from a local one |
| Low | One picture may still be taken in the 250 ms after withdrawing. It is not sent |
| Low | On 27.3 "Choose Apps" offers "Ask First" and "At Any Time" for each app (article 149699). Setup does not mention it, and with "Ask First" macOS will ask in the middle of a task |
| Low | `SetupModel.Record` loses "finished" when a later version adds a field, because it demands every field |

**Not proven without a Mac:** the names on 15, 27.0 and 27.3 as they stand on the screen (`isSeenByUs` is true only for 26.6), whether both links to System Settings open the right pane on 27.3 (one report says so), Apple's page about screen recording for 27 (it answered 429 each time), a first run on a Mac that never granted anything, and every row about browsers.
