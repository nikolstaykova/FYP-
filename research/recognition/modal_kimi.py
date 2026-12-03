"""Kimi-VL on a rented GPU (Modal), to test a small open vision model against Opus on our labelled photos.

The model: moonshotai/Kimi-VL-A3B-Instruct (16B mixture of experts, 3B active per token), served by vLLM with an
OpenAI-style API (/v1/chat/completions). One L40S GPU (48 GB). It sleeps after 5 minutes without requests, so it only
costs while it is being used; the first start downloads the model (about 32 GB, kept in a Modal volume afterwards).
A key is required (KIMI_API_KEY in .env, the same value in the Modal secret "pinpoint-kimi-key"): the address is public.

    .venv-research/bin/modal secret create pinpoint-kimi-key API_KEY=<the key from .env>
    .venv-research/bin/modal deploy research/recognition/modal_kimi.py
    (the address it prints goes in .env as KIMI_URL)
"""
import modal

MODEL = "moonshotai/Kimi-VL-A3B-Instruct"
PORT = 8000

image = (
    modal.Image.debian_slim(python_version="3.12")
    .pip_install("vllm==0.10.1.1", "huggingface_hub[hf_transfer]==0.34.4")
    .env({"HF_HUB_ENABLE_HF_TRANSFER": "1"})
)
hf_cache = modal.Volume.from_name("pinpoint-hf-cache", create_if_missing=True)
vllm_cache = modal.Volume.from_name("pinpoint-vllm-cache", create_if_missing=True)

app = modal.App("pinpoint-kimi-vl")


@app.function(
    image=image,
    gpu="L40S",
    scaledown_window=5 * 60,  # asleep after 5 idle minutes: no cost
    timeout=60 * 60,
    volumes={"/root/.cache/huggingface": hf_cache, "/root/.cache/vllm": vllm_cache},
    secrets=[modal.Secret.from_name("pinpoint-kimi-key")],
)
@modal.concurrent(max_inputs=8)
@modal.web_server(port=PORT, startup_timeout=20 * 60)
def serve():
    import os
    import subprocess

    subprocess.Popen([
        "vllm", "serve", MODEL,
        "--trust-remote-code",
        "--host", "0.0.0.0", "--port", str(PORT),
        "--max-model-len", "32768",
        "--limit-mm-per-prompt", '{"image": 6}',
        "--api-key", os.environ["API_KEY"],
    ])
