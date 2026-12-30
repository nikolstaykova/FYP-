"""Click where each wire end is, on new photos, for training Florence-2 (30 December 2026). Two sets:

  board    wires on the breadboard: click the hole the wire's metal pin is in (the end of the black connector AWAY
           from the wire), then type the column number and the half (top or bottom)
  arduino  wires in the Arduino's pin header: click the socket the pin is in, then type the pin (13, GND, A0, 5V...)

    1. Put the phone's photos (HEIC or JPG) in   data/wires/board/_inbox/   or   data/arduino_pins/board/_inbox/
    2. python research/recognition/label_clicks.py board        (or arduino)
       -> converts them to JPG, opens a page with every photo not labelled yet
    3. Click each wire end, type its column / pin, press Save: it downloads clicks_board.json
    4. python research/recognition/label_clicks.py board ~/Downloads/clicks_board.json
       -> adds them to the set's labels.json (photos already labelled are kept as they are)

Photos stay in data/ (git-ignored): they are the learner's photos.
"""
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SETS = {"board": ROOT / "data/wires/board", "arduino": ROOT / "data/arduino_pins/board",
        "resistor": ROOT / "data/resistors_board"}


def convert(d):
    inbox = d / "_inbox"
    inbox.mkdir(parents=True, exist_ok=True)
    n = 0
    for f in sorted(inbox.iterdir()):
        if f.suffix.lower() not in (".heic", ".jpg", ".jpeg", ".png"):
            continue
        if f.stat().st_size < 20_000:  # a placeholder (a photo still in iCloud, dragged from Photos): not an image
            print("not a photo (a placeholder, still in iCloud?):", f.name)
            continue
        out = d / (f.stem.replace(" ", "_") + ".jpg")  # no spaces: the page loads the photo by its name
        if out.exists():
            continue
        # sips (built into macOS) writes the JPEG the right way up
        subprocess.run(["sips", "-s", "format", "jpeg", "-Z", "4032", str(f), "--out", str(out)],
                       check=True, capture_output=True)
        n += 1
    return n


def page(which):
    d = SETS[which]
    n = convert(d)
    lab = json.loads((d / "labels.json").read_text()) if (d / "labels.json").exists() else {}
    todo = sorted(p.stem for p in d.glob("*.jpg") if p.stem not in lab)
    html = PAGE.replace("__SET__", which).replace("__PHOTOS__", json.dumps(todo))
    out = d / "label_clicks.html"
    out.write_text(html)
    print(f"{n} new photos converted; {len(todo)} to label -> {out}")
    subprocess.run(["open", str(out)])


def merge(which, path):
    d = SETS[which]
    lab = json.loads((d / "labels.json").read_text()) if (d / "labels.json").exists() else {}
    new = json.loads(pathlib.Path(path).expanduser().read_text())
    added = 0
    for k, v in new.items():
        if k in lab:
            continue
        lab[k] = v
        added += 1
    (d / "labels.json").write_text(json.dumps(lab, indent=1))
    print(f"{added} photos added; {len(lab)} labelled in {d / 'labels.json'}")


PAGE = """<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Click the wire ends</title>
<style>
:root{--bg:#f6f3ec;--card:#fff;--ink:#222;--muted:#666;--acc:#2a78d6}
@media (prefers-color-scheme:dark){:root{--bg:#1b1b1b;--card:#262626;--ink:#eee;--muted:#aaa}}
body{margin:0;padding:16px;background:var(--bg);color:var(--ink);font:15px/1.4 system-ui}
.top{position:sticky;top:0;background:var(--bg);padding:8px 0;z-index:2}
.card{background:var(--card);border-radius:12px;padding:12px;margin:14px 0}
.wrap{position:relative;display:inline-block;max-width:100%} .wrap img{max-width:100%;max-height:80vh;cursor:crosshair;display:block}
.dot{position:absolute;width:14px;height:14px;margin:-7px 0 0 -7px;border-radius:50%;background:#ff2d55;border:2px solid #fff;pointer-events:none}
.tag{position:absolute;transform:translate(10px,-24px);background:#ff2d55;color:#fff;padding:1px 5px;border-radius:5px;font-size:12px;pointer-events:none}
button{font:inherit;padding:7px 12px;border-radius:8px;border:0;background:var(--acc);color:#fff;cursor:pointer;margin-right:6px}
button.ghost{background:transparent;color:var(--acc);border:1px solid var(--acc)} .muted{color:var(--muted)}
</style></head><body>
<div class="top"><b>__SET__: click each wire end</b> (<span id="n"></span> photos)
<div class="muted" id="how"></div>
<button onclick="save()">Save</button><span id="saved" class="muted"></span></div>
<div id="list"></div>
<script>
const SET = '__SET__', PHOTOS = __PHOTOS__, KEY = 'clicks_' + SET;
let L = {}; try { L = JSON.parse(localStorage.getItem(KEY) || '{}') } catch (e) {}
const keep = () => { try { localStorage.setItem(KEY, JSON.stringify(L)) } catch (e) {} };
document.getElementById('n').textContent = PHOTOS.length;
document.getElementById('how').textContent = SET === 'resistor'
  ? 'Click the hole each of the resistor legs goes into (two clicks a photo). After each click type its column number and t (top half) or b (bottom half), e.g. "23 t". Use the number printed on the same half.'
  : SET === 'board'
  ? 'Click the hole the metal pin is in: the end of the black connector AWAY from where the wire leaves it. Then type the column number and t (top half) or b (bottom half), e.g. "23 t".'
  : 'Click the socket the metal pin is in: the end of the black connector AWAY from where the wire leaves it. Then type the pin as printed: 13, GND, A0, 5V...';
function draw(name) {
  const w = document.getElementById('w_' + name); w.querySelectorAll('.dot,.tag').forEach(e => e.remove());
  for (const e of (L[name] || {ends: []}).ends) {
    const d = document.createElement('div'); d.className = 'dot'; d.style.left = e.x * 100 + '%'; d.style.top = e.y * 100 + '%'; w.appendChild(d);
    const t = document.createElement('div'); t.className = 'tag'; t.style.left = e.x * 100 + '%'; t.style.top = e.y * 100 + '%';
    t.textContent = SET !== 'arduino' ? e.column + ' ' + e.half : e.pin; w.appendChild(t);
  }
}
for (const name of PHOTOS) {
  const c = document.createElement('div'); c.className = 'card';
  c.innerHTML = `<b>${name}</b> <button class="ghost" data-a="undo">Undo last</button><button class="ghost" data-a="skip">Skip photo</button>
    <span class="muted" id="s_${name}"></span><div class="wrap" id="w_${name}"><img src="${name}.jpg" loading="lazy"></div>`;
  const img = c.querySelector('img');
  img.addEventListener('click', ev => {
    const r = img.getBoundingClientRect(), x = (ev.clientX - r.left) / r.width, y = (ev.clientY - r.top) / r.height;
    const a = prompt(SET !== 'arduino' ? 'Column and half, e.g. "23 t"' : 'Pin, e.g. 13, GND, A0');
    if (!a) return;
    L[name] = L[name] || {ends: [], skip: false};
    if (SET !== 'arduino') {
      const m = a.trim().match(/^(\\d+)\\s*([tb])/i);
      if (!m) { alert('Type a number then t or b, e.g. 23 t'); return; }
      L[name].ends.push({x: +x.toFixed(4), y: +y.toFixed(4), column: +m[1], half: m[2].toLowerCase(), row: ''});
    } else {
      L[name].ends.push({x: +x.toFixed(4), y: +y.toFixed(4), pin: a.trim().toUpperCase()});
    }
    keep(); draw(name);
  });
  c.querySelector('[data-a=undo]').onclick = () => { (L[name] || {ends: []}).ends.pop(); keep(); draw(name) };
  c.querySelector('[data-a=skip]').onclick = () => { L[name] = {ends: [], skip: true}; keep(); draw(name);
    document.getElementById('s_' + name).textContent = 'skipped' };
  document.getElementById('list').appendChild(c); draw(name);
}
function save() {
  const out = {}; for (const [k, v] of Object.entries(L)) if (v.skip || v.ends.length) out[k] = v;
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([JSON.stringify(out, null, 1)], {type: 'application/json'}));
  a.download = 'clicks_' + SET + '.json'; a.click();
  document.getElementById('saved').textContent = ' saved ' + Object.keys(out).length + ' photos, ' + new Date().toLocaleTimeString();
}
</script></body></html>"""

if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 2:
        merge(a[0], a[1])
    else:
        page(a[0])
