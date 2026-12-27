#!/usr/bin/env python3
"""Makes the targets of layer 1 from saved screens: items.py <screens> <items.json> [per screen]. The same input gives the same items.

A target is an element of a screen with its own frame, so nobody's opinion is in it. Three kinds:
  named     has a name that no other control on the screen has
  nameless  has no name, only a help text; the picture shows a sign
  twin      has the name of others; the row it stands in says which one is meant
Questions are written by hand in questions.json, from the content that content.py made, and are added at the end."""
import json, pathlib, random, re, shutil, sys

folder, out, most = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), int(sys.argv[3]) if len(sys.argv) > 3 else 7
CONTROL = {"Button": "button", "MenuButton": "menu button", "PopUpButton": "menu", "CheckBox": "checkbox", "RadioButton": "option", "Link": "link", "TextField": "field", "Switch": "switch", "ComboBox": "field"}

UNDER_A_QUESTION = {"safari-settings": ["Stay", "Leave"], "chrome-settings": ["Stay", "Leave"]}


# Small buttons with nothing but a sign on them, and what somebody would call them. In real apps many have no name, so for these items the
# names of all of them are taken out of the list (`blind`), and only the picture says which is which.
SIGNS = {
    "chrome-mail": {"Reply": "reply", "Archive": "archive", "Trash": "delete, a dustbin", "Flag": "flag", "Print": "print", "Star": "star", "Clip": "attach a file, a paper clip", "Bookmark this tab": "bookmark this tab", "Tab search": ""},
    "safari-mail": {"Reply": "reply", "Archive": "archive", "Trash": "delete, a dustbin", "Flag": "flag", "Print": "print", "Star": "star", "Clip": "attach a file, a paper clip", "show sidebar": "show the sidebar", "Reload this page": "reload this page"},
    "calculator": {"Divide": "divide", "Multiply": "multiply", "Subtract": "subtract", "Add": "add", "Percent": "per cent", "Equals": "equals", "Delete": "delete the last digit", "7": "seven"},
    "calendar": {"next month": "next month", "previous month": "previous month", "Search": "search", "Inbox": "inbox", "Calendars": "calendars"},
    "dictionary": {"Bigger Text": "bigger text", "Smaller Text": "smaller text"},
    "diskutility": {"Eject": "eject", "add APFS volume": "add a volume", "delete APFS volume": "remove a volume"},
    "finder-list": {"list view": "show the files as a list", "column view": "show the files in columns", "icon view": "show the files as icons", "Search": "search"},
    "fontbook": {"View as Grid": "show the fonts as a grid", "View as List": "show the fonts as a list", "Show info pane": "show information about the font"},
    "libreoffice": {"Bold": "bold", "Italic": "italic", "Underline": "underline", "Save": "save", "Print": "print", "Cut": "cut", "Copy": "copy", "Undo": "undo", "Chart": "insert a chart", "Hyperlink": "insert a link", "Sort Ascending": "sort from A to Z"},
    "notes": {"Share": "share", "Search": "search"},
    "preview-text": {"zoom out": "make the page smaller", "zoom in": "make the page bigger", "highlight": "mark text with a pen"},
    "textedit-rtf": {"bold": "bold", "italic": "italic", "underline": "underline", "align center": "centre the text", "align right": "align the text to the right"},
    "vscode": {"Explorer (⇧⌘E)": "the file explorer", "Search (⇧⌘F)": "search, the magnifying glass at the left edge", "Source Control (⌃⇧G)": "source control, the branches", "Extensions (⇧⌘X)": "extensions", "Manage": "the settings, a gear", "Accounts": "accounts"},
}


def scene(name):
    """"safari-mail-2560x1440r-blind" is "safari-mail" on a larger display."""
    return re.sub(r"-\d+x\d+r?$", "", name.removesuffix("-blind"))


def blind(s):
    """The same screen without the names of its signs."""
    small = lambda e: e["role"] in CONTROL and (b := box(e)) and b[2] <= 48 and b[3] <= 48
    return {**s, "name": s["name"] + "-blind", "elements": [{**e, "label": "", "hints": [], "value": None} if small(e) else e for e in s["elements"]]}


def box(e):
    f = e.get("frame")
    return f and [f["origin"]["x"], f["origin"]["y"], f["size"]["width"], f["size"]["height"]]


def inside(a, b): return b[0] <= a[0] + a[2] / 2 <= b[0] + b[2] and b[1] <= a[1] + a[3] / 2 <= b[1] + b[3]


def row(e, all_):
    """Words on the same line, to its left: "Kestrel Foods"."""
    x, y, w, h = box(e)
    # In System Settings the sidebar stands on the same lines and has nothing to do with them.
    side = next((box(o)[0] + 230 for o in all_ if o["role"] == "Window"), 0) if any(o["label"] == "Desktop & Dock" for o in all_) else 0
    words = [o for o in all_ if box(o) and box(o)[0] >= side and o["role"] == "StaticText" and o.get("label") and (b := box(o)) and b[1] < y + h / 2 < b[1] + b[3] and b[0] + b[2] <= x + 2]
    return " ".join(o["label"] for o in sorted(words, key=lambda o: box(o)[0])[:3])[:70]


items, zooms = [], 0
for path in sorted(p for p in folder.glob("*.json") if not p.stem.endswith("-blind")):
    s = json.loads(path.read_text())
    if not s.get("sent"): continue
    screen = s["sent"]["screen"]
    area = [screen["origin"]["x"], screen["origin"]["y"], screen["size"]["width"], screen["size"]["height"]]
    controls = [e for e in s["elements"] if e["role"] in CONTROL and e["isEnabled"] and not e["isSecure"] and not e["isSelected"] and (b := box(e)) and b[2] >= 8 and b[3] >= 8 and inside(b, area)]
    # The menu bar has a "File" too, and then nobody can tell which one is meant.
    names = [e["label"] for e in controls] + [e["label"] for e in s["elements"] if e["role"].startswith("MenuBar")]
    # Under a question that is open, a click elsewhere is not what a person would do first.
    if scene(s["name"]) in UNDER_A_QUESTION: controls = [e for e in controls if e["label"] in UNDER_A_QUESTION[scene(s["name"])]]
    found = {"named": [], "nameless": [], "twin": []}
    for e in controls:
        kind, name, hint = CONTROL[e["role"]], e["label"].strip(), next((h for h in e["hints"] if h.strip() and " " not in h.strip(".") or len(h.split()) > 1), "")
        if name and names.count(e["label"]) == 1 and len(name) <= 60: found["named"].append((e, f'Click the {kind} "{name}".'))
        elif name and names.count(e["label"]) > 1 and (beside := row(e, s["elements"])): found["twin"].append((e, f'Click the {kind} "{name}" in the row of "{beside}".'))
        # The green button of the window has the same help in every app. Three of them say it all. "_NS:29" says nothing to anybody.
        elif "zoom the window" in hint and (zooms := zooms + 1) > 3 or "_" in hint: continue
        elif not name and hint and len(hint) <= 80: found["nameless"].append((e, f'Click the {kind} for: {hint}.'))
    rnd = random.Random(s["name"])
    # What is hard comes first, or every item would be a plain button.
    chosen = [(tag, *x) for tag, share in (("nameless", most // 2), ("twin", most // 3), ("named", most)) for x in rnd.sample(found[tag], min(share, len(found[tag])))][:most]
    seen = set()
    for i, (tag, e, ask) in enumerate(chosen):
        if ask in seen: continue
        seen.add(ask)
        items.append({"id": f"{s['name']}-{i + 1}", "screen": s["name"], "ask": ask, "frame": box(e), "tags": [tag]})
for path in sorted(p for p in folder.glob("*.json") if not p.stem.endswith("-blind") and scene(p.stem) in SIGNS):
    name, signs = path.stem, SIGNS[scene(path.stem)]
    s = json.loads(path.read_text())
    (folder / f"{name}-blind.json").write_text(json.dumps(blind(s), ensure_ascii=False, sort_keys=True))
    shutil.copy(folder / f"{name}.sent.jpg", folder / f"{name}-blind.sent.jpg")
    for i, (label, ask) in enumerate(signs.items()):
        there = [e for e in s["elements"] if e["label"] == label and e["role"] in CONTROL and box(e)]
        if ask and len(there) == 1: items.append({"id": f"{name}-blind-{i + 1}", "screen": f"{name}-blind", "ask": f"Click the button for: {ask}.", "frame": box(there[0]), "tags": ["sign"]})
        elif ask: print("not once:", name, label, len(there))
questions = pathlib.Path(__file__).with_name("questions.json")
if questions.exists():
    for q in json.loads(questions.read_text()):
        items += [{**q, "id": p.stem + q["id"].removeprefix(q["screen"]), "screen": p.stem} for p in sorted(folder.glob(q["screen"] + "*.json")) if p.stem == scene(p.stem) == q["screen"] or scene(p.stem) == q["screen"] and not p.stem.endswith("-blind")]
# A welcome page with one button is easy. Both kinds are counted apart, so that the easy ones hide nothing.
size = {p.stem: sum(bool(e["label"].strip()) for e in json.loads(p.read_text())["elements"]) for p in folder.glob("*.json")}
for i in items: i["tags"] = [i["tags"][0], "busy" if size[i["screen"].removesuffix("-blind")] >= 40 else "sparse"]
out.write_text(json.dumps(items, indent=1, ensure_ascii=False) + "\n")
print(len(items), "items,", {t: sum(t in i["tags"] for i in items) for t in ("named", "nameless", "twin", "sign", "question", "busy", "sparse")}, "screens:", {t: len({i["screen"].removesuffix("-blind") for i in items if t in i["tags"]}) for t in ("busy", "sparse")})
