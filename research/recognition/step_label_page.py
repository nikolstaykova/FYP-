"""A labelling page for real step-check photos: the learner says where each leg, wire end and pin of a step really is,
so whole step checks can be scored for accuracy and timed, per model (30 Dec 2026: speed overall, not one test).

Every step check saved by the lab server (research/recognition/runs/lab/step-*/) becomes a card: the photo as taken,
code's straightened board and Arduino (to help read the numbers), and each part the step placed, with an answer box
PRE-FILLED with what the check read: the learner only corrects what is wrong, or ticks "can't tell" for a photo that
does not show it. "Save" downloads step_labels.json.

    python research/recognition/step_label_page.py [--since 20261124]
    -> data/step_labels/label.html (git-ignored: the learner's photos), open it in a browser
"""
import argparse
import html
import json
import pathlib
import sys

from PIL import Image, ImageOps

ROOT = pathlib.Path(__file__).resolve().parents[2]
RUNS = ROOT / "research" / "recognition" / "runs" / "lab"
OUT = ROOT / "data" / "step_labels"


def small(src, dst, edge=1600):
    im = ImageOps.exif_transpose(Image.open(src)).convert("RGB")
    im.thumbnail((edge, edge))
    im.save(dst, "JPEG", quality=82)


def prefill(leg, reading):
    """The check's answer for one leg, as the label box starts."""
    r = reading or {}
    if leg.get("kind") == "pin":
        return {"pin": str(r.get("pin") or "")}
    if leg.get("kind") == "rail":
        return {"rail": str(r.get("rail") or "")}
    half = str(r.get("half") or "")
    return {"column": r.get("column") or "", "half": "bottom" if half.startswith("b") else "top" if half else ""}


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--since", default="20261124")
    ap.add_argument("--pick", type=int, default=12, help="how many photos: one per lesson step first, newest kept")
    a = ap.parse_args(argv)
    (OUT / "img").mkdir(parents=True, exist_ok=True)
    cards = []
    for d in sorted(RUNS.glob("step-*")):
        if d.name[5:13] < a.since or not (d / "result.json").exists():
            continue
        r = json.loads((d / "result.json").read_text())
        legs = [l for l in r.get("legs") or [] if l.get("key")]
        photo = d / "used_1.jpg" if (d / "used_1.jpg").exists() else d / "photo_1.jpg"
        if not legs or not photo.exists():
            continue
        imgs = {}
        for key, f in (("photo", photo), ("board", d / "numbered.jpg"), ("arduino", d / "arduino_numbered.jpg"),
                       ("side", d / "side_1.jpg")):
            if f.exists():
                name = f"{d.name}_{key}.jpg"
                if not (OUT / "img" / name).exists():
                    small(f, OUT / "img" / name)
                imgs[key] = f"img/{name}"
        plan = []
        for l in legs:
            kind = l.get("kind") or ("pin" if "Arduino" in str(l.get("place") or "") else "strip")
            plan.append({"key": l["key"], "who": l.get("who") or l["key"], "kind": kind,
                         "read": prefill({"kind": kind}, (r.get("readings") or {}).get(l["key"])),
                         "status": l.get("status")})
        cards.append({"id": d.name, "lesson": r.get("lesson"), "step": r.get("step"), "verdict": r.get("verdict"),
                      "imgs": imgs, "legs": plan})
    # a small set to label: a different step each (newest photo of it), spread over the lessons, both kinds of part
    by_step = {}
    for c in cards:
        by_step[(c["lesson"], c["step"])] = c
    pool = sorted(by_step.values(), key=lambda c: c["id"], reverse=True)
    chosen, seen = [], {}
    lessons = sorted({c["lesson"] for c in pool})
    queues = {l: sorted([c for c in pool if c["lesson"] == l], key=lambda c: -len({g["kind"] for g in c["legs"]})) for l in lessons}
    while len(chosen) < a.pick and any(queues.values()):
        for l in lessons:
            if queues[l] and len(chosen) < a.pick:
                chosen.append(queues[l].pop(0))
    cards = sorted(chosen, key=lambda c: c["id"])
    page = PAGE.replace("__CARDS__", json.dumps(cards))
    (OUT / "label.html").write_text(page)
    print(f"{len(cards)} step photos -> {OUT / 'label.html'}")


PAGE = """<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Label step photos</title>
<style>
:root{--bg:#f6f3ec;--card:#fff;--ink:#222;--muted:#666;--acc:#2a78d6;--ok:#2e8b57;--warn:#c0392b}
@media (prefers-color-scheme:dark){:root{--bg:#1b1b1b;--card:#262626;--ink:#eee;--muted:#aaa}}
body{margin:0;padding:16px;background:var(--bg);color:var(--ink);font:15px/1.4 system-ui}
h1{font-size:20px;margin:0 0 4px} .top{position:sticky;top:0;background:var(--bg);padding:8px 0;z-index:2}
.card{background:var(--card);border-radius:12px;padding:12px;margin:14px 0}
.imgs{display:flex;gap:8px;overflow-x:auto} .imgs img{height:340px;border-radius:8px;cursor:zoom-in}
.leg{display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin:6px 0} .who{min-width:260px}
input,select{font:inherit;padding:4px 6px} input[type=number]{width:70px} input.pin{width:80px}
button{font:inherit;padding:8px 14px;border-radius:8px;border:0;background:var(--acc);color:#fff;cursor:pointer}
.muted{color:var(--muted)} .done{outline:2px solid var(--ok)} .big{position:fixed;inset:0;background:#000d;display:none;z-index:9}
.big img{max-width:100%;max-height:100%;display:block;margin:auto}
</style></head><body>
<div class="top"><h1>Where is each part really? (<span id="n"></span> step photos)</h1>
<div class="muted">Each box starts with what the check read. Correct only what is wrong. Tick "can't tell" if the photo
does not show it. Click a photo to enlarge it. Progress is kept in this browser; "Save" downloads step_labels.json.</div>
<button onclick="save()">Save</button> <span id="saved" class="muted"></span></div>
<div id="list"></div><div class="big" id="big" onclick="this.style.display='none'"><img id="bigimg"></div>
<script>
const CARDS = __CARDS__;
const KEY = 'step_labels_v1'; let L = {}; try { L = JSON.parse(localStorage.getItem(KEY) || '{}') } catch (e) {}
document.getElementById('n').textContent = CARDS.length;
function keep() { try { localStorage.setItem(KEY, JSON.stringify(L)) } catch (e) {} }
function val(c, g) { return ((L[c.id] || {}).legs || {})[g.key] || g.read }
function set(c, g, field, v) { L[c.id] = L[c.id] || {legs: {}}; L[c.id].legs[g.key] = Object.assign({}, val(c, g), {[field]: v}); L[c.id].touched = true; keep(); mark(c) }
function mark(c) { document.getElementById(c.id).classList.toggle('done', !!(L[c.id] || {}).touched) }
const list = document.getElementById('list');
for (const c of CARDS) {
  const el = document.createElement('div'); el.className = 'card'; el.id = c.id;
  el.innerHTML = `<b>${c.lesson} · ${c.step}</b> <span class="muted">${c.id} · the check said: ${c.verdict}</span>
    <div class="imgs">${Object.entries(c.imgs).map(([k, s]) => `<img src="${s}" title="${k}" onclick="big('${s}')">`).join('')}</div>`;
  for (const g of c.legs) {
    const v = val(c, g), row = document.createElement('div'); row.className = 'leg';
    let f = '';
    if (g.kind === 'pin') f = `pin <input class="pin" value="${v.pin || ''}" data-f="pin">`;
    else if (g.kind === 'rail') f = `rail <input value="${v.rail || ''}" data-f="rail">`;
    else f = `column <input type="number" value="${v.column}" data-f="column"> half <select data-f="half">
      <option ${v.half === 'top' ? 'selected' : ''}>top</option><option ${v.half === 'bottom' ? 'selected' : ''}>bottom</option></select>`;
    row.innerHTML = `<span class="who">${g.who}</span>${f}<label><input type="checkbox" data-f="unclear" ${v.unclear ? 'checked' : ''}> can't tell</label>`;
    row.querySelectorAll('[data-f]').forEach(i => i.addEventListener('change', () => set(c, g, i.dataset.f, i.type === 'checkbox' ? i.checked : i.value)));
    el.appendChild(row);
  }
  list.appendChild(el); mark(c);
}
function big(s) { document.getElementById('bigimg').src = s; document.getElementById('big').style.display = 'block' }
function save() {
  const out = {};
  for (const c of CARDS) { out[c.id] = {lesson: c.lesson, step: c.step, legs: {}}; for (const g of c.legs) out[c.id].legs[g.key] = Object.assign({kind: g.kind}, val(c, g)) }
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([JSON.stringify(out, null, 1)], {type: 'application/json'}));
  a.download = 'step_labels.json'; a.click(); document.getElementById('saved').textContent = 'saved ' + new Date().toLocaleTimeString();
}
</script></body></html>"""

if __name__ == "__main__":
    sys.exit(main())
