"""Whole step checks again, from saved photos, with a chosen model: right against the learner's labels, and the time
from photo to verdict (30 Dec 2026: speed overall, not one answer).

    python research/recognition/step_replay.py --model claude-opus-5-6 [--labels data/step_labels/step_labels.json]

The model is set for every model call of the step check (the board read, the second look, the LED side photo). The
learner's state before the step is not saved, so each check starts fresh (which half is top is worked out again).
"""
import argparse, json, pathlib, sys, time
ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "code"))
from validator import arduino, led_side  # noqa: E402

RUNS = ROOT / "research" / "recognition" / "runs" / "lab"


def photos_of(d):
    used = sorted(d.glob("used_*.jpg")) or sorted(d.glob("photo_*.jpg"))
    return [str(p) for p in used]


def right(label, r):
    if label.get("unclear") or not r:
        return None
    if label["kind"] == "pin":
        if not str(label.get("pin", "")).strip() or not any(ch.isalnum() for ch in label["pin"]) or label["pin"] == "and":
            return None
        return str(r.get("pin") or "").upper().lstrip("D") == str(label["pin"]).upper().lstrip("D")
    return str(r.get("column")) == str(label.get("column")) and str(r.get("half") or "")[:1] == str(label.get("half") or "")[:1]


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--labels", default=str(ROOT / "data" / "step_labels" / "step_labels.json"))
    a = ap.parse_args(argv)
    arduino.FIRST = arduino.SECOND = led_side.MODEL = a.model
    labels = json.loads(pathlib.Path(a.labels).read_text())
    rows, hits, total = [], 0, 0
    for cid, lab in labels.items():
        d = RUNS / cid
        side = [str(d / "side_1.jpg")] if (d / "side_1.jpg").exists() else None  # a list, as the app sends
        t = time.time()
        try:
            res = arduino.check(lab["lesson"], lab["step"], photos_of(d), side=side)
        except Exception as e:
            print(cid, "error", e); continue
        secs = time.time() - t
        got = res.get("readings") or {}
        marks = {k: right(v, got.get(k)) for k, v in lab["legs"].items()}
        # a part's two board legs in either order (a resistor goes either way round: 30 Dec, 35/39 read as 39/35)
        parts = {}
        for x in arduino.plan(lab["lesson"], lab["step"])["legs"]:
            if x["kind"] == "strip" and x["key"] in lab["legs"]:
                parts.setdefault(x.get("part"), []).append(x["key"])
        for keys in parts.values():
            if len(keys) == 2 and None not in (marks.get(keys[0]), marks.get(keys[1])):
                a_, b_ = keys
                swapped = right(lab["legs"][a_], got.get(b_)) and right(lab["legs"][b_], got.get(a_))
                if swapped:
                    marks[a_] = marks[b_] = True
        ok = [m for m in marks.values() if m is not None]
        hits += sum(ok); total += len(ok)
        rows.append({"id": cid, "step": lab["step"], "seconds": round(secs, 1), "right": sum(ok), "of": len(ok),
                     "cost_usd": res.get("cost_usd"), "marks": marks,
                     "read": {k: {f: (got.get(k) or {}).get(f) for f in ("column", "half", "pin", "sure", "why")} for k in lab["legs"]},
                     "label": lab["legs"]})
        print(f"{cid} {lab['step']:8} {secs:5.1f}s  {sum(ok)}/{len(ok)}  ${res.get('cost_usd') or 0:.3f}", flush=True)
    secs = sorted(r["seconds"] for r in rows)
    med = secs[len(secs) // 2] if secs else 0
    cost = sum(r["cost_usd"] or 0 for r in rows)
    print(f"{a.model}: {hits}/{total} parts right · median {med:.1f}s, slowest {secs[-1] if secs else 0:.1f}s per step · ${cost:.2f}")
    out = ROOT / "research" / "recognition" / "runs" / "step_replay"
    out.mkdir(parents=True, exist_ok=True)
    (out / f"{time.strftime('%Y%m%d-%H%M%S')}-{a.model.replace("claude-", "").replace("/", "_")}.json").write_text(json.dumps(rows, indent=1))


if __name__ == "__main__":
    main()
