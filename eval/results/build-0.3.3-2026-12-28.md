# 0.3.3, build 819 (7b891aa), checked on the Mac on 28 December 2026

SHA-256 `e5a1838af18c9b863477174b4e92e6c1c2fb86bd229a194836e6eaa44768008d`. Virtual M4, 1280 × 800.

## Safari is NOT tested with this build
From about 06:50 UTC on nothing drawn by WebKit worked on that Mac. Safari showed a page of three lines as white, and its graphics processes hung in the driver (state "U"). 0.3.0 failed on the same web tests, side by side. Safari was last right with build 808 (0.3.2); between the two only the waiting for pictures has changed.

## The whole suite
Cut off by its guard of 35 minutes, because every dead page waits until its time is over. Pieced together:

| Part | Result |
|---|---|
| Without a screen: 55 + 700 + 6 | passed |
| The app: 104 | passed |
| The driver: 139 names | 14 failed, 13 of them in Safari or WebKit pages. 12 had not had their turn and passed afterwards |
| `theDriverConforms` | failed in the run and in 2 of 3 right after it, "some of the text may be missing". An hour later 6 of 6, 0.3.0 beside it 7 of 7. Earlier 0.3.0 failed 1 of 6 |
| Everything in Chrome | right: form, page with a slider and a list, menus 48 of 48 |

## The new part
| | |
|---|---|
| Looks with a picture in Chrome, one every 5 s | 7 of 30 before, 22 of 30 now; median look 2.1 s before, 0.9 s now (measured at 003a707) |
| Late picture waited for | 7 of 8. Once it came 12 ms too late in a test that lay too close to the limit |
| Two looks in vain, then no more waiting | 3 of 3: 3.1, 3.1, 0.06, 0.06 s; the next task waits again |
| Passwords in Chrome | 5 of 5: 25 pictures with the field on the screen, none shows it |
| Password field in a box that scrolls | 25 pictures in 3 runs, none shows it |

Installed from the image in place of 0.3.1: asked from Home 6 of 6 requests had a picture, and Advanced shows "6 of 6".

Not done: no real model.
