"""Claude through the Anthropic API: one call with photos, answer as JSON. Used by the gather flow
(gather.gather_flow).

Needs ANTHROPIC_API_KEY in the environment or in .env at the project root.
Prices per 1M tokens (in / out), Anthropic API, read 3 Nov 2026.
"""
import base64
import json
import os
import pathlib
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
PRICES = {"claude-haiku-5-5": (0.10, 0.50), "claude-sonnet-5-5": (2.00, 10.00), "claude-opus-5-5": (4.00, 20.00),
          # 30 Dec 2026, as listed (OpenRouter's list of Anthropic's prices)
          "claude-sonnet-5-6": (2.00, 10.00), "claude-opus-5-6": (4.00, 20.00), "claude-fable-5-2": (8.00, 40.00)}
_client = None


def api_key():
    k = os.environ.get("ANTHROPIC_API_KEY")
    if not k and (ROOT / ".env").exists():
        for line in (ROOT / ".env").read_text().splitlines():
            if line.startswith("ANTHROPIC_API_KEY="):
                k = line.split("=", 1)[1].strip().strip("\"'")
    return k or None


def client():
    global _client
    if _client is None:
        import anthropic
        if not api_key():
            raise RuntimeError("ANTHROPIC_API_KEY is not set (add it to .env)")
        _client = anthropic.Anthropic(api_key=api_key(), timeout=600, max_retries=3)
    return _client


# The first look sends photos at this long edge and JPEG quality: the best setting for the learner's own photos in
# the 10-run test (CHECKER.md §3.7: 94% the same as Opus, 0.19¢ a check, 7% cheaper than 1024 px). Close-ups and
# Opus's second look keep the full photo.
FIRST_EDGE, FIRST_QUALITY = 768, 35


def shrink(path, edge=FIRST_EDGE, q=FIRST_QUALITY):
    """The photo as (bytes, media type), long edge at most `edge` px (never enlarged), JPEG at quality q.
    Falls back to the file as it is when Pillow is missing or the image cannot be read."""
    raw = pathlib.Path(path).read_bytes()
    try:
        import io
        from PIL import Image, ImageOps
        im = ImageOps.exif_transpose(Image.open(io.BytesIO(raw))).convert("RGB")
    except Exception:
        return raw, media_type(path)
    if max(im.size) > edge:
        s = edge / max(im.size)
        im = im.resize((round(im.size[0] * s), round(im.size[1] * s)), Image.LANCZOS)
    buf = io.BytesIO()
    im.save(buf, "JPEG", quality=q)
    return buf.getvalue(), "image/jpeg"


def media_type(path):
    p = str(path).lower()
    return "image/png" if p.endswith(".png") else "image/webp" if p.endswith(".webp") else "image/jpeg"


# Kimi (Moonshot), for comparing an open model with Claude on the same checks (3 Dec 2026): an OpenAI-style API.
# MOONSHOT_API_KEY in .env. Prices per 1M tokens (in / out): filled in when measured against the account's bill.
MOONSHOT_URL = "https://api.moonshot.ai/v1/chat/completions"
KIMI_PRICES = {}


def _env(name):
    k = os.environ.get(name)
    if not k and (ROOT / ".env").exists():
        for line in (ROOT / ".env").read_text().splitlines():
            if line.startswith(name + "="):
                k = line.split("=", 1)[1].strip().strip("\"'")
    return k or None


def ask_kimi(model, images, text, max_tokens=16000, effort="low"):
    """The same call as ask(), to a Kimi model (OpenAI-style chat completions, images inline as data URLs)."""
    import urllib.request
    key = _env("MOONSHOT_API_KEY")
    if not key:
        raise RuntimeError("MOONSHOT_API_KEY is not set (add it to .env)")
    content = []
    for i, (b, mt) in enumerate(images, 1):
        content += [{"type": "text", "text": f"Photo {i}:"},
                    {"type": "image_url", "image_url": {"url": f"data:{mt};base64,{base64.b64encode(b).decode()}"}}]
    content.append({"type": "text", "text": text})
    # the K3 models always think first (it cannot be turned off: 3 Dec, 2000 tokens of thinking and no answer);
    # reasoning_effort low / high / max (max by default), and room for the answer after it
    body = {"model": model, "max_tokens": max(max_tokens, 16000), "reasoning_effort": effort if effort in ("low", "high", "max") else "low",
            "messages": [{"role": "user", "content": content}]}
    req = urllib.request.Request(MOONSHOT_URL, data=json.dumps(body).encode(),
                                 headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"})
    t0 = time.perf_counter()
    for attempt in range(4):
        try:
            r = json.loads(urllib.request.urlopen(req, timeout=600).read())
            break
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503) and attempt < 3:
                time.sleep(2 ** attempt * 3)
                continue
            raise RuntimeError(f"Kimi API {e.code}: {e.read()[:300]!r}")
    secs = time.perf_counter() - t0
    msg = r["choices"][0]["message"]
    out = msg.get("content") or ""
    u = r.get("usage") or {}
    tin, tout = u.get("prompt_tokens", 0), u.get("completion_tokens", 0)
    pin, pout = KIMI_PRICES.get(model, (0, 0))
    return out, {"model": model, "tokens_in": tin, "tokens_out": tout, "stop_reason": r["choices"][0].get("finish_reason"),
                 "cost_usd": round((tin * pin + tout * pout) / 1e6, 6), "seconds": round(secs, 1)}, secs


# Qwen (Alibaba Cloud Model Studio) through its Anthropic-style endpoint, for comparing open models with Claude
# (4 Dec 2026): QWEN_API_KEY in .env; QWEN_BASE_URL in .env (the learner's token plan:
# https://token-plan.maas.qwencloudapi.com/apps/anthropic), else the Singapore pay-as-you-go address below.
QWEN_BASE_URL = "https://ap-southeast-1.maas.qwencloudapi.com/apps/anthropic"
_qwen = None


def qwen_client():
    global _qwen
    if _qwen is None:
        import anthropic
        key = _env("QWEN_API_KEY")
        if not key:
            raise RuntimeError("QWEN_API_KEY is not set (add it to .env)")
        _qwen = anthropic.Anthropic(api_key=key, base_url=_env("QWEN_BASE_URL") or QWEN_BASE_URL, timeout=600, max_retries=3)
    return _qwen


def ask_qwen(model, images, text, max_tokens=16000):
    """The same call as ask(), to a Qwen model that reads photos (on the token plan: qwen4-max, qwen3.8-max,
    qwen3.8-flash, qwen3.7-plus) on the Anthropic-style API."""
    content = []
    for i, (b, mt) in enumerate(images, 1):
        content += [{"type": "text", "text": f"Photo {i}:"},
                    {"type": "image", "source": {"type": "base64", "media_type": mt, "data": base64.b64encode(b).decode()}}]
    content.append({"type": "text", "text": text})
    t0 = time.perf_counter()
    # thinking off: the answer in 2-4 s (4 Dec: with it on, 30 s and the tokens spent before any answer)
    r = qwen_client().messages.create(model=model, max_tokens=min(max_tokens, 8192), thinking={"type": "disabled"},
                                      messages=[{"role": "user", "content": content}])
    secs = time.perf_counter() - t0
    out = "".join(getattr(b, "text", "") for b in r.content if getattr(b, "type", "") == "text")
    tin, tout = r.usage.input_tokens, r.usage.output_tokens
    return out, {"model": model, "tokens_in": tin, "tokens_out": tout, "stop_reason": r.stop_reason,
                 "cost_usd": 0, "seconds": round(secs, 1)}, secs


# Open models through OpenRouter (one account for many: Qwen3-VL, GLM-4.6V, Gemma, Nemotron...), for comparing
# with Claude (16 Dec 2026): OPENROUTER_API_KEY in .env; a model named "<maker>/<model>" goes there.
OPENROUTER_URL = "https://openrouter.ai/api/v1/chat/completions"


NVIDIA_URL = "https://integrate.api.nvidia.com/v1/chat/completions"


def ask_openrouter(model, images, text, max_tokens=16000):
    """The same call as ask(), to an open model on OpenRouter (OpenAI-style, photos inline as data URLs).
    A model named nim:<maker>/<model> goes to NVIDIA's hosted models instead (build.nvidia.com, NVIDIA_API_KEY)."""
    import urllib.request
    nim = str(model).startswith("nim:")
    if nim:
        model = model[4:]
    key = _env("NVIDIA_API_KEY" if nim else "OPENROUTER_API_KEY")
    if not key:
        raise RuntimeError(("NVIDIA_API_KEY" if nim else "OPENROUTER_API_KEY") + " is not set (add it to .env)")
    content = []
    for i, (b, mt) in enumerate(images, 1):
        content += [{"type": "text", "text": f"Photo {i}:"},
                    {"type": "image_url", "image_url": {"url": f"data:{mt};base64,{base64.b64encode(b).decode()}"}}]
    content.append({"type": "text", "text": text})
    cap = int(os.environ.get("OPENROUTER_MAX_TOKENS", "8000"))  # lower on a small balance: each request reserves it
    body = {"model": model, "max_tokens": min(max_tokens, cap), "messages": [{"role": "user", "content": content}],
            "reasoning": {"effort": "low", "exclude": True}}  # a thinking model thinks little (Kimi and Qwen: 4 Dec)
    if nim:
        body.pop("reasoning")
    req = urllib.request.Request(NVIDIA_URL if nim else OPENROUTER_URL, data=json.dumps(body).encode(),
                                 headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"})
    t0 = time.perf_counter()
    for attempt in range(4):
        try:
            r = json.loads(urllib.request.urlopen(req, timeout=600).read())
            if "choices" not in r:
                raise RuntimeError(f"OpenRouter: {str(r)[:300]}")
            break
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503) and attempt < 3:
                time.sleep(2 ** attempt * 3)
                continue
            raise RuntimeError(f"OpenRouter {e.code}: {e.read()[:300]!r}")
    secs = time.perf_counter() - t0
    out = r["choices"][0]["message"].get("content") or ""
    u = r.get("usage") or {}
    if nim and "</think>" in out:  # NVIDIA's reasoning models write their thinking first
        out = out.split("</think>")[-1]
    return out, {"model": ("nim:" if nim else "") + model, "tokens_in": u.get("prompt_tokens", 0), "tokens_out": u.get("completion_tokens", 0),
                 "stop_reason": r["choices"][0].get("finish_reason"), "cost_usd": round(float(u.get("cost") or 0), 6),
                 "seconds": round(secs, 1)}, secs


# 30 Dec 2026: three runs each, Opus 5.6 and Sonnet 5.6 both 43/43 pins and 10/10 LED legs every time
from gather.plans import STEP_MODEL, BACKUP  # noqa: E402,F401  (by plan: gather/plans.py)


def ask(model, images, text, max_tokens=16000, effort="low"):
    """images: (bytes, media type) pairs, numbered "Photo 1", "Photo 2"... in the order given.
    Returns (answer text, usage with cost, seconds). A model named kimi-... goes to Moonshot (ask_kimi), qwen-... to
    Alibaba Cloud (ask_qwen)."""
    if str(model).startswith("kimi"):
        return ask_kimi(model, images, text, max_tokens, effort)
    if "/" in str(model):  # "<maker>/<model>": a model on OpenRouter ("nim:<maker>/<model>": on NVIDIA's)
        try:
            return ask_openrouter(model, images, text, max_tokens)
        except RuntimeError as e:
            # busy, down or out of reach: the same question to the plan's backup (Astra -> Sol, Argon -> Hydrogen);
            # a refused request of ours (400, 401, 402 out of credit) is not retried
            backup = BACKUP.get(model)
            busy = any(f"OpenRouter {c}" in str(e) for c in (429, 500, 502, 503, 504)) or "timed out" in str(e)
            if not backup or not busy:
                raise
            print(f"{model} failed ({str(e)[:40]}): asking {backup}")
            return ask_openrouter(backup, images, text, max_tokens)
    if str(model).startswith("qwen"):
        return ask_qwen(model, images, text, max_tokens)
    content = []
    for i, (b, mt) in enumerate(images, 1):
        content += [{"type": "text", "text": f"Photo {i}:"},
                    {"type": "image", "source": {"type": "base64", "media_type": mt, "data": base64.b64encode(b).decode()}}]
    content.append({"type": "text", "text": text})
    t0 = time.perf_counter()
    try:
        r = client().messages.create(model=model, max_tokens=max_tokens, output_config={"effort": effort},
                                     messages=[{"role": "user", "content": content}])
    except Exception as e:
        # busy, down or unreachable: the same question to the backup model (Opus 5.6 -> Sonnet 5.6, as accurate on
        # the step-check tests, 30 Dec). A bad request (our mistake) is not retried.
        backup = BACKUP.get(model)
        status = getattr(e, "status_code", None)
        if not backup or (status is not None and status < 500 and status != 429):
            raise
        print(f"{model} failed ({status or type(e).__name__}): asking {backup}")
        model = backup
        r = client().messages.create(model=model, max_tokens=max_tokens, output_config={"effort": effort},
                                     messages=[{"role": "user", "content": content}])
    secs = time.perf_counter() - t0
    out = "".join(b.text for b in r.content if b.type == "text")
    tin, tout = r.usage.input_tokens, r.usage.output_tokens
    pin, pout = PRICES.get(model, (0, 0))
    return out, {"model": model, "tokens_in": tin, "tokens_out": tout, "stop_reason": r.stop_reason,
                 "cost_usd": round((tin * pin + tout * pout) / 1e6, 6), "seconds": round(secs, 1)}, secs


def json_objects(text):
    """The "objects" list from a JSON answer (tolerates text around the JSON); [] when there is none."""
    i, j = text.find("{"), text.rfind("}")
    try:
        objs = json.loads(text[i:j + 1]).get("objects", [])
    except (ValueError, AttributeError):
        return []
    return [o for o in objs if isinstance(o, dict)]


# ---- zoom: the part a check is about, cut from the full-size photo and enlarged ---------------------------------
FIND = """Find {what} in this photo. Give ONE box around it with a small margin, coordinates from 0 to 1000 across the
image (x, left to right) and down it (y, top to bottom). If it is not in the photo, give an empty list.
Answer ONLY with JSON: {{"box": [x0, y0, x1, y1]}}"""


def zoom(photo, what, edge=1600, colour=False, finder="claude-haiku-5-5"):
    """The part `what` in the photo, cut from the FULL-size photo, enlarged to `edge` px and sharpened (small parts
    get many more pixels than in the whole photo: the step check's columns went from 60% to 80-90% read right).
    colour: also balance the colours from the brightest areas (warm indoor light turns a resistor's red bands brown).
    A quick look by `finder` finds the box (about 0.05 cents). Returns ((jpeg bytes, media type) or None, cost)."""
    import io
    from PIL import Image, ImageFilter, ImageOps
    out, st, _ = ask(finder, [shrink(photo, 1600, 85)], FIND.format(what=what), max_tokens=2500, effort="low")
    cost = st.get("cost_usd") or 0
    i, j = out.find("{"), out.rfind("}")
    try:
        x0, y0, x1, y1 = [float(v) / 1000 for v in json.loads(out[i:j + 1])["box"]]
    except Exception:
        return None, cost
    im = ImageOps.exif_transpose(Image.open(photo)).convert("RGB")
    W, H = im.size
    x0, x1, y0, y1 = x0 * W, x1 * W, y0 * H, y1 * H
    if x1 - x0 < 8 or y1 - y0 < 8:
        return None, cost
    mx, my = 0.15 * (x1 - x0) + 0.02 * W, 0.15 * (y1 - y0) + 0.02 * H  # a margin: the box is only roughly right
    c = im.crop((int(max(0, x0 - mx)), int(max(0, y0 - my)), int(min(W, x1 + mx)), int(min(H, y1 + my))))
    return enlarge(c, edge, colour), cost


def enlarge(c, edge=1600, colour=False):
    """A cut-out (PIL image, or a file path) enlarged to `edge` px, colours balanced if asked, sharpened: (jpeg bytes,
    media type)."""
    import io
    from PIL import Image, ImageFilter, ImageOps
    if not hasattr(c, "size"):
        c = ImageOps.exif_transpose(Image.open(c)).convert("RGB")
    s = edge / max(c.size)
    if s > 1:
        c = c.resize((round(c.width * s), round(c.height * s)), Image.LANCZOS)
    if colour:
        import numpy as np
        a = np.asarray(c).astype(float)
        white = np.percentile(a.reshape(-1, 3), 97, axis=0)  # the brightest areas are white or grey: make them so
        a = np.clip(a * (white.mean() / np.maximum(white, 1)), 0, 255)
        c = Image.fromarray(a.astype("uint8"))
    c = c.filter(ImageFilter.UnsharpMask(radius=2, percent=80, threshold=2))
    buf = io.BytesIO()
    c.save(buf, "JPEG", quality=92)
    return buf.getvalue(), "image/jpeg"

