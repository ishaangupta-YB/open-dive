#!/usr/bin/env python3
"""What a draft sent while somebody still speaks could save at best: early.py <runs of the bench with PARTIALS=1>

A draft can be used only if its words are those of the whole sentence. So the most it can save is the time from the first moment at which
all the words were there until the last word was confirmed. It would have to be sent then, without knowing that nothing follows."""
import json, statistics, sys

runs = [json.loads(l) for l in open(sys.argv[1])]
def words(t): return "".join(c.lower() if c.isalnum() else " " for c in t.replace("'", "").replace("’", "")).split()
gains, waits, sent, wrong = [], [], 0, 0
STILL = 300  # ms without a new word, before a draft goes out
for r in runs:
    parts, end = r["partials"], r["endMs"] + r["lastMs"]
    if not words(r["heard"]): continue
    first = next(p["ms"] for p in parts if words(p["text"]) == words(r["heard"]))
    gains.append(max(0, end - first)); waits.append(r["lastMs"])
    # The rule: whenever the words have stood for a while and are more than two.
    seen, useful = 0, None
    for a, b in zip(parts, parts[1:] + [{"ms": end, "text": ""}]):
        if len(words(a["text"])) > 2 and b["ms"] - a["ms"] >= STILL and a["ms"] + STILL < end:
            seen += 1
            if words(a["text"]) == words(r["heard"]) and useful is None: useful = end - a["ms"] - STILL
    sent += seen; wrong += seen - (useful is not None)
    r["useful"] = useful
q = lambda v, p: sorted(v)[min(len(v) - 1, int(len(v) * p))]
useful = [r["useful"] for r in runs if r.get("useful") is not None]
print(f"{len(gains)} sentences. All words there before the end was confirmed: median {statistics.median(gains):.0f} ms, p90 {q(gains, .9):.0f} ms. The last word itself takes {statistics.median(waits):.0f} ms, p95 {q(waits, .95):.0f}.")
print(f"Drafts after {STILL} ms of standing words: {sent} sent, {len(useful)} usable, {wrong} thrown away; the usable ones came {statistics.median(useful) if useful else 0:.0f} ms earlier (median).")
