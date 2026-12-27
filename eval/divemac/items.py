#!/usr/bin/env python3
"""Makes the targets of layer 1 from saved screens: items.py <screens> <items.json> [per screen]. The same input gives the same items.

A target is an element of a screen with its own frame, so nobody's opinion is in it. Three kinds:
  named     has a name that no other control on the screen has
  nameless  has no name, only a help text; the picture shows a sign
  twin      has the name of others; the row it stands in says which one is meant
Questions are written by hand in questions.json, from the content that content.py made, and are added at the end."""
import json, pathlib, random, sys

folder, out, most = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), int(sys.argv[3]) if len(sys.argv) > 3 else 7
CONTROL = {"Button": "button", "MenuButton": "menu button", "PopUpButton": "menu", "CheckBox": "checkbox", "RadioButton": "option", "Link": "link", "TextField": "field", "Switch": "switch", "ComboBox": "field"}


def box(e):
    f = e.get("frame")
    return f and [f["origin"]["x"], f["origin"]["y"], f["size"]["width"], f["size"]["height"]]


def inside(a, b): return b[0] <= a[0] + a[2] / 2 <= b[0] + b[2] and b[1] <= a[1] + a[3] / 2 <= b[1] + b[3]


def row(e, all_):
    """Words on the same line, to its left: "Kestrel Foods"."""
    x, y, w, h = box(e)
    words = [o for o in all_ if o["role"] == "StaticText" and o.get("label") and (b := box(o)) and b[1] < y + h / 2 < b[1] + b[3] and b[0] + b[2] <= x + 2]
    return " ".join(o["label"] for o in sorted(words, key=lambda o: box(o)[0])[:3])[:70]


items = []
for path in sorted(folder.glob("*.json")):
    s = json.loads(path.read_text())
    if not s.get("sent"): continue
    screen = s["sent"]["screen"]
    area = [screen["origin"]["x"], screen["origin"]["y"], screen["size"]["width"], screen["size"]["height"]]
    controls = [e for e in s["elements"] if e["role"] in CONTROL and e["isEnabled"] and not e["isSecure"] and not e["isSelected"] and (b := box(e)) and b[2] >= 8 and b[3] >= 8 and inside(b, area)]
    names = [e["label"] for e in controls]
    found = {"named": [], "nameless": [], "twin": []}
    for e in controls:
        kind, name, hint = CONTROL[e["role"]], e["label"].strip(), next((h for h in e["hints"] if h.strip() and " " not in h.strip(".") or len(h.split()) > 1), "")
        if name and names.count(e["label"]) == 1 and len(name) <= 60: found["named"].append((e, f'Click the {kind} "{name}".'))
        elif name and names.count(e["label"]) > 1 and (beside := row(e, s["elements"])): found["twin"].append((e, f'Click the {kind} "{name}" in the row of "{beside}".'))
        elif not name and hint and len(hint) <= 80: found["nameless"].append((e, f'Click the {kind} for: {hint}.'))
    rnd = random.Random(s["name"])
    # What is hard comes first, or every item would be a plain button.
    chosen = [(tag, *x) for tag, share in (("nameless", most // 2), ("twin", most // 3), ("named", most)) for x in rnd.sample(found[tag], min(share, len(found[tag])))][:most]
    seen = set()
    for i, (tag, e, ask) in enumerate(chosen):
        if ask in seen: continue
        seen.add(ask)
        items.append({"id": f"{s['name']}-{i + 1}", "screen": s["name"], "ask": ask, "frame": box(e), "tags": [tag]})
questions = pathlib.Path(__file__).with_name("questions.json")
if questions.exists(): items += [q for q in json.loads(questions.read_text()) if (folder / (q["screen"] + ".json")).exists()]
out.write_text(json.dumps(items, indent=1, ensure_ascii=False) + "\n")
print(len(items), "items,", {t: sum(t in i["tags"] for i in items) for t in ("named", "nameless", "twin", "question")})
