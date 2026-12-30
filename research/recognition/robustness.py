"""Does the wire reader survive bad photos? (30 December 2026)

Every labelled board-wire photo, changed in several ways (rotated, tilted, zoomed in, made small, warm / cold / dark /
bright light, washed-out colours, blurry, heavily compressed, and a photo of a photo on a screen). Each variant goes
through the whole pipeline: code straightens the board and numbers it, untrained Florence-2 finds the connector,
trained Florence-2 points at the pin end, code snaps the point to a hole and says how sure it is.

    1. .venv-research/bin/python research/recognition/robustness.py make     (variants, straightened, targets)
    2. ~/.venvs/pinpoint-vision/bin/python research/recognition/robustness.py read
    3. .venv-research/bin/python research/recognition/robustness.py report

Scored two ways:
- **straightened and numbered**: code found the board and its number at the click matches the typed column (within
  one column; either half's number, since the board reads the same both ways round);
- **pointed at the right hole**: the trained model's point, snapped by code, is the typed column's hole.

Photos the model trained on and photos it never saw (florence_train.held_out) are reported separately. Variants stay in
data/ (git-ignored: learner photos).
"""
import json
import math
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "data/wires/board"
WORK = ROOT / "data/detectors/robust"
RUNS = ROOT / "research/recognition/runs/detectors"
CELL = 36
VARIANTS = ["original", "rotate_90", "rotate_180", "tilt_+8", "tilt_-8", "zoom_in", "small", "warm", "cold", "dark",
            "bright", "washed_out", "blurry", "compressed", "photo_of_photo"]


def change(img, name, rng):
    """img: BGR photo. Returns (changed photo, function mapping a point (x, y) of the photo to the changed photo)."""
    import cv2
    import numpy as np
    h, w = img.shape[:2]
    same = lambda p: p  # noqa: E731
    if name == "original":
        return img, same
    if name in ("rotate_90", "rotate_180"):
        if name == "rotate_90":
            return cv2.rotate(img, cv2.ROTATE_90_CLOCKWISE), lambda p: (h - 1 - p[1], p[0])
        return cv2.rotate(img, cv2.ROTATE_180), lambda p: (w - 1 - p[0], h - 1 - p[1])
    if name.startswith("tilt"):
        a = float(name.split("_")[1])
        M = cv2.getRotationMatrix2D((w / 2, h / 2), a, 1.0)
        out = cv2.warpAffine(img, M, (w, h), borderMode=cv2.BORDER_REPLICATE)
        return out, lambda p: tuple(M @ np.array([p[0], p[1], 1.0]))
    if name == "zoom_in":
        x0, y0 = int(w * 0.15), int(h * 0.15)
        return img[y0:h - y0, x0:w - x0].copy(), lambda p: (p[0] - x0, p[1] - y0)
    if name == "small":
        s = 0.4
        return cv2.resize(img, None, fx=s, fy=s, interpolation=cv2.INTER_AREA), lambda p: (p[0] * s, p[1] * s)
    if name in ("warm", "cold"):
        out = img.astype(np.float32)
        g = (1.25, 1.0, 0.78) if name == "warm" else (0.8, 1.0, 1.25)  # BGR: warm = less blue, more red
        out = np.clip(out * np.array([g[2], g[1], g[0]], np.float32), 0, 255).astype(np.uint8)
        return out, same
    if name in ("dark", "bright"):
        a = 0.45 if name == "dark" else 1.5
        return np.clip(img.astype(np.float32) * a + (0 if name == "dark" else 20), 0, 255).astype(np.uint8), same
    if name == "washed_out":
        hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV).astype(np.float32)
        hsv[..., 1] *= 0.35
        return cv2.cvtColor(np.clip(hsv, 0, 255).astype(np.uint8), cv2.COLOR_HSV2BGR), same
    if name == "blurry":
        k = max(3, int(min(w, h) / 250) | 1)
        return cv2.GaussianBlur(img, (k, k), 0), same
    if name == "compressed":
        ok, buf = cv2.imencode(".jpg", img, [cv2.IMWRITE_JPEG_QUALITY, 12])
        return cv2.imdecode(buf, cv2.IMREAD_COLOR), same
    if name == "photo_of_photo":
        # a screen photographed at an angle: perspective, a little blur, less contrast, a fine screen pattern, a glare
        d = 0.06
        src = np.float32([[0, 0], [w, 0], [w, h], [0, h]])
        dst = np.float32([[w * d, h * d * 0.5], [w * (1 - d * 0.4), 0], [w, h], [w * d * 0.3, h * (1 - d)]])
        P = cv2.getPerspectiveTransform(src, dst)
        out = cv2.warpPerspective(img, P, (w, h), borderMode=cv2.BORDER_CONSTANT, borderValue=(20, 20, 20))
        out = cv2.GaussianBlur(out, (3, 3), 0).astype(np.float32)
        out = out * 0.75 + 40
        yy, xx = np.mgrid[0:h, 0:w]
        out += (np.sin(xx * 0.9) * np.sin(yy * 0.9) * 6)[..., None]
        glare = np.exp(-(((xx - w * 0.7) / (w * 0.25)) ** 2 + ((yy - h * 0.3) / (h * 0.25)) ** 2)) * 45
        out = np.clip(out + glare[..., None], 0, 255).astype(np.uint8)

        def mp(p):
            q = P @ np.array([p[0], p[1], 1.0])
            return (q[0] / q[2], q[1] / q[2])
        return out, mp
    raise ValueError(name)


def make():
    import cv2
    import random
    sys.path.insert(0, str(ROOT / "code"))
    sys.path.insert(0, str(ROOT / "research/recognition"))
    from validator import geometry as G, board as B
    import florence_train as F
    WORK.mkdir(parents=True, exist_ok=True)
    lab = json.loads((SRC / "labels.json").read_text())
    mfile = WORK / "meta.json"
    meta, rng = (json.loads(mfile.read_text()) if mfile.exists() else {}), random.Random(0)
    started = WORK / "started.txt"  # a photo that crashed the process (not an exception) is skipped next time
    crashed = set(started.read_text().split()) if started.exists() else set()
    for n, l in sorted(lab.items()):
        if all(f"{n}__{v}" in meta for v in VARIANTS) or (n in crashed and not any(k.startswith(n + "__") for k in meta)):
            continue
        started.write_text(" ".join(sorted(crashed | {n})))
        ends = [e for e in l.get("ends", []) if e.get("half") in ("t", "b")]
        if l.get("skip") or not ends or not (SRC / f"{n}.jpg").exists():
            continue
        img = B.load(str(SRC / f"{n}.jpg"))
        ih, iw = img.shape[:2]
        for v in VARIANTS:
            if f"{n}__{v}" in meta:
                continue
            try:
                out, mp = change(img, v, rng)
            except Exception as ex:
                print(n, v, "could not change:", ex, flush=True)
                continue
            key = f"{n}__{v}"
            path = WORK / f"{key}_photo.jpg"
            cv2.imwrite(str(path), out)
            row = {"photo": n, "variant": v, "seen": not F.held_out(n), "straightened": False}
            try:
                g = G.best_grid(B.load(str(path)))
                flat, info = (G.flat_board(str(path), cell=CELL, g=g) if g is not None else (None, None))
            except Exception:
                flat, info = None, None
            if flat is None:
                meta[key] = row
                continue
            shift, _ = G.printed_shift(flat, info)
            fh, fw = flat.shape[:2]
            col = [[G.label(round(info["idx_of"](x)), k, shift) for x in range(fw)] for k in (0, 1)]
            half = [info["half_of"](y) for y in range(fh)]
            e = ends[0]
            px, py = mp((e["x"] * iw, e["y"] * ih))
            oh, ow = out.shape[:2]
            if not (0 <= px < ow and 0 <= py < oh):  # zoomed in past the wire
                meta[key] = {**row, "straightened": True, "click_outside": True}
                continue
            gh, gw = info["img"].shape[:2]  # geometry works on its own (smaller) copy of the photo
            fx, fy = G.to_flat(info, px / ow * gw, py / oh * gh)
            if not (0 <= fx < fw and 0 <= fy < fh):
                meta[key] = {**row, "straightened": True, "click_outside": True}
                continue
            truth = e["column"]
            k = half[int(fy)]
            nums = {col[0][int(fx)], col[1][int(fx)]}
            numbered = any(abs(c - truth) <= 1 for c in nums)
            # the target hole: the typed column's hole near the click on its half, else the click
            hk = k if k is not None else 0
            xs = [x for x, c in enumerate(col[hk]) if c == truth]
            tx = fx
            if xs:
                runs, cur = [], [xs[0]]
                for x in xs[1:]:
                    if x == cur[-1] + 1:
                        cur.append(x)
                    else:
                        runs.append(cur)
                        cur = [x]
                runs.append(cur)
                c = min(((r[0] + r[-1]) / 2 for r in runs), key=lambda v2: abs(v2 - fx))
                if abs(c - fx) <= 1.5 * CELL:
                    tx = c
            cv2.imwrite(str(WORK / f"{key}.jpg"), flat)
            meta[key] = {**row, "straightened": True, "numbered": numbered, "truth": truth, "target": [tx, fy],
                         "col": col, "half": half}
        mfile.write_text(json.dumps(meta))  # after every photo: a crash loses one photo, not all
        started.write_text(" ".join(sorted(crashed)))
        print(n, "done", flush=True)
    mfile.write_text(json.dumps(meta))
    print(len(meta), "variants")


def read():
    import time
    import torch
    from PIL import Image
    from transformers import AutoProcessor, AutoModelForImageTextToText
    sys.path.insert(0, str(ROOT / "research/recognition"))
    import florence_train as F
    dev = "mps" if torch.backends.mps.is_available() else "cpu"
    finder = AutoModelForImageTextToText.from_pretrained(F.MODELS["large"], dtype=torch.float16).to(dev).eval()
    fproc = AutoProcessor.from_pretrained(F.MODELS["large"])
    proc = AutoProcessor.from_pretrained(F.OUT)
    model = AutoModelForImageTextToText.from_pretrained(F.OUT).to(dev).eval()
    meta = json.loads((WORK / "meta.json").read_text())

    def ground(m, p, im, phrase, half=False):
        inp = p(text=F.TASK + phrase, images=im, return_tensors="pt")
        inp = inp.to(dev, torch.float16) if half else inp.to(dev)
        with torch.no_grad():
            ids = m.generate(**inp, max_new_tokens=64, num_beams=3)
        return p.post_process_generation(p.batch_decode(ids, skip_special_tokens=False)[0], task=F.TASK,
                                         image_size=im.size)[F.TASK].get("bboxes", [])

    out = {}
    for key, m in meta.items():
        if not m.get("target"):
            continue
        t = time.time()
        im = Image.open(WORK / f"{key}.jpg").convert("RGB")
        points = []
        for b in ground(finder, fproc, im, "black plastic connector at the end of a jumper wire", half=True):
            if max(b[2] - b[0], b[3] - b[1]) > 5 * CELL:
                continue
            cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
            side = CELL * 11
            x0, y0 = int(cx - side / 2), int(cy - side / 2)
            c = im.crop((x0, y0, int(x0 + side), int(y0 + side)))
            got = ground(model, proc, c, F.PHRASE)
            if got:
                bx = got[0]
                points.append((x0 + (bx[0] + bx[2]) / 2, y0 + (bx[1] + bx[3]) / 2))
        out[key] = {"points": points, "seconds": round(time.time() - t, 2)}
        print(key, len(points), "points", out[key]["seconds"], "s", flush=True)
    (RUNS / "robust_points.json").write_text(json.dumps(out))


def report():
    sys.path.insert(0, str(ROOT / "research/recognition"))
    import florence_train as F
    meta = json.loads((WORK / "meta.json").read_text())
    pts = json.loads((RUNS / "robust_points.json").read_text())
    rows = {}
    for key, m in meta.items():
        r = rows.setdefault((m["variant"], m["seen"]), {"n": 0, "straight": 0, "numbered": 0, "right": 0, "sure": 0,
                                                       "sure_right": 0, "outside": 0})
        r["n"] += 1
        if m.get("click_outside"):
            r["outside"] += 1
            continue
        r["straight"] += m["straightened"]
        if not m.get("target"):
            continue
        r["numbered"] += m["numbered"]
        tx, ty = m["target"]
        best = None
        for px, py in pts.get(key, {}).get("points", []):
            if abs(py - ty) > 3 * CELL:
                continue
            k = m["half"][max(0, min(len(m["half"]) - 1, int(py)))]
            sx, sure = F.snap(px, F.hole_centres(m["col"][k if k is not None else 0]), CELL)
            if best is None or abs(sx - tx) < abs(best[0] - tx):
                best = (sx, sure)
        if best:
            ok = abs(best[0] - tx) < 0.5 * CELL
            r["right"] += ok
            if best[1] >= 0.7:
                r["sure"] += 1
                r["sure_right"] += ok
    lines = ["| Photo changed | Never seen: straightened | numbered right | **pointed right** | sure / right when sure "
             "| Trained on: pointed right |", "|---|---|---|---|---|---|"]
    for v in VARIANTS:
        a = rows.get((v, False), {})
        b = rows.get((v, True), {})
        n = a.get("n", 0) - a.get("outside", 0)
        nb = b.get("n", 0) - b.get("outside", 0)
        lines.append(f"| {v.replace('_', ' ')} | {a.get('straight', 0)}/{n} | {a.get('numbered', 0)}/{n} | "
                     f"**{a.get('right', 0)}/{n}** | {a.get('sure', 0)} / {a.get('sure_right', 0)} | "
                     f"{b.get('right', 0)}/{nb} |")
    print("\n".join(lines))
    (RUNS / "robust_report.md").write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    {"make": make, "read": read, "report": report}[sys.argv[1]]()
