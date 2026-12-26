# P2-C handoff

**Built**
- *Setup* (`Sources/OpenDiveApp/Onboarding/`): one window with six steps and the state of each: consent, model, control, screen, first picture, first task. `SetupModel` reads nearly everything from the Mac each time, so it resumes by itself; it stores only "the picture was taken" and "setup is finished". Opens by itself on the first run and when a permission is lost.
- *Settings* (`Sources/OpenDiveApp/Settings/`): general (shortcut, bar, speed, take-over, display, custom instructions, memory, permissions), model, privacy, limits, history. `ModelDesk` holds provider, key, model, consent and test result for both windows, one object.
- *Facts* (`Sources/OpenDiveModels/Facts/`, tested on Linux): `ProviderFacts` (S-33), `ModelChoice`, `KeyCheck` ("Test this key"), `MacPrivacy` (pane names and steps by macOS version).
- *Permissions.swift*: ask, open the pane, `changes()` (a look per second only while a permission step is on show), the first picture, relaunch.
- *Perception*: `apply(_ preferences:)`, `isOffLimits(_:)`, `ViewingRules`, `Browser`, `DisplayNames`/`Screens`, notification layer, `Snapshot.moreAbove`/`moreBelow`.
- Pictures: `docs/screens/setup-and-settings.png`; all of them with `scripts/mac.py <id> run WindowPictures`, in `pictures/`.

**Proven** (Daytona Mac, macOS 26.6.2, unless it says Linux)

| What | Command | Result |
|---|---|---|
| Nothing is captured or sent before the yes | `run ConsentTests` | the app's own parts, real `LiveSession`, real desktop. Before: 0 lines from ScreenCaptureKit in the log of the process, 0 looks, 0 connections, although every page was opened and every button that looks or sends was used. After the yes, the same witnesses see 104 lines and 1 request |
| First launch to a finished first task | `run FirstRunTests` | the real launcher, pressed through by accessibility, with a stand-in model on port 1234 and permissions given before: 3 presses, 2.0 s |
| Steps, resume, lost permission, refused picture, stale endings, another provider needs a new yes | `run 'SetupTests\|DeskTests'` | pass, no screen needed |
| Key test with real keys | `LIVE_MODELS=all … --filter KeyCheckTests` (Linux) | OpenRouter 1.2 s, Vercel 1.5 s, Sandbase 5.1 s; the same keys broken: "did not accept the API key" |
| Pane names for 15, 26, 27.0, 27.3 | `scripts/test.sh FactsTests` (Linux) | table and tests; only 26.6 was seen, see below |
| Excluded sites, in front, behind, and added while the app runs | `run anExcludedSite` | Safari and Chrome |
| Private windows, in front and behind | `run aPrivateWindow` | Safari and Chrome |
| Notifications and widgets | `run whatNotif` | 2397 sample points show them in an ordinary picture, 1 in ours |
| Chosen display, and one that is gone | `run theChosenDisplay` | pass |
| Where a list goes on | `run 'aLongTable\|aLongPage'` | 2,000-row table, 120-row page in Safari and Chrome: top, middle, end. No false "more above" from a skip link |
| Intel | `swift build --arch x86_64 --product OpenDiveLauncher` | builds, minimum macOS 15.0. Not run: no Intel Mac |

**Clicks of a first run:** 5 of ours (Agree · Allow… · Allow… · Take the Picture · an example) and one paste with Return, or no paste when the key is in the environment. macOS adds about 6 and a password. Good news never needs a Continue.

**Faults planted**, 18, each caught by a test (one of the first round, "a late answer counts for the new provider", was missed until `aNewKeyIsTestedForItself` existed):

| | Fault | Test that noticed |
|---|---|---|
| screen | setup looks at the screen before the yes | `nothingIsCapturedOrSentBeforeTheYes` |
| both | the key test does not ask for the yes | the same, and `nothingIsAskedTakenOrSentBeforeTheYes` |
| screen | hidden sites are only checked in front | `anExcludedSiteIsHiddenAndOthersAreNot` |
| screen | hidden windows behind are shown | the same |
| screen | notifications stay in the picture | `whatNotificationCentreDrawsIsInNoPicture` |
| screen | a link parked above the page counts as "more above" | `aLongPageSaysWhereItGoesOn` |
| screen | a long table looks complete | `aLongTableSaysWhereItGoesOn` |
| none | a picture before the yes · the stronger model stays with the old provider · a late answer counts for a new key · a refused key looks untested · nobody hears that a provider was never tried · an old ending ends the first task · a lost permission goes unnoticed | `SetupTests`, `DeskTests` |
| none | the end of a site's name is enough · a browser that says nothing is shown · any page about private browsing is hidden | `ViewingRulesTests` |

**Private browsing and sites, browser by browser** (S-34, best effort)

| Browser | How a private window is known | Address of the page | Tried |
|---|---|---|---|
| Safari | title ends in ", Private Browsing", in every language Safari has on macOS 26.6 | the page itself | yes |
| Chrome | title ends in "(Incognito)", in every language of Chromium; also "(Isolated)" | the window, before its elements can be read | yes |
| Firefox | title ends in "— Private Browsing", 29 languages from its translations | the page itself | no |
| Edge | "(InPrivate)" | as Chrome | no |
| Brave | "(Private…)", English only | as Chrome | no |
| Arc, Vivaldi, Opera | only if they write the title as Chromium does | as Chrome | no |

Known gaps: a browser that is not in `Browser` is not recognised at all. Tor in Brave counts only if its title begins with "(Private". A window in the background that changes to a hidden page by itself between our two questions can show for one picture. An embedded frame of a hidden site does not hide the page around it.

**Not proven**
- A Mac that never granted anything: how long the first run takes, whether the screen switch is noticed without a relaunch, whether the box about the first picture covers our text. The lead measures it.
- macOS 15, 27.0 and 27.3: names come from Apple's user guide, support article 149699 and release notes, all linked in `MacPrivacy`. Apple's guide for 27 still says "Accessibility" where its release notes say "Device Control and Data Access", so that row says both.
- OpenAI, Anthropic, Google, DeepSeek, Groq, Ollama, LM Studio and llama.cpp directly (board #29): settings say "Not verified by us yet" until the person's own test passes.
- A new display while the app runs: `DisplayNames` follows AppKit's notification; in a test process that notification comes or does not.
- VoiceOver was not listened to; labels are there, and `FirstRunTests` finds its buttons through them.

- One closing run of everything at the last commit. The last ones were disturbed by a stray copy of the app outside the screen lock, then the Mac stopped. Before that the author reports that every suite had passed, each in its own run.

**Surprises**
- Chrome names its page and says "(Incognito)" in the window at once, seconds before its elements exist. Safari never names the page in the window.
- One process draws banners, the notification centre and the desktop's widgets, in a window as large as the screen. It is left out of pictures without gray, or everything would be gray. So the agent cannot see a widget.
- ScreenCaptureKit writes to the log without a subsystem. Look for the sender.

**Next agent**
- Look at every link in `ProviderFacts` before a release and set `checked`. A new provider needs facts: `FactsTests` fails without, and settings would say "Unknown" with a warning.
- Settings offers a stronger model only from the same provider, because consent names one.
- `OnboardingPart.launch` does nothing without a `desktop`, so tests and the stage are left alone.
- Tests of the app: `PretendMac` plays any Mac, `context()` makes an app without a Keychain.
- Voice (Phase 3): add the microphone as a step in `SetupStep`, extend the consent text ("Sound. Voice comes later and asks first") and ask for a new yes: the old one did not cover sound.
