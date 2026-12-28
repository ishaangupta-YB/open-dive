# 0.3.2, build 808 (be25cad), checked on the Mac on 28 December 2026

SHA-256 `a68123a14438e005782699e1ce91aaa417e936eeb69d595734d8bbed857b0622`. Virtual M4, 1280 × 800. **No whole run of the suite was clean.**

## First whole run: 991 tests, 984 passed, 7 failed
| Test | Alone afterwards, and why |
|---|---|
| `passwordsInBrowsersStayHidden` | 5 of 5. In the whole run Chrome did not answer in time: the window was read in part and the picture withheld, as it must be. No text and no colour leaked |
| `theDriverConforms` | 6 of 6 (0.3.0 at the same hour: 5 of 6). "Some of the text may be missing": the app says so honestly |
| `whatNotificationCentreDrawsIsInNoPicture` | 3 of 3. It needs the desktop widgets, which had been hidden for another test |
| `safarisAddressFieldCanBeClicked` | 3 of 3. Safari's window had not come |
| `aMenuOfAPageTakesTheChoice` (Safari, by place) | 0 of 3: Safari does not open the page when the test starts it for the second time. In four earlier runs that got that far 8 of 8 choices were right |
| `readingIsFast` | 218 ms, limit 200. 0.3.0 on the same day: 220, 230, 183 ms |
| `textAndPictureShowTheSameMoment` | 2 of 3. 0.3.0 on the same day: failed 1 of 3 |

## Second whole run: void
17 tests failed, nearly all in Safari or in our own pages drawn by WebKit ("the scene never logged ready"). Right after it 0.3.0 failed on the same web tests as 0.3.2, twice each, in turns: WebKit on that Mac was broken. The app's own 104 tests passed.

## What is new, measured
| | before | 0.3.2 |
|---|---|---|
| Menu of a page in Chrome, `set_value` | 2 of 8 or fewer | 16 of 16, and 8 of 8 in the whole run |
| The same by its place | 1 of 8 | wavers: 8, 4, 0, 8, 8, 7 of 8. The check of identity refuses, which is safe |
| Two pages with every kind of field, Safari and Chrome | failed | 3 of 3, then repaired further; right in the first whole run |

**Not done:** no real model has worked with 0.3.2. It was not installed over 0.3.1 and tried by hand; its windows were opened and photographed.

**Known, not new:** in Chrome on that Mac pictures are often withheld (sometimes one look in thirteen or more gets one), with 0.3.0 as well.
