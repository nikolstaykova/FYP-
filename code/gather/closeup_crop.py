"""A close-up cut down to the part in it: the learner often holds the phone far back, so a resistor is a small
spot in the photo and its bands only a few pixels once the model's service shrinks it (31 Dec: 2.7k / 270 read for
a 220). Finds the most coloured, darkest-against-the-table spot (a resistor's bands, an LED, a chip) and crops
around it with room to spare. The photo stays as it is when nothing stands out or the part already fills it."""
import io
import pathlib


def crop(path, out=None, pad=0.35, min_side=360):
    """The cropped photo as JPEG bytes (and written to `out` when given), or None to keep the photo as it is."""
    try:
        import cv2
        import numpy as np
    except ImportError:
        return None
    raw = np.frombuffer(pathlib.Path(path).read_bytes(), np.uint8)
    im = cv2.imdecode(raw, cv2.IMREAD_COLOR)
    if im is None:
        return None
    h, w = im.shape[:2]
    s = 800 / max(h, w)
    sm = cv2.resize(im, (round(w * s), round(h * s)), interpolation=cv2.INTER_AREA)
    hsv = cv2.cvtColor(sm, cv2.COLOR_BGR2HSV)
    sat = hsv[..., 1].astype(np.float32)
    val = hsv[..., 2].astype(np.float32)
    # against the table: how much more coloured and darker than its surroundings
    bg_s = cv2.blur(sat, (61, 61))
    bg_v = cv2.blur(val, (61, 61))
    score = np.clip(sat - bg_s, 0, None) + 0.6 * np.clip(bg_v - val, 0, None)
    thr = max(40.0, float(np.percentile(score, 99.7)))
    mask = (score >= thr).astype(np.uint8)
    mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, np.ones((9, 9), np.uint8))
    n, lab, stats, _ = cv2.connectedComponentsWithStats(mask)
    if n <= 1:
        return None
    # the spot with the most strong pixels
    best = max(range(1, n), key=lambda i: float(score[lab == i].sum()))
    x, y, bw, bh, area = stats[best]
    if area < 12:
        return None
    # inside it, the most coloured pixels (a resistor's bands, not its long grey legs): the crop centres on those
    box = (slice(y, y + bh), slice(x, x + bw))
    d = np.where(lab[box] == best, (sat - bg_s)[box], 0)
    hot = d >= max(45.0, float(np.percentile(d[d > 0], 80))) if (d > 0).any() else d > 0
    ys, xs = np.nonzero(hot)
    if len(xs) >= 8:
        # where the strongest colour sits (10th to 90th percentile: a stray bright spot on a leg does not stretch it)
        x0_, x1_ = np.percentile(xs, [10, 90])
        y0_, y1_ = np.percentile(ys, [10, 90])
        x, y = x + int(x0_), y + int(y0_)
        bw, bh = int(x1_ - x0_) + 1, int(y1_ - y0_) + 1
        side = max(bw, bh) * 3.2  # the body and a little of each leg
    else:
        side = max(bw, bh) * (1 + 2 * pad)
    cx, cy = x + bw / 2, y + bh / 2
    side = max(side, min_side * s)
    if side >= 0.8 * min(sm.shape[:2]):
        return None  # it already fills the photo
    x0, y0 = max(0, int((cx - side / 2) / s)), max(0, int((cy - side / 2) / s))
    x1, y1 = min(w, int((cx + side / 2) / s)), min(h, int((cy + side / 2) / s))
    ok, buf = cv2.imencode('.jpg', im[y0:y1, x0:x1], [cv2.IMWRITE_JPEG_QUALITY, 92])
    if not ok:
        return None
    data = buf.tobytes()
    if out:
        pathlib.Path(out).write_bytes(data)
    return data
