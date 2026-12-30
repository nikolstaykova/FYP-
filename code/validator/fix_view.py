"""The picture for "almost there" (30 December 2026 redesign): the learner's own photo of the board, straightened,
cut around the part to fix, with a dashed orange ring where it is and a blue ring where it should go.

    picture(photo, geo, at="22t", want="23t") -> JPEG bytes, or None when the board was not read (no picture then)
"""
import re

import cv2
import numpy as np

from validator import geometry as G

BLUE = (255, 122, 0)  # BGR: #007AFF
ORANGE = (0, 149, 255)  # #FF9500


def _place(p):
    m = re.match(r"(-?\d+)([tb])$", str(p or ""))
    return (int(m.group(1)), m.group(2)) if m else None


def _ring(img, x, y, r, color, dashed=False, th=5):
    if dashed:
        for a in range(0, 360, 30):
            cv2.ellipse(img, (int(x), int(y)), (r, r), 0, a, a + 17, color, th, cv2.LINE_AA)
    else:
        cv2.circle(img, (int(x), int(y)), r, color, th, cv2.LINE_AA)


def picture(photo, geo, at, want):
    """at, want: places such as "22t" (column 22, top half). geo: the step check's geometry for this photo."""
    a, w = _place(at), _place(want)
    if not (geo and geo.get("trusted") and a and w and a[1] == w[1]):
        return None
    try:
        flat, info = G.flat_board(str(photo), flip=bool(geo.get("flipped")))
    except Exception:
        return None
    if flat is None:
        return None
    shift = tuple(geo.get("shift") or (0, 0))
    k = (1 if geo.get("upside_down") else 0) if a[1] == "t" else (0 if geo.get("upside_down") else 1)
    cell = info["cell"]
    xs = [round(info["idx_of"](x)) for x in range(flat.shape[1])]

    def colx(col):
        hit = [x for x, idx in enumerate(xs) if G.label(idx, k, shift) == col]
        return (min(hit) + max(hit)) / 2 if hit else None

    xa, xw = colx(a[0]), colx(w[0])
    if xa is None or xw is None:
        return None
    y0, y1 = sorted(info["yr"][k])
    y = (y0 + y1) / 2  # the middle row of that half (the column is the point; the five holes are joined)
    out = flat.copy()
    r = int(cell * 0.55)
    _ring(out, xa, y, r, ORANGE, dashed=True)
    _ring(out, xw, y, r, BLUE)
    mid = (xa + xw) / 2
    half = max(6.5 * cell, abs(xa - xw) / 2 + 3 * cell)
    cx0, cx1 = int(max(0, mid - half)), int(min(out.shape[1], mid + half))
    cy0, cy1 = int(max(0, min(y0, y1) - 2.2 * cell)), int(min(out.shape[0], max(y0, y1) + 4 * cell))
    ok, buf = cv2.imencode(".jpg", out[cy0:cy1, cx0:cx1], [cv2.IMWRITE_JPEG_QUALITY, 88])
    return buf.tobytes() if ok else None
