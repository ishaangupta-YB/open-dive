#!/usr/bin/env python3
"""Checks plan/tasks.json: nothing left out, no two parallel tasks share files, no silent handoffs.

  scripts/plan-check.py            check everything
  scripts/plan-check.py P1-C       print one task's brief: scope, contracts, unread messages
"""
import json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TASKS = json.loads((ROOT / "plan/tasks.json").read_text())["tasks"]
BY_ID = {t["id"]: t for t in TASKS}


def requirement_text(note, prefix):
    """Requirement ID -> its line in the research notes, which define them."""
    pattern = re.compile(rf"^(?:\| |- \*\*)({prefix}-\d\d)\b(.*)")
    found = {}
    for line in (ROOT / "research/notes" / note).read_text().splitlines():
        if m := pattern.match(line):
            found.setdefault(m[1], line.strip("|- ").strip())
    return found


def board():
    """Messages as (number, sender, receiver, text, done)."""
    line = re.compile(r"^- \[( |x)\] #(\d+) (\S+) -> (\S+): (.*)")
    return [(int(m[2]), m[3], m[4], m[5], m[1] == "x")
            for m in map(line.match, (ROOT / "plan/BOARD.md").read_text().splitlines()) if m]


def problems():
    known = {"features": requirement_text("01-skydive-product-spec.md", "F"),
             "security": requirement_text("09-safety-privacy-legal.md", "S")}
    for kind, wanted in known.items():
        if not wanted:
            yield f"no {kind} requirements found in the notes; did their format change?"
        owned = [r for t in TASKS for r in t[kind]]
        yield from (f"{r} belongs to no task" for r in sorted(set(wanted) - set(owned)))
        yield from (f"{r} belongs to more than one task" for r in sorted({r for r in owned if owned.count(r) > 1}))
        yield from (f"{r} does not exist in the notes" for r in sorted(set(owned) - set(wanted)))

    for t in TASKS:
        for d in t["depends"]:
            if d not in BY_ID:
                yield f"{t['id']} depends on unknown {d}"
            elif t["status"] in ("doing", "review", "done") and BY_ID[d]["status"] != "done":
                yield f"{t['id']} is {t['status']} but {d} is not done"
        if t["status"] not in ("todo", "doing", "review", "done"):
            yield f"{t['id']} has unknown status {t['status']}"
        if t["status"] in ("review", "done") and not (ROOT / f"plan/handoffs/{t['id']}.md").exists():
            yield f"{t['id']} is {t['status']} without plan/handoffs/{t['id']}.md"
        if not t["accept"]:
            yield f"{t['id']} has no acceptance test"

    for i, a in enumerate(TASKS):
        for b in TASKS[i + 1:]:
            if a["phase"] == b["phase"]:
                yield from (f"{a['id']} and {b['id']} both own {x if len(x) > len(y) else y}"
                            for x in a["owns"] for y in b["owns"] if x.startswith(y) or y.startswith(x))

    numbers = [m[0] for m in board()]
    yield from (f"message #{n} is used twice" for n in sorted({n for n in numbers if numbers.count(n) > 1}))
    for n, _, to, _, done in board():
        if to != "all" and to not in BY_ID and to != "lead":
            yield f"message #{n} is addressed to unknown {to}"
        elif not done and to in BY_ID and BY_ID[to]["status"] == "done":
            yield f"{to} is done but never answered message #{n}"


def brief(task):
    text = {**requirement_text("01-skydive-product-spec.md", "F"), **requirement_text("09-safety-privacy-legal.md", "S")}
    print(f"# {task['id']} {task['title']}  [{task['status']}]\n\nYou own (edit nothing else):")
    print(*(f"  {p}" for p in task["owns"]), sep="\n")
    print("\nDone when:", *(f"  - {a}" for a in task["accept"]), sep="\n")
    if task.get("needs"):
        print("\nNeeds from the user:", *(f"  - {n}" for n in task["needs"]), sep="\n")
    print("\nRequirements:", *(f"  - {text[r]}" for r in task["features"] + task["security"]), sep="\n")
    print("\nRead first:", *(f"  plan/handoffs/{d}.md" for d in task["depends"]), "  plan/PROTOCOL.md", "  docs/adr/", sep="\n")
    unread = [m for m in board() if not m[4] and m[2] in (task["id"], "all")]
    print("\nUnread messages:", *([f"  #{n} from {s}: {x}" for n, s, _, x, _ in unread] or ["  none"]), sep="\n")


if len(sys.argv) > 1:
    if sys.argv[1] not in BY_ID:
        sys.exit(f"unknown task {sys.argv[1]}; known: {' '.join(BY_ID)}")
    brief(BY_ID[sys.argv[1]])
else:
    found = list(problems())
    print(*found, sep="\n") if found else print(
        f"plan ok: {len(TASKS)} tasks cover {sum(len(t['features']) for t in TASKS)} features and {sum(len(t['security']) for t in TASKS)} security requirements")
    sys.exit(bool(found))
