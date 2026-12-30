"""Every saved real-step replay, scored again against today's labels with one rule, so every model is judged alike
(30 December 2026).

Only runs made after the 30 December fixes count: the side photo passed in as the app does, the instructions no
longer suggesting the lesson's column, and the column numbering fix. The rule:
- a part is right when the model's reading is the labelled place (a pin's name, or a column and half);
- a part's two board legs count in either order (a resistor goes either way round);
- a label the learner marked "can't tell", or one that names no place ("and"), is not scored;
- an "unsure" answer is not right (the learner would be asked).

    .venv-research/bin/python research/recognition/fair_rescore.py [--after 20261230-2140]
"""
import json
import pathlib
import sys
from collections import defaultdict

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "code"))
sys.path.insert(0, str(ROOT / "research/recognition"))
from step_replay import right  # noqa: E402  (the same test the replay uses)
from validator import arduino  # noqa: E402

RUNS = ROOT / "research/recognition/runs/step_replay"
LABELS = ROOT / "data/step_labels/step_labels.json"


def score(rows, labels):
    hits = total = 0
    secs = []
    for r in rows:
        lab = labels[r["id"]]
        got = r.get("read") or {}
        marks = {k: right(v, got.get(k)) for k, v in lab["legs"].items()}
        parts = defaultdict(list)
        for x in arduino.plan(lab["lesson"], lab["step"])["legs"]:
            if x["kind"] == "strip" and x["key"] in lab["legs"]:
                parts[x.get("part")].append(x["key"])
        for keys in parts.values():
            if len(keys) == 2 and None not in (marks.get(keys[0]), marks.get(keys[1])):
                a, b = keys
                if right(lab["legs"][a], got.get(b)) and right(lab["legs"][b], got.get(a)):
                    marks[a] = marks[b] = True
        ok = [m for m in marks.values() if m is not None]
        hits += sum(ok)
        total += len(ok)
        secs.append(r["seconds"])
    return hits, total, sum(secs) / len(secs), max(secs)


def main(argv=None):
    a = sys.argv[1:] if argv is None else argv
    after = a[a.index("--after") + 1] if "--after" in a else "20261230-2140"
    labels = json.loads(LABELS.read_text())
    by_model = defaultdict(list)
    for f in sorted(RUNS.glob("*.json")):
        stamp = f.name[:13]
        if stamp < after:
            continue
        rows = json.loads(f.read_text())
        if len(rows) < 10 or any("read" not in r for r in rows):  # an interrupted run, or one from before reads were saved
            continue
        by_model[f.name[16:-5]].append((stamp, score(rows, labels)))
    out = {}
    for model, runs in sorted(by_model.items()):
        runs = runs[-3:]
        print(f"{model}: " + " · ".join(f"{h}/{t}" for _, (h, t, _, _) in runs) +
              f"  | average wait {sum(r[2] for _, r in runs) / len(runs):.1f} s, slowest {max(r[3] for _, r in runs):.0f} s")
        out[model] = [{"stamp": s, "right": h, "of": t, "avg_s": round(avg, 1), "max_s": round(mx, 1)} for s, (h, t, avg, mx) in runs]
    (ROOT / "research/recognition/runs/fair_rescore.json").write_text(json.dumps(out, indent=1))


if __name__ == "__main__":
    main()
