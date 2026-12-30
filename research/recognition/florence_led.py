"""Teach Florence-2 to point at both of an LED's leg holes, from the photo from above and the one from the side
(30 December 2026). Both photos are straightened onto the board by code (as in the step check), so a column is
the same in both. At test time: the untrained model finds the LED's body from above ("small round coloured plastic
light bulb": 10/10 found); the trained one points at the legs in a close-up around it, in both photos, and code
reads the columns. The side photo's answer is used when it gives two legs (the body hides a leg from above).

Data: data/detectors/led_pairs/ (detector_eval.py led_pairs; git-ignored). 10 labelled pairs: every 3rd pair (by
name) is held out for testing (4), 6 train. Few: this is a first try.

    ~/.venvs/pinpoint-vision/bin/python research/recognition/florence_led.py train [--steps 800]
    ~/.venvs/pinpoint-vision/bin/python research/recognition/florence_led.py test
"""
import json
import pathlib
import random
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import florence_train as F  # noqa: E402

ROOT = F.ROOT
D = ROOT / "data" / "detectors" / "led_pairs"
OUT = ROOT / "data" / "detectors" / "florence_led"
RUNS = F.RUNS
PHRASE = "LED leg"
UNIT = 40  # led_side's straightened board: 40 pixels a hole


def pairs():
    return json.loads((D / "meta.json").read_text())


def held_out(key):
    return sorted(pairs()).index(key) % 3 == 0


def example(im, pts, rng):
    from PIL import ImageEnhance, ImageOps
    mx, my = sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts)
    side = UNIT * rng.uniform(9, 14)
    ox, oy = rng.uniform(0.3, 0.7) * side, rng.uniform(0.3, 0.7) * side
    x0, y0 = int(mx - ox), int(my - oy)
    c = im.crop((x0, y0, int(x0 + side), int(y0 + side)))
    c = ImageEnhance.Brightness(c).enhance(rng.uniform(0.7, 1.3))
    c = ImageEnhance.Contrast(c).enhance(rng.uniform(0.7, 1.3))
    flip = rng.random() < 0.5
    if flip:
        c = ImageOps.mirror(c)
    boxes = []
    for px, py in sorted(pts):
        tx, ty = px - x0, py - y0
        if flip:
            tx = c.size[0] - tx
        r = UNIT * 0.3
        boxes.append((tx - r, ty - r, tx + r, ty + r))
    boxes.sort()
    return c, boxes


def text(boxes, size):
    w, h = size
    out = ""
    for b in boxes:
        q = [min(999, max(0, int(v / s * 1000))) for v, s in zip(b, (w, h, w, h))]
        out += PHRASE + "".join(f"<loc_{v}>" for v in q)
    return out


def train(steps=800, lr=2e-5, batch=2):
    import torch
    from PIL import Image
    from transformers import AutoProcessor, AutoModelForImageTextToText
    dev = "mps" if torch.backends.mps.is_available() else "cpu"
    mid = F.MODELS["base"]
    proc = AutoProcessor.from_pretrained(mid)
    model = AutoModelForImageTextToText.from_pretrained(mid, dtype=torch.float32).to(dev)
    model.train()
    for name, prm in model.named_parameters():
        if "vision_tower" in name:
            prm.requires_grad = False
    data = []
    for key, e in pairs().items():
        if held_out(key):
            continue
        for view, v in e["views"].items():
            if len(v["points"]) == 2:
                data.append((Image.open(D / f"{key}_{view}.jpg").convert("RGB"), v["points"]))
    print(f"training on {len(data)} photos (both views) of {len(data) // 2} LEDs", flush=True)
    opt = torch.optim.AdamW([p for p in model.parameters() if p.requires_grad], lr=lr)
    rng = random.Random(0)
    t0, avg = time.time(), None
    for step in range(1, steps + 1):
        crops, targets = [], []
        for _ in range(batch):
            im, pts = rng.choice(data)
            c, boxes = example(im, pts, rng)
            crops.append(c)
            targets.append(text(boxes, c.size))
        inp = proc(text=[F.TASK + PHRASE] * batch, images=crops, return_tensors="pt", padding=True).to(dev)
        labels = proc.tokenizer(targets, return_tensors="pt", padding=True, return_token_type_ids=False).input_ids.to(dev)
        labels[labels == proc.tokenizer.pad_token_id] = -100
        loss = model(**inp, labels=labels).loss
        if not torch.isfinite(loss):
            opt.zero_grad()
            continue
        loss.backward()
        torch.nn.utils.clip_grad_norm_([p for p in model.parameters() if p.requires_grad], 1.0)
        opt.step()
        opt.zero_grad()
        avg = loss.item() if avg is None else 0.95 * avg + 0.05 * loss.item()
        if step % 50 == 0:
            print(f"step {step}/{steps}  loss {avg:.3f}  {time.time() - t0:.0f} s", flush=True)
    OUT.mkdir(parents=True, exist_ok=True)
    model.save_pretrained(OUT)
    proc.save_pretrained(OUT)
    print("saved", OUT, flush=True)


def test():
    import torch
    from PIL import Image
    from transformers import AutoProcessor, AutoModelForImageTextToText
    dev = "mps" if torch.backends.mps.is_available() else "cpu"
    base = AutoModelForImageTextToText.from_pretrained(F.MODELS["large"], dtype=torch.float16).to(dev).eval()
    bproc = AutoProcessor.from_pretrained(F.MODELS["large"])
    proc = AutoProcessor.from_pretrained(OUT)
    model = AutoModelForImageTextToText.from_pretrained(OUT).to(dev).eval()

    def ground(m, p, im, phrase, dtype=None):
        inp = p(text=F.TASK + phrase, images=im, return_tensors="pt").to(dev, *( [dtype] if dtype else []))
        with torch.no_grad():
            ids = m.generate(**inp, max_new_tokens=64, num_beams=3)
        return p.post_process_generation(p.batch_decode(ids, skip_special_tokens=False)[0], task=F.TASK,
                                         image_size=im.size)[F.TASK].get("bboxes", [])

    rows, right = [], {"top": 0, "side": 0, "both": 0}
    tests = [k for k in pairs() if held_out(k)]
    for key in tests:
        e = pairs()[key]
        t = time.time()
        top = Image.open(D / f"{key}_top.jpg").convert("RGB")
        body = [b for b in ground(base, bproc, top, "small round coloured plastic light bulb", torch.float16)
                if b[2] - b[0] < 10 * UNIT]
        if not body:
            print(key, "no LED found from above")
            continue
        bx = (body[0][0] + body[0][2]) / 2
        tv = e["views"]["top"]
        body_col = tv["col"][tv["k"]][int(bx)]
        reads = {}
        for view, v in e["views"].items():
            im = Image.open(D / f"{key}_{view}.jpg").convert("RGB")
            xs = [x for x, c in enumerate(v["col"][v["k"]]) if c == body_col]
            cx = (min(xs) + max(xs)) / 2 if xs else bx
            ys = [y for y, h in enumerate(v["half"]) if h == v["k"]]
            cy = (min(ys) + max(ys)) / 2
            side = UNIT * 11
            x0, y0 = int(cx - side / 2), int(cy - side / 2)
            c = im.crop((x0, y0, int(x0 + side), int(y0 + side)))
            cols = sorted({v["col"][v["k"]][max(0, min(len(v["col"][0]) - 1, int(x0 + (b[0] + b[2]) / 2)))]
                           for b in ground(model, proc, c, PHRASE)})
            reads[view] = cols
        both = reads.get("side") if len(reads.get("side") or []) == 2 else reads.get("top")
        secs = time.time() - t
        for view, cols in (("top", reads.get("top")), ("side", reads.get("side")), ("both", both)):
            right[view] += cols == e["truth"]
        rows.append({"pair": key, "truth": e["truth"], "top": reads.get("top"), "side": reads.get("side"),
                     "answer": both, "seconds": round(secs, 1)})
        print(key, "legs", e["truth"], "| from above", reads.get("top"), "| from the side", reads.get("side"),
              "| answer", both, "ok" if both == e["truth"] else "BAD", f"{secs:.1f} s", flush=True)
    n = len(tests)
    print(f"LED legs right on pairs it never saw: from above {right['top']}/{n}, from the side {right['side']}/{n}, "
          f"answer (side when it gives two) {right['both']}/{n}")
    (RUNS / "florence_led_test.json").write_text(json.dumps(rows, indent=1))


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[0] == "train":
        train(int(a[a.index("--steps") + 1]) if "--steps" in a else 800)
    else:
        test()
