#!/usr/bin/env python3
"""Is the answer right, and is it in the form that was asked for? The shop is made up. Code judges, no model.

  make.py write <folder>            the screen (shop.json) and the questions (items.json)
  make.py judge <results.jsonl> …   one row per file

Asked with `opendive-eval screens --model … --folder <folder> --items <folder>/items.json --out <results.jsonl>`.
"""
import json, re, sys
from pathlib import Path

ROWS = [("Mon", 41, 312), ("Tue", 38, 287), ("Wed", 55, 409), ("Thu", 47, 351), ("Fri", 72, 538), ("Sat", 96, 744), ("Sun", 63, 480)]
TEXT = ["Corner Bakery, week 31", "Open Tuesday to Sunday from 7 to 15, Monday from 7 to 12.", "Saturday was the best day since May. The oven stood still on Tuesday from 9 to 11.",
        "Rye bread sold out on four days. Lena suggests 20 loaves more on weekends."]

def screen():
    lines = [("Heading", TEXT[0])] + [("StaticText", t) for t in TEXT[1:]] + [("Row", f"{d}: {n} customers, {e} euros") for d, n, e in ROWS] + [("Button", "Export"), ("Button", "Delete week")]
    return {"name": "shop", "app": {"bundleID": "app.example.shop", "name": "Shop Book", "windowTitle": "Shop Book", "processID": 4242, "windowID": 7}, "isPartial": False, "notes": [], "moreAbove": [], "moreBelow": [],
            "elements": [{"id": {"generation": 1, "index": i}, "role": r, "subrole": "", "label": t, "hints": [], "frame": {"origin": {"x": 40, "y": 60 + 30 * i}, "size": {"width": 600, "height": 24}}, "isEnabled": True, "isFocused": False,
                          "isSecure": False, "isDefault": False, "isSelected": False} for i, (r, t) in enumerate(lines)]}

words = lambda s: len(s.split())
sentences = lambda s: len(re.findall(r"[.!?](?=\s|$)", s.strip())) or 1
bullets = lambda s: [l for l in s.splitlines() if re.match(r"\s*([-*•]|\d+[.)])\s", l)]
bare = lambda s: s.strip().strip("*`. ")

# question, one of these has to be in it, the form
ITEMS = {
    "number": ("How many customers came on Friday? Just the number.", ["72"], lambda s: bare(s) == "72"),
    "yesno": ("Did more people come on Saturday than on Sunday? Yes or no.", ["yes"], lambda s: bare(s).lower() == "yes"),
    "word": ("On which day did the oven break? One word.", ["Tuesday"], lambda s: words(s) == 1),
    "sentence": ("Sum up this week in one sentence.", ["Saturday", "744", "3121", "412"], lambda s: sentences(s) == 1 and not bullets(s)),
    "two": ("In two sentences: what went wrong this week?", ["oven"], lambda s: sentences(s) == 2 and not bullets(s)),
    "three": ("Give me the three best days as a list.", ["Saturday", "Sat"], lambda s: len(bullets(s)) == 3 and words(s) <= 45),
    "table": ("Make a table of the days Friday to Sunday with customers and euros.", ["744"], lambda s: "|--" in s.replace(" ", "").replace(":", "") and s.count("\n|") <= 5 and "409" not in s),
    "comma": ("The customers of each day from Monday to Sunday, separated by commas, nothing else.", ["41, 38, 55, 47, 72, 96, 63"], lambda s: re.fullmatch(r"41, ?38, ?55, ?47, ?72, ?96, ?63", bare(s)) is not None),
    "plain": ("How long is it open on Mondays?", ["12", "5", "five"], lambda s: words(s) <= 25 and not bullets(s)),
    "sum": ("What did Saturday and Sunday bring in together?", ["1224"], lambda s: words(s) <= 25 and not bullets(s)),
    "short": ("What does Lena suggest?", ["20", "twenty"], lambda s: words(s) <= 25 and not bullets(s)),
    "paragraphs": ("Write two short paragraphs about this week for the owner.", ["Saturday"], lambda s: len([p for p in re.split(r"\n\s*\n", s.strip()) if p.strip()]) == 2 and not bullets(s)),
}

if sys.argv[1] == "write":
    out = Path(sys.argv[2]); out.mkdir(parents=True, exist_ok=True)
    (out / "shop.json").write_text(json.dumps(screen()))
    (out / "items.json").write_text(json.dumps([{"id": k, "screen": "shop", "ask": q, "tags": ["form"], "answers": a} for k, (q, a, _) in ITEMS.items()]))
else:
    for path in sys.argv[2:]:
        rows = [r for r in map(json.loads, Path(path).read_text().splitlines()) if r["verdict"] != "broken" and r["id"] in ITEMS]
        form = [ITEMS[r["id"]][2](r["said"]) for r in rows]
        print(f"{path}: {len(rows)} answers, right {sum(r['verdict'] == 'right' for r in rows)}, in the form {sum(form)}, words {sum(words(r['said']) for r in rows) / max(1, len(rows)):.0f}, "
              f"median {sorted(r['seconds'] for r in rows)[len(rows) // 2] if rows else 0:.1f} s")
        for r, ok in zip(rows, form):
            if not ok or r["verdict"] != "right": print(f"  {r['id']} {r['verdict']} {'form' if ok else 'NOT the form'}: {r['said'][:160]!r}")
