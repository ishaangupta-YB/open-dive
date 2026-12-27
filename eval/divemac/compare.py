#!/usr/bin/env python3
"""Two or more ways of sending the same screens, held against the first: compare.py <items.json> <a.jsonl> <b.jsonl> …
The same items on both sides, so only those that came out differently count (exact sign test)."""
import collections, json, math, pathlib, statistics, sys

items = {i["id"]: i for i in json.loads(pathlib.Path(sys.argv[1]).read_text())}


def load(path):
    out = collections.defaultdict(dict)
    for line in pathlib.Path(path).read_text().splitlines():
        r = json.loads(line)
        if r["verdict"] != "broken" and r["id"] in items: out[r["id"]][r["run"]] = r
    return out


def sign(better, worse):
    n, k = better + worse, max(better, worse)
    return min(1, 2 * sum(math.comb(n, i) for i in range(k, n + 1)) / 2 ** n) if n else 1


first = None
print("| way | tag | right | share | better / worse than the first | p | median time | median input |\n|---|---|---|---|---|---|---|---|")
for path in sys.argv[2:]:
    runs = load(path); first = first or runs
    for tag in sorted({t for i in runs for t in items[i]["tags"]}) + ["all"]:
        ids = [i for i in runs if tag == "all" or tag in items[i]["tags"]]
        rs = [r for i in ids for r in runs[i].values()]
        pairs = [(runs[i][n]["verdict"] == "right", first[i][n]["verdict"] == "right") for i in ids for n in runs[i] if n in first.get(i, {})]
        better, worse = sum(a and not b for a, b in pairs), sum(b and not a for a, b in pairs)
        good = sum(r["verdict"] == "right" for r in rs)
        print(f"| {pathlib.Path(path).stem} | {tag} | {good} of {len(rs)} | {100 * good / max(1, len(rs)):.0f}% | {better} / {worse} of {len(pairs)} | {sign(better, worse):.2f} | "
              f"{statistics.median(r['seconds'] for r in rs):.1f} s | {statistics.median(r['input'] for r in rs):.0f} |")
