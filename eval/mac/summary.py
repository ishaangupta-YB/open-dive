#!/usr/bin/env python3
"""What came of runs of OpenDiveMacGate: summary.py <log>. Runs are counted by condition ("=== name | …" before them) and task.
A void run counts for nothing and is named."""
import collections, re, statistics, sys

runs, now, void = collections.defaultdict(list), "-", collections.Counter()
claimed = collections.Counter()
for line in open(sys.argv[1], errors="replace"):
    if m := re.match(r"=== ([^|]+?) *\|", line): now = m[1]
    elif m := re.match(r"RUN (\S+) \d+: (passed|FAILED) in ([\d.]+) s, (\d+) steps", line):
        runs[now, m[1].split("-")[0]].append((m[2] == "passed", float(m[3]), int(m[4])))
    elif m := re.match(r"RUN (\S+) \d+: (VOID|FAILED, still)", line): void[now, m[1], m[2]] += 1
    elif "CLAIMED" in line: claimed[now] += 1


def wilson(k, n):
    p, z = k / n, 1.96
    middle, half = (p + z * z / 2 / n) / (1 + z * z / n), z * ((p * (1 - p) + z * z / 4 / n) / n) ** .5 / (1 + z * z / n)
    return f"{100 * (middle - half):.0f} to {100 * (middle + half):.0f}%"


print("| condition | task | passed | 95% interval | median time, passed | median steps |\n|---|---|---|---|---|---|")
total = collections.defaultdict(list)
for (c, t), rs in sorted(runs.items()):
    total[c] += rs
    good = [r for r in rs if r[0]]
    print(f"| {c} | {t} | {len(good)} of {len(rs)} | {wilson(len(good), len(rs))} | {statistics.median(r[1] for r in good) if good else 0:.1f} s | {statistics.median(r[2] for r in rs):.0f} |")
for c, rs in total.items():
    good = [r for r in rs if r[0]]
    print(f"| **{c}** | all | {len(good)} of {len(rs)} | {wilson(len(good), len(rs))} | {statistics.median(r[1] for r in good) if good else 0:.1f} s | {statistics.median(r[2] for r in rs):.0f} |")
print("\nSaid it was done over a wrong end:", dict(claimed) or "never", "\nVoid:", dict(void) or "none")
