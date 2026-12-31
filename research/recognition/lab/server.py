"""Parts lab: a local page to try the parts check on your own photos with different models.

Pick a saved lesson (its parts list comes from data/lessons/store), add photos, tick models: every model looks at
the same photos with the same instruction (kit_test.look_nvidia), the code (gather.gather) compares what it saw
with the lesson's list, and the page shows each model's verdicts, time and cost side by side.
API keys stay in .env on this Mac; the page only talks to this server.

Pages: / is Parts Quest (game.html), the learner's flow as a game: choose a lesson, gather its parts (a checklist),
scan them (camera or upload), and the check (what you have, what can stand in, close-up quests). /lab is the lab
(index.html), in two modes: "Check flow" (the product flow: camera -> Haiku looks -> the learner is asked for close-ups of what
Haiku could not settle -> Opus on a close-up only when Haiku still cannot tell; gather.gather_flow) and "Compare models" (every ticked model on the same photos).

Run:  ./research/recognition/lab/run.sh                 then open http://127.0.0.1:8765 (camera works on this Mac)
      ./research/recognition/lab/run.sh --lan --https   from a phone on the same Wi-Fi, with the live camera (phones
                                                        allow it only over https: accept the certificate warning
                                                        once). Prints a link with a one-time key; anyone with the
                                                        link can spend your API credit.
Runs are saved in research/recognition/runs/lab/<time>/ (photos, one JSON per model run).
"""
import base64
import json
import mimetypes
import re
import secrets
import socket
import statistics
import sys
import threading
import time
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

HERE = Path(__file__).resolve().parent
REC = HERE.parent
ROOT = REC.parents[1]
sys.path[:0] = [str(ROOT / 'code'), str(REC)]

from gather import gather, gather_flow  # noqa: E402
from kit_test import look_nvidia  # noqa: E402

RUNS = REC / 'runs' / 'lab'
STORE = ROOT / 'data/lessons/store'

# label, price note (per 1M tokens in / out), which key in .env
MODELS = [
    ('claude-haiku-5-5', 'Claude Haiku 5.5', '$0.10 / $0.50', 'ANTHROPIC_API_KEY'),
    ('claude-sonnet-5-5', 'Claude Sonnet 5.5', '$2 / $10', 'ANTHROPIC_API_KEY'),
    ('claude-opus-5-5', 'Claude Opus 5.5', '$4 / $20', 'ANTHROPIC_API_KEY'),
    ('gemini-3.5-flash-lite', 'Gemini 3.5 Flash-Lite', '$0.30 / $2.50', 'GEMINI_API_KEY'),
    ('gemini-3.8-flash', 'Gemini 3.8 Flash', '$0.75 / $3.75', 'GEMINI_API_KEY'),
    ('gemini-robotics-er-2-preview', 'Gemini Robotics-ER 2', '$1 / $5 (free tier: 20 a day)', 'GEMINI_API_KEY'),
    ('nvidia/nemotron-3.5-super-vl-120b-a12b', 'Nemotron 3.5 Super VL', 'free credits', 'NVIDIA_API_KEY'),
    ('nvidia/nemotron-3-nano-omni-30b-a3b-reasoning', 'Nemotron 3 Nano Omni', 'free credits', 'NVIDIA_API_KEY'),
]
TOKEN = None  # set with --lan


def env_keys():
    f = ROOT / '.env'
    have = set()
    if f.exists():
        for line in f.read_text().splitlines():
            k, _, v = line.partition('=')
            if v.strip().strip('"\''):
                have.add(k.strip())
    return have


def lessons():
    """The Arduino lessons (the parts check is for electronics; LEGO lessons gather step by step), listed from the
    lesson index and read through the lesson store: the database when it is set up (one query for all), else the
    files."""
    from graph import db, lesson_store
    db.prefetch()
    out = []
    for row in lesson_store.catalogue()["lessons"]:
        if row.get("lesson_type") != "arduino":
            continue
        try:
            rec, phys = gather.lesson(row["lesson_id"])
            parts = [{'type': r['type'], 'name': r['name'], 'count': r['count'],
                      'values': sorted({str(v) for v in r.get('values', []) if v})} for r in gather.needs(rec, phys)]
        except Exception:
            continue
        out.append({'id': row["lesson_id"], 'name': rec.get('name') or row["lesson_id"], 'type': 'arduino',
                    'parts': parts, 'verified': bool(row.get('verified'))})
    return sorted(out, key=lambda x: x["name"].lower())


JOBS, JOBS_LOCK = {}, threading.Lock()  # step checks started with the photo from above, waiting for the side one
SHOWN = HERE / 'shown_lessons.json'  # {"lessons": [ids]}: only these Arduino lessons are listed in the app; no file: all


def shown_lessons():
    """The lessons the app lists, in this order, when shown_lessons.json names them (else None: every lesson)."""
    try:
        return json.loads(SHOWN.read_text()).get('lessons') or None
    except (OSError, ValueError):
        return None


def lego_lessons():
    """The LEGO lessons (3D model and booklet): no parts check (the learner has the set), straight to building."""
    from graph import lesson_store
    rows = [r for r in lesson_store.catalogue()["lessons"] if r.get("lesson_type") == "lego"]
    return sorted(({"id": r["lesson_id"], "name": r.get("name") or r["lesson_id"], "type": "lego",
                    "kind": "booklet" if r["lesson_id"].endswith("-pdf") else "3D model", "parts": [],
                    "verified": bool(r.get("verified"))} for r in rows),
                  key=lambda x: (x["name"].lower(), x["kind"]))


def save_photo(data_url, path, crop=None):
    """A photo from the page or the app, saved as JPEG. crop: [x0, y0, x1, y1] fractions: the part of the frame the
    learner saw on screen (the app's full-screen camera), so the photo is exactly what they saw."""
    raw = base64.b64decode(data_url.split(',', 1)[-1])
    if crop:
        try:
            import io
            from PIL import Image, ImageOps
            x0, y0, x1, y1 = [min(1.0, max(0.0, float(v))) for v in crop][:4]
            im = ImageOps.exif_transpose(Image.open(io.BytesIO(raw))).convert('RGB')
            if x1 - x0 > 0.05 and y1 - y0 > 0.05:
                w, h = im.size
                im = im.crop((round(x0 * w), round(y0 * h), round(x1 * w), round(y1 * h)))
                buf = io.BytesIO()
                im.save(buf, 'JPEG', quality=92)
                raw = buf.getvalue()
        except Exception:
            traceback.print_exc()
    path.write_bytes(raw)


def run_check(upload, lesson_id, model, research, repeat):
    """Look `repeat` times (for timing), check the first answer against the lesson."""
    photos = sorted(str(p) for p in (RUNS / upload).glob('photo_*.jpg'))
    times, costs, first = [], [], None
    t_start = time.perf_counter()
    for i in range(repeat):
        seen, stats = look_nvidia(photos, lesson_id, model)
        times.append(stats['seconds'])
        costs.append(stats.get('cost_usd') or 0)
        if first is None:
            first = (seen, stats)
    seen, stats = first
    t0 = time.perf_counter()
    res = gather.check(lesson_id, photos, research=research, seen=seen)
    res['look'] = stats
    out = {'model': model, 'lesson': lesson_id, 'photos': len(photos), 'times': times,
           'median_s': round(statistics.median(times), 1), 'cost_usd': round(sum(costs) / len(costs), 5),
           'check_s': round(time.perf_counter() - t0, 1), 'total_s': round(time.perf_counter() - t_start, 1),
           'tokens_in': stats.get('tokens_in'), 'tokens_out': stats.get('tokens_out'), 'parsed': stats.get('parsed'),
           'parts': res['parts'], 'not_needed': res['not_needed'], 'retake': res['retake'],
           'seen': res['seen'], 'report': gather.text(res), 'raw': stats.get('raw', '')[:4000]}
    (RUNS / upload / f"{model.split('/')[-1]}-{int(time.time())}.json").write_text(json.dumps(out, indent=1))
    return out


RESEARCHED = set()  # parts already looked up in this run of the server


def research_later(res, lesson_types):
    """Parts the check saw but the database does not have, that might stand in for a lesson part: looked up on the
    approved sites in the background (about 30 s each) and added to the database when found (parts.mcp_server.lookup),
    so the next check knows them. (Boards are investigated during the check itself: gather.investigate_board.)"""
    todo = []
    for o in res.get('seen') or []:
        name = f"{o.get('name', '')} {o.get('value') or ''}".strip()
        if o.get('type') is None and o.get('might_replace') in lesson_types and name.lower() not in RESEARCHED:
            RESEARCHED.add(name.lower())
            todo.append(name)
    if not todo:
        return

    def run():
        from graph.parts import mcp_server
        for name in todo:
            try:
                r = mcp_server.lookup(name)
                print(f"research: {name}: {'added ' + r['type'] if r.get('found') else 'not found'}", flush=True)
            except Exception as e:
                print(f"research: {name}: {e}", flush=True)
    threading.Thread(target=run, daemon=True).start()


def answer_closeup(st, q, res, rec, f):
    """One question answered from a close-up: Haiku, and Opus once if Haiku still cannot tell. Returns
    (question, answers, steps for the log)."""
    item = res['seen'][q['ref']] if q['kind'] == 'closeup' else None
    got, stats = gather_flow.closeup_look(str(f), q['message'], rec, item)
    kept = gather_flow.pick(st['seen'], q, got)
    name = q.get('object') or q.get('part')
    steps = [{'what': f'close-up: {name}', 'answer': [g['name'] + (f" ({g['value']})" if g['value'] else '') for g in kept],
              **{k: stats.get(k) for k in ('model', 'seconds', 'cost_usd')}}]
    if gather_flow.still_open(kept) and q['key'] not in st.setdefault('opus_keys', []):
        st['opus_keys'].append(q['key'])
        got2, stats2 = gather_flow.closeup_look(str(f), q['message'], rec, item, model=gather_flow.SECOND, effort='medium')
        kept2 = gather_flow.pick(st['seen'], q, got2)
        steps.append({'what': f'close-up again: {name}', 'answer': [g['name'] + (f" ({g['value']})" if g['value'] else '') for g in kept2],
                      **{k: stats2.get(k) for k in ('model', 'seconds', 'cost_usd')}})
        if kept2:
            got = got2
    return q, got, steps


def flow(action, upload, body):
    """The check as the learner gets it. State lives in runs/lab/<upload>/flow_state.json:
    first   Haiku looks at the photos                                     ~0.1 cents
    closeup the learner sends a close-up for one question; Haiku answers it ~0.05 cents
    dismiss the learner says "I don't have it" (or skips a close-up)
            when Haiku still cannot tell from the close-up, Opus looks at it  ~1 cent, once per question
    Every action returns the current verdicts and the questions still open."""
    d = RUNS / upload
    sf = d / 'flow_state.json'
    if (action == 'first' and body.get('card')) or (action != 'first' and sf.exists() and 'card' in json.loads(sf.read_text())):
        return lego_flow(action, d, body)
    if action == 'first':
        rec, _ = gather.lesson(body['lesson'])
        photos = sorted(str(p) for p in d.glob('photo_*.jpg'))
        seen, stats = gather_flow.first_look(photos, rec, bands=not body.get('closeup_coming'))
        st = {'lesson': body['lesson'], 'seen': seen, 'dismissed': [], 'closeups': [],
              'steps': [{'what': 'first look', **{k: stats.get(k) for k in ('model', 'seconds', 'cost_usd')}}]}
        res = gather.check(st['lesson'], photos, research=False, seen=seen)
        st['first_parts'] = [{'type': r['type'], 'status': r['status']} for r in res['parts']]
        research_later(res, {r['type'] for r in res['parts']})
    else:
        st = json.loads(sf.read_text())
        rec, _ = gather.lesson(st['lesson'])
        photos = sorted(str(p) for p in d.glob('photo_*.jpg'))
        if action in ('closeup', 'closeup_all', 'dismiss'):
            res = gather.check(st['lesson'], photos, research=False, seen=st['seen'])
            objects, parts = gather_flow.flags(res, {r['type'] for r in res['parts']}, done=('closeup', 'opus'))
            open_qs = {q['key']: q for q in gather_flow.asks(res, objects, parts, st['dismissed'])}
        if action == 'dismiss':
            st['dismissed'].append(body['key'])
        elif action in ('closeup', 'closeup_all'):
            qs_ = list(open_qs.values()) if action == 'closeup_all' else [open_qs.get(body['key'])]
            qs_ = [q for q in qs_ if q]
        if action in ('closeup', 'closeup_all') and not qs_:
            pass  # already answered (a second photo for the same question, 31 Dec): the result as it is now
        elif action in ('closeup', 'closeup_all'):
            n = len(st['closeups']) + 1
            f = d / f'closeup_{n}.jpg'
            save_photo(body['photo'], f, body.get('crop'))
            from concurrent.futures import ThreadPoolExecutor
            with ThreadPoolExecutor(max(1, len(qs_))) as pool:  # one look per question, all at once
                answered = list(pool.map(lambda q: answer_closeup(st, q, res, rec, f), qs_))
            for q, got, steps in answered:
                st['steps'] += steps
                st['closeups'].append({'key': q['key'], 'photo': f.name})
            st['seen'] = gather_flow.apply_many(st['seen'], [(q, got) for q, got, _ in answered])
    sf.write_text(json.dumps(st, indent=1))
    res = gather.check(st['lesson'], photos, research=False, seen=st['seen'])
    objects, parts = gather_flow.flags(res, {r['type'] for r in res['parts']}, done=('closeup', 'opus'))
    qs = gather_flow.asks(res, objects, parts, st['dismissed'])
    return {'parts': res['parts'], 'not_needed': res['not_needed'], 'asks': qs, 'steps': st['steps'],
            'first_parts': st['first_parts'], 'report': gather.text(res),
            'total_cost_usd': round(sum(x.get('cost_usd') or 0 for x in st['steps']), 6)}


VIEWER_LOCK = threading.Lock()


def viewer(set_id):
    """data/lessons/lego3d/<set>/viewer: the 3D step viewer (graph.lego_3d.assembly.export), rebuilt when the lesson
    or the viewer page changed since it was made (5 to 10 seconds)."""
    from graph.lego_3d import assembly
    src = ROOT / 'data/lessons/lego3d' / set_id / 'lesson.json'
    if not src.is_file():
        raise FileNotFoundError('not a 3D lesson')
    out = src.parent / 'viewer' / 'lesson.json'
    with VIEWER_LOCK:
        if not out.exists() or out.stat().st_mtime < max(src.stat().st_mtime, assembly.HTML.stat().st_mtime):
            assembly.export(set_id)
    return out.parent


def _card(lesson, n):
    from tutor import live
    steps = live.steps(lesson)['steps']
    card = steps[int(n) - 1] if 0 < int(n) <= len(steps) else None
    if not card or card['kind'] != 'gather':
        raise ValueError(f'card {n} is not a gather card')
    return gather.card_items(card)


def lego_flow(action, d, body):
    """The photo check of a LEGO gather card (gather.gather, the LEGO card check), with the same actions and answer shape as flow():
    first (Haiku looks at the laid-out pieces), closeup / closeup_all (Haiku on the close-up, Opus once when it still
    cannot tell), dismiss. State in runs/lab/<upload>/flow_state.json."""
    sf = d / 'flow_state.json'
    if action == 'first':
        its = _card(body['lesson'], body['card'])
        photos = sorted(str(p) for p in d.glob('photo_*.jpg'))
        verdicts, extra, stats = gather.card_look(photos, its)
        st = {'lesson': body['lesson'], 'card': int(body['card']), 'items': its, 'verdicts': verdicts, 'extra': extra,
              'dismissed': [], 'closeups': [], 'steps': [{'what': 'first look', **{k: stats.get(k) for k in ('model', 'seconds', 'cost_usd')}}]}
        st['first_parts'] = [{'type': r['type'], 'status': r['status']} for r in gather.card_result(its, verdicts)['parts']]
    else:
        st = json.loads(sf.read_text())
        its = st['items']
        if action == 'dismiss':
            st['dismissed'].append(body['key'])
        elif action in ('closeup', 'closeup_all'):
            open_keys = [q['key'] for q in gather.card_result(its, st['verdicts'], st['dismissed'])['asks']]
            keys = open_keys if action == 'closeup_all' else [body['key']] if body['key'] in open_keys else []
            if not keys:
                raise ValueError('that question is no longer open')
            f = d / f"closeup_{len(st['closeups']) + 1}.jpg"
            save_photo(body['photo'], f, body.get('crop'))
            got, steps = gather.card_closeup(str(f), [x for x in its if x['key'] in keys], st['verdicts'])
            for k in keys:  # a close-up that still did not show the piece keeps the question open as "not sure"
                v = got.get(k)
                if v and not (v['status'] == 'not_there' and action == 'closeup_all'):
                    st['verdicts'][k] = v
            st['steps'] += steps
            st['closeups'] += [{'key': k, 'photo': f.name} for k in keys]
    sf.write_text(json.dumps(st, indent=1))
    res = gather.card_result(its, st['verdicts'], st['dismissed'], st.get('extra') or [])
    return {**res, 'steps': st['steps'], 'first_parts': st['first_parts'], 'card': st['card'],
            'total_cost_usd': round(sum(x.get('cost_usd') or 0 for x in st['steps']), 6)}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write(f"{time.strftime('%H:%M:%S')} {fmt % args}\n")

    def send(self, code, body, ctype='application/json'):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        self.send_header('Content-Type', ctype)
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(data)

    def send_app(self, rel):
        web = (ROOT / 'app/build/web').resolve()
        f = (web / rel).resolve()
        if not str(f).startswith(str(web)) or not f.is_file():
            f = web / 'index.html'  # the app's own pages
            if not f.is_file():
                return self.send(404, {'error': 'the app is not built: cd app && flutter build web --base-href /app/'})
        ctype = mimetypes.guess_type(f.name)[0] or 'application/octet-stream'
        if f.suffix in ('.js', '.mjs'):
            ctype = 'text/javascript'
        elif f.suffix == '.wasm':
            ctype = 'application/wasm'
        return self.send(200, f.read_bytes(), ctype)

    def allowed(self, q):
        return TOKEN is None or q.get('key', [''])[0] == TOKEN

    def do_GET(self):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        if u.path in ('/', '/game', '/game.html'):  # the learner's flow, as a game: choose, gather, scan, check
            return self.send(200, (HERE / 'game.html').read_bytes(), 'text/html; charset=utf-8')
        if u.path in ('/lab', '/index.html'):  # the lab: the flow with every step shown, and models compared
            return self.send(200, (HERE / 'index.html').read_bytes(), 'text/html; charset=utf-8')
        if u.path == '/app' or u.path.startswith('/app/'):  # the Flutter app's web build (app/, flutter build web)
            return self.send_app(u.path[len('/app'):].lstrip('/') or 'index.html')
        if not self.allowed(q):
            return self.send(403, {'error': 'wrong or missing key in the link'})
        if u.path == '/api/lessons':
            only = shown_lessons()  # the Arduino lessons to list (a test); LEGO as before
            ard = [x for x in lessons() if not only or x['id'] in only]
            return self.send(200, ard + (lego_lessons() if q.get('all') else []))
        if u.path == '/api/lesson':  # everything a lesson needs, loaded when it is chosen
            from tutor import live
            lid = q.get('id', [''])[0]
            out = json.loads(json.dumps(live.steps(lid)))  # a copy: the steps are cached
            for st in out['steps']:
                st['picture'] = f"/files/{st['picture']}" if st['picture'] else None
            out['pictures'] = [st['picture'] for st in out['steps'] if st['picture']]
            is3d = out['lesson_type'] == 'lego' and (ROOT / 'data/lessons/lego3d' / lid / 'lesson.json').is_file()
            out['viewer'] = f'/viewer/{lid}/index.html?embed=1' if is3d else None
            def warm():  # Pip's brief, and the 3D model if it must be (re)built, while the learner reads the screen
                try:
                    live.brief(lid)
                    from tutor import lookup
                    lookup.index(lid)
                    if is3d:
                        viewer(lid)
                except Exception:
                    traceback.print_exc()
            threading.Thread(target=warm, daemon=True).start()
            return self.send(200, out)
        m = re.fullmatch(r'/viewer/([\w-]+)/(index\.html|lesson\.json)', u.path)
        if m:  # a 3D lesson's step viewer (built from its LDraw model the first time, then kept)
            try:
                v = viewer(m.group(1))
            except Exception as e:
                return self.send(404, {'error': f'no 3D viewer for {m.group(1)}: {e}'})
            f = v / m.group(2)
            return self.send(200, f.read_bytes(), 'text/html; charset=utf-8' if f.suffix == '.html' else 'application/json')
        if u.path.startswith('/files/'):  # booklet step pictures only
            rel = u.path[len('/files/'):]
            f = (ROOT / rel).resolve()
            if not (rel.startswith('data/lessons/booklet/') and f.is_file() and f.suffix in ('.png', '.jpg')
                    and str(f).startswith(str((ROOT / 'data/lessons/booklet').resolve()))):
                return self.send(404, {'error': 'not found'})
            return self.send(200, f.read_bytes(), 'image/png' if f.suffix == '.png' else 'image/jpeg')
        if u.path == '/api/tutor/voice':  # a short hello in one of Pip's voices (16-bit PCM, 24 kHz), to choose it
            from tutor import live
            q = parse_qs(u.query)
            try:
                pcm = live.voice_sample((q.get('voice') or ['Achernar'])[0])
                if (q.get('format') or [''])[0] == 'wav':  # a plain sound file for the page's <audio> (iPhones)
                    import struct
                    wav = (b'RIFF' + struct.pack('<I', 36 + len(pcm)) + b'WAVEfmt ' +
                           struct.pack('<IHHIIHH', 16, 1, 1, 24000, 48000, 2, 16) + b'data' + struct.pack('<I', len(pcm)) + pcm)
                    return self.send(200, wav, 'audio/wav')
                return self.send(200, pcm, 'application/octet-stream')
            except Exception as e:
                return self.send(502, {'error': f'{e}'})
        if u.path == '/api/models':
            have = env_keys()
            return self.send(200, [{'id': m, 'label': lab, 'price': p, 'ready': k in have, 'key': k}
                                   for m, lab, p, k in MODELS])
        if u.path == '/api/history':
            rows = []
            for d in sorted(RUNS.glob('*/'), reverse=True)[:30]:
                for f in sorted(d.glob('*-*.json')):
                    if f.name.startswith('flow'):
                        continue
                    try:
                        r = json.loads(f.read_text())
                    except ValueError:
                        continue
                    rows.append({'upload': d.name, 'model': r['model'], 'lesson': r['lesson'], 'photos': r['photos'],
                                 'median_s': r['median_s'], 'cost_usd': r['cost_usd'],
                                 'statuses': {p['part']: p['status'] for p in r['parts']}})
            return self.send(200, rows)
        self.send(404, {'error': 'not found'})

    def do_POST(self):
        u = urlparse(self.path)
        if not self.allowed(parse_qs(u.query)):
            return self.send(403, {'error': 'wrong or missing key in the link'})
        try:
            body = json.loads(self.rfile.read(int(self.headers.get('Content-Length', 0))) or b'{}')
            if u.path == '/api/upload':
                up = time.strftime('%Y%m%d-%H%M%S') + '-' + secrets.token_hex(2)
                (RUNS / up).mkdir(parents=True, exist_ok=True)
                for i, p in enumerate(body['photos'], 1):
                    save_photo(p['data'], RUNS / up / f'photo_{i}.jpg', p.get('crop'))
                (RUNS / up / 'upload.json').write_text(json.dumps({'names': [p.get('name') for p in body['photos']],
                                                                   'lesson': body.get('lesson')}))
                return self.send(200, {'upload': up})
            if u.path == '/api/tutor/lookup':  # the tutor looks something up in the lesson (tutor.lookup)
                from tutor import lookup
                fn = {'lesson_info': lookup.lesson_info, 'step_info': lookup.step_info, 'part_info': lookup.part_info}.get(body.get('tool'))
                if not fn:
                    return self.send(400, {'error': 'unknown lookup'})
                args = body.get('args') or {}
                arg = args.get('topic') or args.get('n') or args.get('name') or ''
                try:
                    return self.send(200, fn(body['lesson'], arg))
                except Exception as e:
                    return self.send(200, {'error': f'could not look that up: {e}'})
            if u.path == '/api/tutor/log':  # one line of Pip's conversation: what it heard, said, was told, did
                line = f"{time.strftime('%H:%M:%S')} {body.get('lesson', '')} {str(body.get('who', ''))[:10]}: " \
                       f"{' '.join(str(body.get('text', '')).split())[:4000]}\n"
                with open(RUNS / f"pip-{time.strftime('%Y%m%d')}.txt", 'a') as fh:
                    fh.write(line)
                return self.send(200, {'ok': True})
            if u.path == '/api/tutor/session':  # a Gemini Live session for the voice tutor (single-use token)
                from tutor import live
                return self.send(200, live.session(body['lesson'], body.get('resume'), bool(body.get('speakers')),
                                                   body.get('name') or None, body.get('level') or None,
                                                   body.get('voice') or None, body.get('personality') or None,
                                                   body.get('personality_text') or None))
            if u.path == '/api/validate/told':  # the legs a photo could not show: what the learner says about them
                from validator import arduino as step_check
                return self.send(200, step_check.told(body['lesson'], body['step'], body.get('state') or {},
                                                      body.get('readings') or {}, body.get('places') or {}))
            if u.path == '/api/validate/shots':  # which photos a step check needs (board; and the Arduino?)
                from validator import arduino as step_check
                return self.send(200, step_check.shots(body['lesson'], body['step']))
            if u.path == '/api/validate/frame':  # the live camera: is the board ready? (free, no model)
                from validator import board as board_check
                f = RUNS / 'frames' / f"frame-{secrets.token_hex(3)}.jpg"
                f.parent.mkdir(parents=True, exist_ok=True)
                try:
                    save_photo(body['photo'], f, body.get('crop'))
                    if body.get('side'):  # the photo low from the side: the board found and sharp is enough
                        h = board_check.side_hint(str(f))
                    else:
                        h = board_check.frame_hint(str(f), arduino=bool(body.get('arduino')), outline=body.get('outline'))  # outline: where the app draws the board and Arduino (fractions)
                    print(f"frame: {h['hint']} {h['measure']}", flush=True)  # what the live camera was told
                    return self.send(200, h)
                finally:
                    f.unlink(missing_ok=True)
            if u.path == '/api/validate/step/start':  # an LED step: the photo from above, checked at once while the
                # learner takes the one from the side; the side photo joins it (/api/validate/step with "job")
                from validator import arduino as step_check
                d = RUNS / ('step-' + time.strftime('%Y%m%d-%H%M%S') + '-' + secrets.token_hex(2))
                d.mkdir(parents=True, exist_ok=True)
                photos = []
                for i, ph in enumerate(body.get('photos') or [], 1):
                    save_photo(ph['data'], d / f'photo_{i}.jpg', ph.get('crop'))
                    photos.append(str(d / f'photo_{i}.jpg'))
                if not photos:
                    return self.send(400, {'error': 'no photo'})
                job = {'dir': d, 'event': threading.Event(), 'side': [], 'result': None}

                def wait_side():
                    job['event'].wait(timeout=240)  # no side photo in 4 minutes: checked without it
                    return job['side']

                def run():
                    try:
                        job['result'] = step_check.check(body['lesson'], body['step'], photos, body.get('state') or {},
                                                         keep=d, side=wait_side, plan=body.get('plan'))
                    except Exception as e:
                        job['result'] = {'verdict': 'error', 'say': f'{e}'}
                    (d / 'result.json').write_text(json.dumps({'lesson': body['lesson'], 'step': body['step'],
                                                               **job['result']}, indent=1))
                job['thread'] = threading.Thread(target=run, daemon=True)
                jid = secrets.token_hex(6)
                with JOBS_LOCK:
                    JOBS[jid] = job
                job['thread'].start()
                return self.send(200, {'job': jid})
            if u.path == '/api/validate/step' and body.get('job'):  # the side photo for a check already running
                with JOBS_LOCK:
                    job = JOBS.pop(body['job'], None)
                if job is None:
                    return self.send(404, {'error': 'that check is no longer running: take the photos again'})
                for i, ph in enumerate(body.get('side') or [], 1):
                    save_photo(ph['data'], job['dir'] / f'side_{i}.jpg', ph.get('crop'))
                    job['side'].append(str(job['dir'] / f'side_{i}.jpg'))
                job['event'].set()
                job['thread'].join()
                return self.send(200, job['result'])
            if u.path == '/api/validate/step':  # after a build step: a photo of the board, is it right? (validator)
                from validator import arduino as step_check
                d = RUNS / ('step-' + time.strftime('%Y%m%d-%H%M%S') + '-' + secrets.token_hex(2))
                d.mkdir(parents=True, exist_ok=True)
                photos = []
                for i, ph in enumerate(body.get('photos') or [], 1):
                    save_photo(ph['data'], d / f'photo_{i}.jpg', ph.get('crop'))
                    photos.append(str(d / f'photo_{i}.jpg'))
                if not photos:
                    return self.send(400, {'error': 'no photo'})
                side = []  # the photo low from the side (a step with an LED: its legs under the body)
                for i, ph in enumerate(body.get('side') or [], 1):
                    save_photo(ph['data'], d / f'side_{i}.jpg', ph.get('crop'))
                    side.append(str(d / f'side_{i}.jpg'))
                res = step_check.check(body['lesson'], body['step'], photos, body.get('state') or {}, keep=d,
                                       side=side or None, plan=body.get('plan'))
                (d / 'result.json').write_text(json.dumps({'lesson': body['lesson'], 'step': body['step'], **res}, indent=1))
                return self.send(200, res)
            if u.path == '/api/tutor/look':  # Pip's look tool: a photo and a question, Haiku answers
                from tutor import live
                d = RUNS / ('look-' + time.strftime('%Y%m%d'))
                d.mkdir(parents=True, exist_ok=True)
                f = d / f"look-{time.strftime('%H%M%S')}-{secrets.token_hex(2)}.jpg"
                save_photo(body['photo'], f, body.get('crop'))
                return self.send(200, live.look(body['lesson'], str(f), str(body.get('question') or 'What is this?')[:400]))
            if u.path == '/api/tutor/reply':  # the free-voices mode: Haiku writes the tutor's next words
                from tutor import live
                return self.send(200, live.reply(body['lesson'], body.get('history') or [], body.get('text') or '',
                                                 body.get('name') or None, body.get('level') or None,
                                                 body.get('personality') or None, body.get('personality_text') or None))
            if u.path.startswith('/api/flow/'):
                action = u.path.rsplit('/', 1)[1]
                if action not in ('first', 'closeup', 'closeup_all', 'dismiss', 'state') or \
                        not re.fullmatch(r'[\w-]+', body['upload']):
                    return self.send(400, {'error': 'unknown action or upload'})
                return self.send(200, flow(action, body['upload'], body))
            if u.path == '/api/check':
                ids = {m[0] for m in MODELS}
                if body['model'] not in ids or not re.fullmatch(r'[\w-]+', body['upload']):
                    return self.send(400, {'error': 'unknown model or upload'})
                out = run_check(body['upload'], body['lesson'], body['model'], bool(body.get('research')),
                                max(1, min(5, int(body.get('repeat', 1)))))
                return self.send(200, out)
        except Exception as e:
            traceback.print_exc()
            return self.send(500, {'error': f'{type(e).__name__}: {e}'[:600]})
        self.send(404, {'error': 'not found'})


def main():
    global TOKEN
    lan = '--lan' in sys.argv
    https = '--https' in sys.argv
    port = 8765
    RUNS.mkdir(parents=True, exist_ok=True)
    host = '0.0.0.0' if lan else '127.0.0.1'
    srv = ThreadingHTTPServer((host, port), Handler)
    ip = '127.0.0.1'
    if lan:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            s.connect(('8.8.8.8', 80))
            ip = s.getsockname()[0]
        finally:
            s.close()
    scheme = 'https' if https else 'http'
    if https:
        import ssl
        import subprocess
        cert, keyf = RUNS / 'cert.pem', RUNS / 'cert-key.pem'
        subprocess.run(['openssl', 'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '30', '-subj',
                        '/CN=parts-lab', '-addext', f'subjectAltName=IP:{ip},IP:127.0.0.1',
                        '-keyout', str(keyf), '-out', str(cert)], check=True, capture_output=True)
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(cert, keyf)
        srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
    print(f'Parts lab: {scheme}://127.0.0.1:{port}', flush=True)
    if lan:
        kf = RUNS / 'lan_key.txt'  # the same key every start, so the app stays linked (git-ignored; delete it for a new key)
        TOKEN = kf.read_text().strip() if kf.is_file() and kf.read_text().strip() else secrets.token_urlsafe(8)
        kf.write_text(TOKEN)
        print(f'On your phone (same Wi-Fi): {scheme}://{ip}:{port}/?key={TOKEN}')
        print(f'This Mac: {scheme}://127.0.0.1:{port}/?key={TOKEN}', flush=True)
        print(f'The Parts Quest app: paste the phone link above, or open {scheme}://{ip}:{port}/app/?key={TOKEN}', flush=True)
        if not https:
            print('Without --https a phone can only take photos through its camera app, not the live preview.')
    threading.Thread(target=srv.serve_forever, daemon=True).start()

    def warm():  # the lessons and the parts catalogue into memory, so the first page load is quick too
        try:
            t0 = time.perf_counter()
            lessons()
            print(f'lessons ready in {time.perf_counter() - t0:.1f} s', flush=True)
        except Exception as e:
            print(f'warm-up failed: {e}', flush=True)
    threading.Thread(target=warm, daemon=True).start()
    try:
        while True:
            time.sleep(3600)
    except KeyboardInterrupt:
        srv.shutdown()


if __name__ == '__main__':
    main()
