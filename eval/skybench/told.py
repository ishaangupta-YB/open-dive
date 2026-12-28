"""One line for a run: what the checker says, and what our own log knows."""
import glob, json, pathlib, sys
out = pathlib.Path(sys.argv[1])
found = [p for p in out.glob("*.json") if p.name not in ("record.json", "steps.json")]
r = json.loads(found[0].read_text()) if found else {}
o = json.loads((out / "record.json").read_text()) if (out / "record.json").exists() else {}
print(json.dumps({"run": out.name, "outcome": r.get("outcome"), "score": r.get("score"), "seconds": r.get("seconds"), "wrong": [k for k, ok in r.get("checks", {}).items() if not ok],
                  "turns": o.get("turns"), "actions": o.get("actions"), "would_ask": o.get("prompts"), "input": o.get("input"), "output": o.get("output"), "ending": (o.get("ending") or "")[:200]}))
