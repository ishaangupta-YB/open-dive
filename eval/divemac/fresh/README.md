# 92 signs that nobody has looked at while the sheet was shaped

From larger displays (1512 × 982 and 2560 × 1440 at 2x), recorded on 27 December 2026. `plain`: as 0.3.0 sends it. `sheet`: with the sheet of signs as a second picture. **The sheet's form is frozen.** Asked once each, that is its real test (the 68 in `screens/` are what it was shaped on):

    opendive-eval screens --model sybil:deepseek-ai/DeepSeek-V4.1-Flash-1214 --folder eval/divemac/fresh/plain --items eval/divemac/fresh/signs.json --pause 5 --out plain.jsonl
    opendive-eval screens --model sybil:deepseek-ai/DeepSeek-V4.1-Flash-1214 --folder eval/divemac/fresh/sheet --items eval/divemac/fresh/signs.json --pause 5 --out sheet.jsonl
    eval/divemac/compare.py eval/divemac/fresh/signs.json plain.jsonl sheet.jsonl

If the sheet does not win here, it goes out of the app. `repaired.json`: the 8 items of the first set that were unfair, to be asked again in `screens/`. Sybil answers again from about 20:45 UTC on 28 December.
