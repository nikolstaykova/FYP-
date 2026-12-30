"""Teach Florence-2 to point at the hole a wire's pin end is in (30 December 2026).

Untrained, Florence-2 finds every wire connector and every LED body, but its box is the whole connector (about three
columns wide), so the exact column was right only 11/21 (wires) and 31/43 (Arduino pins). Here it learns to put a
small box on the pin end's hole itself, in a close-up around the connector. At test time the untrained model finds
the connector; the trained one points inside a square close-up around it; code reads the column or pin name.

Data (made by detector_eval.py flats / pin_flats, git-ignored: learner photos):
  data/detectors/meta.json       21 straightened boards, the labelled column and the clicked point of each wire end
  data/detectors/pins/meta.json  43 straightened Arduinos, every pin opening, the labelled pin's opening
Split: every 4th photo (by name) is held out for testing, never trained on.
Each training photo gives many examples: square close-ups of different sizes and offsets around the target, light
and contrast changed, sometimes mirrored (the box mirrored with it).

    ~/.venvs/pinpoint-vision/bin/python research/recognition/florence_train.py train [--steps 1500] [--model base]
    ~/.venvs/pinpoint-vision/bin/python research/recognition/florence_train.py test
"""
import json
import pathlib
import random
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
WORK = ROOT / "data" / "detectors"
OUT = WORK / "florence_pin_end"           # the trained model (git-ignored, ~1 GB)
RUNS = ROOT / "research" / "recognition" / "runs" / "detectors"
TASK = "<CAPTION_TO_PHRASE_GROUNDING>"
PHRASE = "pin end"
MODELS = {"base": "florence-community/Florence-2-base", "large": "florence-community/Florence-2-large"}


def _hole_x(col_row, column, near_x):
    """The pixel x of a board column's middle on one half (the run of pixels labelled with that column)."""
    xs = [x for x, c in enumerate(col_row) if c == column]
    if not xs:
        return near_x
    runs, cur = [], [xs[0]]
    for x in xs[1:]:
        if x == cur[-1] + 1:
            cur.append(x)
        else:
            runs.append(cur)
            cur = [x]
    runs.append(cur)
    best = min(runs, key=lambda r: abs((r[0] + r[-1]) / 2 - near_x))
    return (best[0] + best[-1]) / 2


def hole_centres(col_row):
    """The pixel x of every hole column's middle on one half (each run of pixels with one column number)."""
    out, start = [], 0
    for x in range(1, len(col_row) + 1):
        if x == len(col_row) or col_row[x] != col_row[start]:
            out.append((start + x - 1) / 2)
            start = x
    return out


def snap(px, centres, unit):
    """Code's count after the model points: the nearest hole, and how sure (1 = on the hole's middle, 0 = exactly
    between two holes)."""
    c = min(centres, key=lambda v: abs(v - px))
    return c, max(0.0, 1 - 2 * abs(px - c) / unit)


SURE = 0.5  # sure when the point is within a quarter of a hole's spacing of a hole's middle


def samples():
    """(image path, target point, unit size in pixels, kind, name, truth) for every labelled end."""
    out = []
    w = json.loads((WORK / "meta.json").read_text())
    for n, m in w.items():
        for (x, y), t in zip(m["points"], m["truth"]):
            h = m["half"][min(len(m["half"]) - 1, int(y))]
            hx = _hole_x(m["col"][h or 0], t, x)  # the labelled column's hole, at the clicked row
            if abs(hx - x) > 1.5 * 36:
                # code's numbering disagrees with the learner's typed number by far more than a click can be off
                # (30 Dec: 4 photos with an end of the board outside the picture were numbered 10 off; the
                # learner's number was right): the click itself is the target
                hx = x
            out.append((WORK / f"{n}.jpg", (hx, y), 36, "wire", n, t))
    p = json.loads((WORK / "pins" / "meta.json").read_text())
    for n, m in p.items():
        for (x, y), t in zip(m["points"], [t for t in m["truth"] if len(m["pins"].get(t, [])) == 1]):
            pts = [v for vs in m["pins"].values() for v in vs]
            import math
            pitch = sorted(math.dist(pts[0], q) for q in pts)[1] if len(pts) > 2 else 40
            out.append((WORK / "pins" / f"{n}.jpg", (x, y), pitch, "pin", n, t))
    return out


def held_out(name):
    """Every 4th photo by its number (IMG_2640 -> 2640) is kept for testing; a name with no number by its hash."""
    import re, zlib
    m = re.search(r"(\d+)$", name)
    return (int(m.group(1)) if m else zlib.crc32(name.encode())) % 4 == 0


def crop_example(im, pt, unit, rng):
    """A square close-up 8-14 units wide with the target somewhere inside, light changed, maybe mirrored.
    Returns (crop, target box in crop pixels)."""
    from PIL import ImageEnhance, ImageOps
    side = unit * rng.uniform(8, 14)
    ox, oy = rng.uniform(0.2, 0.8) * side, rng.uniform(0.2, 0.8) * side
    x0, y0 = pt[0] - ox, pt[1] - oy
    c = im.crop((int(x0), int(y0), int(x0 + side), int(y0 + side)))
    tx, ty = pt[0] - int(x0), pt[1] - int(y0)
    c = ImageEnhance.Brightness(c).enhance(rng.uniform(0.7, 1.3))
    c = ImageEnhance.Contrast(c).enhance(rng.uniform(0.7, 1.3))
    if rng.random() < 0.5:
        c = ImageOps.mirror(c)
        tx = c.size[0] - tx
    r = unit * 0.3
    return c, (tx - r, ty - r, tx + r, ty + r)


def loc_text(box, size):
    """Florence-2's answer for a box: the phrase, then four location tokens (0-999 across and down the image)."""
    w, h = size
    q = [min(999, max(0, int(v / s * 1000))) for v, s in zip(box, (w, h, w, h))]
    return PHRASE + "".join(f"<loc_{v}>" for v in q)


def train(steps=1500, model_name="base", lr=2e-5, batch=2):
    import torch
    from PIL import Image
    from transformers import AutoProcessor, AutoModelForImageTextToText
    dev = "mps" if torch.backends.mps.is_available() else "cpu"
    mid = MODELS[model_name]
    proc = AutoProcessor.from_pretrained(mid)
    # full precision: the checkpoint loads as float16, where AdamW's eps (1e-8) rounds to 0 and the first update
    # makes every weight nan (30 Dec)
    model = AutoModelForImageTextToText.from_pretrained(mid, dtype=torch.float32).to(dev)
    model.train()
    # the Mac's GPU memory (17 GB shared) does not fit training the image encoder too: it stays as it is, the part
    # that writes the answer (with the image's projection) learns
    frozen = 0
    for name, prm in model.named_parameters():
        if "vision_tower" in name:
            prm.requires_grad = False
            frozen += prm.numel()
    print(f"image encoder fixed ({frozen / 1e6:.0f}M parameters), "
          f"{sum(p.numel() for p in model.parameters() if p.requires_grad) / 1e6:.0f}M learn", flush=True)
    data = [s for s in samples() if not held_out(s[4])]
    print(f"training on {len(data)} labelled ends ({sum(1 for s in data if s[3] == 'wire')} wire, "
          f"{sum(1 for s in data if s[3] == 'pin')} pin) from {len({s[4] for s in data})} photos; model {mid}", flush=True)
    images = {str(s[0]): Image.open(s[0]).convert("RGB") for s in data}
    opt = torch.optim.AdamW([p for p in model.parameters() if p.requires_grad], lr=lr)
    rng = random.Random(0)
    t0, avg = time.time(), None
    for step in range(1, steps + 1):
        crops, targets = [], []
        for _ in range(batch):
            path, pt, unit, *_ = rng.choice(data)
            c, box = crop_example(images[str(path)], pt, unit, rng)
            crops.append(c)
            targets.append(loc_text(box, c.size))
        inp = proc(text=[TASK + PHRASE] * batch, images=crops, return_tensors="pt", padding=True).to(dev)
        labels = proc.tokenizer(targets, return_tensors="pt", padding=True, return_token_type_ids=False).input_ids.to(dev)
        labels[labels == proc.tokenizer.pad_token_id] = -100
        loss = model(**inp, labels=labels).loss
        if not torch.isfinite(loss):
            print(f"step {step}: loss {loss.item()} (skipped)", flush=True)
            opt.zero_grad()
            continue
        loss.backward()
        torch.nn.utils.clip_grad_norm_([p for p in model.parameters() if p.requires_grad], 1.0)
        opt.step()
        opt.zero_grad()
        if step <= 5:
            print(f"step {step}: loss {loss.item():.3f}", flush=True)
        avg = loss.item() if avg is None else 0.95 * avg + 0.05 * loss.item()
        if step % 25 == 0:
            print(f"step {step}/{steps}  loss {avg:.3f}  {time.time() - t0:.0f} s", flush=True)
    OUT.mkdir(parents=True, exist_ok=True)
    model.save_pretrained(OUT)
    proc.save_pretrained(OUT)
    (OUT / "trained.json").write_text(json.dumps({"base": mid, "steps": steps, "lr": lr, "batch": batch,
                                                  "photos": sorted({s[4] for s in data})}))
    print("saved", OUT, flush=True)


def test():
    """On the held-out photos only: the untrained model finds the connector (its boxes from detector_eval.py),
    the trained one points at the pin end inside a square close-up around it, code reads the column or pin."""
    import math
    import torch
    from PIL import Image
    from transformers import AutoProcessor, AutoModelForImageTextToText
    dev = "mps" if torch.backends.mps.is_available() else "cpu"
    proc = AutoProcessor.from_pretrained(OUT)
    model = AutoModelForImageTextToText.from_pretrained(OUT).to(dev).eval()
    w = json.loads((WORK / "meta.json").read_text())
    p = json.loads((WORK / "pins" / "meta.json").read_text())
    boxes = {"wire": json.loads((RUNS / "florence_boxes.json").read_text()),
             "pin": json.loads((RUNS / "florence_pins_boxes.json").read_text())}
    res = {"wire": [0, 0], "pin": [0, 0]}
    rows = []
    for kind, meta, folder in (("wire", w, WORK), ("pin", p, WORK / "pins")):
        for n, m in meta.items():
            if not held_out(n):
                continue
            im = Image.open(folder / f"{n}.jpg").convert("RGB")
            if kind == "wire":
                unit = 36
            else:
                pts = [v for vs in m["pins"].values() for v in vs]
                unit = sorted(math.dist(pts[0], q) for q in pts)[1] if len(pts) > 2 else 40
            reads = []
            t = time.time()
            for b in boxes[kind][n]["boxes"]:
                if max(b[2] - b[0], b[3] - b[1]) > 5 * unit:  # a whole header strip
                    continue
                cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
                side = unit * 11
                x0, y0 = cx - side / 2, cy - side / 2
                c = im.crop((int(x0), int(y0), int(x0 + side), int(y0 + side)))
                inp = proc(text=TASK + PHRASE, images=c, return_tensors="pt").to(dev)
                with torch.no_grad():
                    ids = model.generate(**inp, max_new_tokens=32, num_beams=3)
                r = proc.post_process_generation(proc.batch_decode(ids, skip_special_tokens=False)[0], task=TASK,
                                                 image_size=c.size)[TASK]
                if not r.get("bboxes"):
                    continue
                bx = r["bboxes"][0]
                px, py = int(x0) + (bx[0] + bx[2]) / 2, int(y0) + (bx[1] + bx[3]) / 2
                if kind == "wire":
                    h = m["half"][max(0, min(len(m["half"]) - 1, int(py)))]
                    sx, sure = snap(px, hole_centres(m["col"][h or 0]), unit)
                    reads.append((sx, py, sure))  # scored by the hole pointed at (code's numbering can be 10 off)
                else:
                    names = [(k, v) for k, vs in m["pins"].items() for v in vs]
                    reads.append(min(names, key=lambda kv: math.dist(kv[1], (px, py)))[0])
            secs = time.time() - t
            targets = {s[5]: s[1] for s in samples() if s[4] == n}
            for truth in m["truth"]:
                res[kind][1] += 1
                if kind == "wire":
                    tx, ty = targets.get(truth, (None, None))
                    near = [r for r in reads if abs(r[1] - ty) < 3 * unit] if tx is not None else []
                    best = min(near, key=lambda r: abs(r[0] - tx)) if near else None
                    ok = best is not None and abs(best[0] - tx) < 0.5 * unit
                    sure = best[2] if best else 0
                    off = round((best[0] - tx) / unit) if best else None
                    print(kind, n, "truth", truth, f"| off {off} columns, sure {sure:.2f}", "ok" if ok else "BAD", flush=True)
                    res[kind][0] += ok
                    rows.append({"kind": kind, "photo": n, "truth": truth, "off": off, "sure": round(sure, 2), "right": ok})
                    continue
                ok = str(truth).upper().lstrip("D~") in [str(x).upper().lstrip("D~") for x in reads]
                res[kind][0] += ok
                rows.append({"kind": kind, "photo": n, "truth": truth, "read": reads, "right": ok, "seconds": round(secs, 2)})
                print(kind, n, "truth", truth, "| read", reads, "ok" if ok else "BAD", f"{secs:.1f} s", flush=True)
    for k, (a, b) in res.items():
        print(f"{k}: {a}/{b} right on photos it never saw")
    w_rows = [r for r in rows if r["kind"] == "wire" and r["off"] is not None]
    for name, sel in (("sure", [r for r in w_rows if r["sure"] >= SURE]), ("unsure", [r for r in w_rows if r["sure"] < SURE])):
        print(f"wire, {name} (code's count: within a quarter hole of a hole's middle = sure): "
              f"{sum(r['right'] for r in sel)}/{len(sel)} right")
    RUNS.mkdir(parents=True, exist_ok=True)
    (RUNS / "florence_trained_test.json").write_text(json.dumps(rows, indent=1))


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[0] == "train":
        steps = int(a[a.index("--steps") + 1]) if "--steps" in a else 1500
        name = a[a.index("--model") + 1] if "--model" in a else "base"
        train(steps, name)
    else:
        test()
