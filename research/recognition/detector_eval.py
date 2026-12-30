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
ASKS = {"leds": "small round coloured plastic light bulb"}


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
        ih, iw = info["img"].shape[:2]
        pts = [G.to_flat(info, e["x"] * iw, e["y"] * ih) for e in l["ends"] if e.get("half") in ("t", "b")]
        meta[n] = {"truth": [e["column"] for e in l["ends"] if e.get("half") in ("t", "b")], "points": pts,
                   "col": [[G.label(round(info["idx_of"](x)), k, shift) for x in range(w)] for k in (0, 1)],
                   "half": [info["half_of"](y) for y in range(h)]}
    (WORK / "meta.json").write_text(json.dumps(meta))
    print(len(meta), "boards")


def pin_flats():
    """The Arduino pin photos: each straightened onto its reference by code, with every pin opening's position."""
    import glob
    sys.path.insert(0, str(ROOT / "code"))
    from validator import uno_overlay
    out = WORK / "pins"
    out.mkdir(parents=True, exist_ok=True)
    lab = json.loads((ROOT / "data/arduino_pins/board/labels.json").read_text())
    meta = {}
    for n, l in sorted(lab.items()):
        if l.get("skip"):
            continue
        ov = uno_overlay.analyse(str(ROOT / f"data/arduino_pins/board/{n}.jpg"))
        if not ov:
            continue
        (out / f"{n}.jpg").write_bytes(ov["flat"])
        truth = [e["pin"] for e in l["ends"] if e.get("pin")]
        # the target: the labelled pin's opening (a name with one opening only: GND has several, which one is unknown)
        pts = [ov["pins"][t][0] for t in truth if len(ov["pins"].get(t, [])) == 1]
        meta[n] = {"truth": truth, "pins": ov["pins"], "points": pts}
    (out / "meta.json").write_text(json.dumps(meta))
    print(len(meta), "Arduinos straightened of", len([1 for v in lab.values() if not v.get("skip")]))


def led_flats():
    """The LED pairs' photos from above, straightened by code, with each pixel column's board column."""
    import cv2
    sys.path.insert(0, str(ROOT / "code"))
    from validator import geometry as G, board as B
    D = ROOT / "data/leds/pairs"
    out = WORK / "leds"
    out.mkdir(parents=True, exist_ok=True)
    meta = {}
    for v in json.loads((D / "labels.json").read_text()).values():
        if v.get("not_pair") or not v.get("long"):
            continue
        n = v["top"]
        p = str(D / "jpg" / f"{n}.jpg")
        g = G.best_grid(B.load(p))
        if g is None:
            continue
        flat, info = G.flat_board(p, cell=CELL, g=g)
        if flat is None:
            continue
        shift, _ = G.printed_shift(flat, info)
        cv2.imwrite(str(out / f"{n}.jpg"), flat)
        h, w = flat.shape[:2]
        meta[n] = {"truth": sorted([v["long"], v["short"]]),
                   "col": [[G.label(round(info["idx_of"](x)), k, shift) for x in range(w)] for k in (0, 1)],
                   "half": [info["half_of"](y) for y in range(h)]}
    (out / "meta.json").write_text(json.dumps(meta))
    print(len(meta), "LED boards")


def score_leds(which):
    base = WORK / "leds"
    meta = json.loads((base / "meta.json").read_text())
    boxes = json.loads((RUNS / f"{which}_leds_boxes.json").read_text())
    inside = exact = 0
    for n, m in meta.items():
        spans = []
        for b in boxes[n]["boxes"]:
            x0, y0, x1, y1 = [int(round(v)) for v in b[:4]]
            yc = min(len(m["half"]) - 1, max(0, (y0 + y1) // 2))
            k = m["half"][yc] if m["half"][yc] is not None else 0
            w = len(m["col"][0])
            c = sorted([m["col"][k][max(0, min(w - 1, x0 + CELL // 3))], m["col"][k][max(0, min(w - 1, x1 - CELL // 3))]])
            spans.append(c)
        t = m["truth"]
        ins = any(s[0] <= t[0] and t[1] <= s[1] for s in spans)
        ex = t in spans
        inside += ins
        exact += ex
        print(n, "legs", t, "| box columns", spans)
    print(f"{which} LEDs: both legs inside the box {inside}/{len(meta)}, box edges = the legs {exact}/{len(meta)}")


def detect(which, sub=""):
    import torch
    from PIL import Image
    base = WORK / sub if sub else WORK
    meta = json.loads((base / "meta.json").read_text())
    dev = "mps" if torch.backends.mps.is_available() else "cpu"
    out = {}
    if which == "florence":
        from transformers import AutoProcessor, AutoModelForImageTextToText
        mid = "florence-community/Florence-2-large"
        proc = AutoProcessor.from_pretrained(mid)
        model = AutoModelForImageTextToText.from_pretrained(mid, torch_dtype=torch.float16).to(dev).eval()
        task = "<CAPTION_TO_PHRASE_GROUNDING>"
        for n in meta:
            full = Image.open(base / f"{n}.jpg").convert("RGB")
            t = time.time()
            # on an Arduino only the strips along its pin headers (code knows where they are): the power socket and
            # the chip are black plastic too (30 Dec: the socket was taken for the wire's connector)
            crops = [(0, 0, full.size[0], full.size[1])]
            if meta[n].get("pins"):
                ys = sorted(y for vs in meta[n]["pins"].values() for _, y in vs)
                rows = [[ys[0]]]
                for y in ys[1:]:
                    (rows[-1] if y - rows[-1][-1] < 60 else rows.append([y]) or rows[-1]).append(y)
                xs = [x for vs in meta[n]["pins"].values() for x, _ in vs]
                crops = [(max(0, min(xs) - 80), max(0, min(r) - 130), min(full.size[0], max(xs) + 80),
                          min(full.size[1], max(r) + 130)) for r in rows]
            boxes = []
            for cx0, cy0, cx1, cy1 in crops:
                im = full.crop((int(cx0), int(cy0), int(cx1), int(cy1)))
                inp = proc(text=task + ASKS.get(sub, ASK), images=im, return_tensors="pt").to(dev, torch.float16)
                ids = model.generate(**inp, max_new_tokens=256, num_beams=3)
                r = proc.post_process_generation(proc.batch_decode(ids, skip_special_tokens=False)[0], task=task, image_size=im.size)[task]
                boxes += [[b[0] + cx0, b[1] + cy0, b[2] + cx0, b[3] + cy0] for b in r.get("bboxes", [])]
            out[n] = {"boxes": boxes, "seconds": round(time.time() - t, 2)}
            print(n, out[n], flush=True)
    else:
        from transformers import Owlv2Processor, Owlv2ForObjectDetection
        mid = "google/owlv2-base-patch16-ensemble"
        proc = Owlv2Processor.from_pretrained(mid)
        model = Owlv2ForObjectDetection.from_pretrained(mid).to(dev).eval()
        for n in meta:
            im = Image.open(base / f"{n}.jpg").convert("RGB")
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
    (RUNS / f"{which}{'_' + sub if sub else ''}_boxes.json").write_text(json.dumps(out))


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


def score_pins(which):
    """Each connector's pin end (away from the wire) -> the nearest pin opening's name."""
    import cv2, numpy as np
    base = WORK / "pins"
    meta = json.loads((base / "meta.json").read_text())
    boxes = json.loads((RUNS / f"{which}_pins_boxes.json").read_text())
    right = total = 0
    for n, m in meta.items():
        flat = cv2.imread(str(base / f"{n}.jpg"))
        hsv = cv2.cvtColor(flat, cv2.COLOR_BGR2HSV)
        wire = cv2.inRange(hsv, (0, 70, 50), (180, 255, 255)) > 0
        names = [(k, np.array(v)) for k, vs in m["pins"].items() for v in vs]
        got = []
        pts = np.array([v for _, v in names]) if names else np.zeros((0, 2))
        pitch = np.median([np.sort(np.linalg.norm(pts - q, axis=1))[1] for q in pts]) if len(pts) > 2 else 40
        for b in boxes[n]["boxes"]:
            x0, y0, x1, y1 = [int(round(v)) for v in b[:4]]
            if max(x1 - x0, y1 - y0) > 5 * pitch:  # a whole header strip, not a wire's connector
                continue
            h, w = flat.shape[:2]
            x0, x1, y0, y1 = max(0, x0), min(w - 1, x1), max(0, y0), min(h - 1, y1)
            e = 12
            sides = {"left": wire[y0:y1, max(0, x0 - e):x0].sum(), "right": wire[y0:y1, x1:min(w, x1 + e)].sum(),
                     "top": wire[max(0, y0 - e):y0, x0:x1].sum(), "bottom": wire[y1:min(h, y1 + e), x0:x1].sum()}
            leave = max(sides, key=sides.get)
            pt = {"left": (x1, (y0 + y1) / 2), "right": (x0, (y0 + y1) / 2), "top": ((x0 + x1) / 2, y1),
                  "bottom": ((x0 + x1) / 2, y0)}[leave]
            if names:
                got.append(min(names, key=lambda kv: np.linalg.norm(kv[1] - np.array(pt)))[0])
        for t in m["truth"]:
            total += 1
            right += t.upper().lstrip("D~") in [g.upper().lstrip("D~") for g in got]
        print(n, "truth", m["truth"], "| read", got)
    print(f"{which} pins: {right}/{total}")


if __name__ == "__main__" and sys.argv[1:2] not in (["led_pairs"], ["resistor_flats"]):
    a = sys.argv[1:]
    {"flats": lambda: flats(), "pin_flats": lambda: pin_flats(), "detect": lambda: detect(*a[1:3]),
     "score": lambda: score(a[1]), "score_pins": lambda: score_pins(a[1]), "led_flats": lambda: led_flats(),
     "score_leds": lambda: score_leds(a[1])}[a[0]]()


def led_pairs():
    """The LED pairs, both photos straightened onto the board by code (led_side._straight, as the step check), with
    each pixel column's board column and both legs' holes (the labelled columns, at the labelled row)."""
    import cv2
    sys.path.insert(0, str(ROOT / "code"))
    from validator import led_side, geometry as G
    D = ROOT / "data/leds/pairs"
    out = WORK / "led_pairs"
    out.mkdir(parents=True, exist_ok=True)
    meta = {}
    for key, v in json.loads((D / "labels.json").read_text()).items():
        if v.get("not_pair") or not v.get("long"):
            continue
        entry = {"truth": sorted([v["long"], v["short"]]), "views": {}}
        for view in ("top", "side"):
            flat, info, shift = led_side._straight(D / "jpg" / f"{v[view]}.jpg")
            if flat is None:
                continue
            h, w = flat.shape[:2]
            col = [[G.label(round(info["idx_of"](x)), k, shift) for x in range(w)] for k in (0, 1)]
            half = [info["half_of"](y) for y in range(h)]
            # the labelled half: which k holds it (geometry's upper half is "top" unless the board was turned)
            k = 0 if v.get("half", "t") == "t" else 1
            a, b = sorted(info["yr"][k])
            rows = "abcde" if k == 0 else "fghij"
            r = rows.find(str(v.get("row", "c")).lower())
            y = a + (b - a) * (r if r >= 0 else 2) / 4
            pts = []
            for c in entry["truth"]:
                xs = [x for x, cc in enumerate(col[k]) if cc == c]
                if xs:
                    pts.append(((min(xs) + max(xs)) / 2, y))
            cv2.imwrite(str(out / f"{key}_{view}.jpg"), flat)
            entry["views"][view] = {"col": col, "half": half, "points": pts, "k": k}
        meta[key] = entry
    (out / "meta.json").write_text(json.dumps(meta))
    print(len(meta), "pairs;", sum(len(e["views"]) for e in meta.values()), "photos straightened")


def resistor_flats():
    """Step photos that placed a resistor on the board, straightened by code, with what the step check read for its
    legs (a guide, not the truth: only the learner's labels are)."""
    import glob, cv2
    sys.path.insert(0, str(ROOT / "code"))
    from validator import geometry as G
    out = WORK / "resistors"
    out.mkdir(parents=True, exist_ok=True)
    labels = json.loads((ROOT / "data/step_labels/step_labels.json").read_text())
    meta = {}
    for f in sorted(glob.glob(str(ROOT / "research/recognition/runs/lab/step-*/result.json"))):
        d = pathlib.Path(f).parent
        r = json.loads(pathlib.Path(f).read_text())
        legs = [l for l in r.get("legs", []) if "resistor's" in (l.get("who") or "").lower() and l.get("kind") == "strip"]
        if len(legs) != 2:
            continue
        ph = d / "used_1.jpg" if (d / "used_1.jpg").exists() else d / "photo_1.jpg"
        flat, info = G.flat_board(str(ph))
        if flat is None:
            continue
        shift, _ = G.printed_shift(flat, info)
        h, w = flat.shape[:2]
        read = [(r.get("readings") or {}).get(l["key"], {}) for l in legs]
        lab = labels.get(d.name, {}).get("legs", {})
        meta[d.name] = {"read": sorted(int(x.get("column") or 0) for x in read),
                        "label": sorted(int(lab[l["key"]]["column"]) for l in legs if l["key"] in lab) or None,
                        "col": [[G.label(round(info["idx_of"](x)), k, shift) for x in range(w)] for k in (0, 1)],
                        "half": [info["half_of"](y) for y in range(h)]}
        cv2.imwrite(str(out / f"{d.name}.jpg"), flat)
    (out / "meta.json").write_text(json.dumps(meta))
    print(len(meta), "resistor step photos straightened")


if __name__ == "__main__" and sys.argv[1:2] == ["led_pairs"]:
    led_pairs()
if __name__ == "__main__" and sys.argv[1:2] == ["resistor_flats"]:
    resistor_flats()
