"""Small open detectors (Florence-2, OWLv2) find each jumper wire's connector on the board code straightened; code
picks the connector's pin end (the end away from where the wire leaves it) and reads its column. Scored against the
learner's clicked wire ends (data/wires/board/labels.json), the same 14 photos as wire_board_eval.py.

Three stages, two Python setups (code's geometry needs .venv-research; the detectors need torch, in pinpoint-vision):
    .venv-research/bin/python research/recognition/detector_eval.py flats       # straightened boards + column maps
    ~/.venvs/pinpoint-vision/bin/python research/recognition/detector_eval.py detect florence|owlv2
    .venv-research/bin/python research/recognition/detector_eval.py score florence|owlv2
Writes research/recognition/runs/detectors/ (the straightened boards stay in data/: learner photos).
"""
import json, pathlib, sys, time

ROOT = pathlib.Path(__file__).resolve().parents[2]
WORK = ROOT / "data" / "detectors"
RUNS = ROOT / "research" / "recognition" / "runs" / "detectors"
CELL = 36
ASK = "black plastic connector at the end of a jumper wire"


def flats():
    import glob, cv2
    sys.path.insert(0, str(ROOT / "code"))
    from validator import geometry as G, board as B
    WORK.mkdir(parents=True, exist_ok=True)
    lab = json.loads((ROOT / "data/wires/board/labels.json").read_text())
    meta = {}
    for n, l in sorted(lab.items()):
        if l.get("skip") or not any(e.get("half") in ("t", "b") for e in l["ends"]):
            continue
        ps = glob.glob(str(ROOT / f"data/wires/board/{n}.*"))
        if not ps:
            continue
        g = G.best_grid(B.load(ps[0]))
        if g is None:
            continue
        flat, info = G.flat_board(ps[0], cell=CELL, g=g)
        if flat is None:
            continue
        shift, _ = G.printed_shift(flat, info)
        cv2.imwrite(str(WORK / f"{n}.jpg"), flat)
        h, w = flat.shape[:2]
        # each pixel column's board column, for both halves, and which half each pixel row is in
        meta[n] = {"truth": [e["column"] for e in l["ends"] if e.get("half") in ("t", "b")],
                   "col": [[G.label(round(info["idx_of"](x)), k, shift) for x in range(w)] for k in (0, 1)],
                   "half": [info["half_of"](y) for y in range(h)]}
    (WORK / "meta.json").write_text(json.dumps(meta))
    print(len(meta), "boards")


def detect(which):
    import torch
    from PIL import Image
    meta = json.loads((WORK / "meta.json").read_text())
    dev = "mps" if torch.backends.mps.is_available() else "cpu"
    out = {}
    if which == "florence":
        from transformers import AutoProcessor, AutoModelForImageTextToText
        mid = "florence-community/Florence-2-large"
        proc = AutoProcessor.from_pretrained(mid)
        model = AutoModelForImageTextToText.from_pretrained(mid, torch_dtype=torch.float16).to(dev).eval()
        task = "<CAPTION_TO_PHRASE_GROUNDING>"
        for n in meta:
            im = Image.open(WORK / f"{n}.jpg").convert("RGB")
            t = time.time()
            inp = proc(text=task + ASK, images=im, return_tensors="pt").to(dev, torch.float16)
            ids = model.generate(**inp, max_new_tokens=256, num_beams=3)
            r = proc.post_process_generation(proc.batch_decode(ids, skip_special_tokens=False)[0], task=task, image_size=im.size)[task]
            out[n] = {"boxes": [[float(v) for v in b] for b in r.get("bboxes", [])], "seconds": round(time.time() - t, 2)}
            print(n, out[n], flush=True)
    else:
        from transformers import Owlv2Processor, Owlv2ForObjectDetection
        mid = "google/owlv2-base-patch16-ensemble"
        proc = Owlv2Processor.from_pretrained(mid)
        model = Owlv2ForObjectDetection.from_pretrained(mid).to(dev).eval()
        for n in meta:
            im = Image.open(WORK / f"{n}.jpg").convert("RGB")
            t = time.time()
            inp = proc(text=[[ASK, "black jumper wire connector"]], images=im, return_tensors="pt").to(dev)
            with torch.no_grad():
                o = model(**inp)
            side = max(im.size)  # OWLv2 pads to a square
            r = proc.post_process_grounded_object_detection(o, threshold=0.15, target_sizes=torch.tensor([[side, side]]))[0]
            boxes = [[float(v) for v in b] + [float(s)] for b, s in zip(r["boxes"].tolist(), r["scores"].tolist())]
            out[n] = {"boxes": boxes, "seconds": round(time.time() - t, 2)}
            print(n, len(boxes), "boxes", out[n]["seconds"], "s", flush=True)
    RUNS.mkdir(parents=True, exist_ok=True)
    (RUNS / f"{which}_boxes.json").write_text(json.dumps(out))


def pin_end(flat, box, half_rows, col):
    """The connector's pin end: the end away from where the coloured wire leaves the box. Returns its column."""
    import cv2, numpy as np
    x0, y0, x1, y1 = [int(round(v)) for v in box[:4]]
    h, w = flat.shape[:2]
    x0, x1, y0, y1 = max(0, x0), min(w - 1, x1), max(0, y0), min(h - 1, y1)
    hsv = cv2.cvtColor(flat, cv2.COLOR_BGR2HSV)
    wire = cv2.inRange(hsv, (0, 70, 50), (180, 255, 255)) > 0
    m = CELL // 2
    sides = {"left": wire[y0:y1, max(0, x0 - m):x0].sum(), "right": wire[y0:y1, x1:min(w, x1 + m)].sum(),
             "top": wire[max(0, y0 - m):y0, x0:x1].sum(), "bottom": wire[y1:min(h, y1 + m), x0:x1].sum()}
    leave = max(sides, key=sides.get)
    yc = (y0 + y1) // 2
    k = half_rows[yc] if half_rows[yc] is not None else 0
    if leave == "left":
        x = x1 - CELL // 2
    elif leave == "right":
        x = x0 + CELL // 2
    else:
        x = (x0 + x1) // 2
    return col[k][max(0, min(w - 1, x))], [col[k][max(0, min(w - 1, x0))], col[k][max(0, min(w - 1, x1))]]


def score(which):
    import cv2
    meta = json.loads((WORK / "meta.json").read_text())
    boxes = json.loads((RUNS / f"{which}_boxes.json").read_text())
    rows, hit_box, hit_end, n_ends, secs = [], 0, 0, 0, []
    for n, m in meta.items():
        flat = cv2.imread(str(WORK / f"{n}.jpg"))
        got = [pin_end(flat, b, m["half"], m["col"]) for b in boxes[n]["boxes"]]
        ends = [g[0] for g in got]
        spans = [g[1] for g in got]
        for t in m["truth"]:
            n_ends += 1
            inbox = any(min(s) <= t <= max(s) for s in spans)
            hit_box += inbox
            hit_end += t in ends
        secs.append(boxes[n]["seconds"])
        rows.append({"photo": n, "truth": m["truth"], "pin_ends": ends, "boxes": spans})
        print(n, "truth", m["truth"], "| pin ends", ends, "| boxes span", spans)
    print(f"{which}: wire ends inside a box {hit_box}/{n_ends}, pin end column right {hit_end}/{n_ends}, "
          f"{sum(secs) / len(secs):.1f} s a photo")
    (RUNS / f"{which}_score.json").write_text(json.dumps(rows, indent=1))


if __name__ == "__main__":
    a = sys.argv[1:]
    {"flats": lambda: flats(), "detect": lambda: detect(a[1]), "score": lambda: score(a[1])}[a[0]]()
