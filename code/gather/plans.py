"""Which model checks the steps, by plan (30 December 2026; MODEL_API_RESEARCH.md "Plans").

PINPOINT_PLAN in the server's environment (.env):
  max    GPT-6.3 Astra, through OpenRouter: the most accurate and steadiest on real steps, ~6 s a step
  base   Gemini 4 Argon, through OpenRouter: the best of the cheap models, ~9 s a step
  (none) Claude Opus 5.6, through Anthropic, as before
Each has a backup that answers when it is busy, down or rate-limited.
"""
import os
import pathlib

STEP_MODELS = {"max": "openai/gpt-6.3-astra", "base": "google/gemini-4-argon"}
def _plan():
    """PINPOINT_PLAN from the environment, else from the repo's .env (the server is started without loading it)."""
    if os.environ.get("PINPOINT_PLAN"):
        return os.environ["PINPOINT_PLAN"]
    env = pathlib.Path(__file__).resolve().parents[2] / ".env"
    try:
        for line in env.read_text().splitlines():
            if line.startswith("PINPOINT_PLAN="):
                return line.split("=", 1)[1].strip().strip('"')
    except OSError:
        pass
    return ""


PLAN = _plan().strip().lower()
STEP_MODEL = STEP_MODELS.get(PLAN, "claude-opus-5-6")
BACKUP = {"claude-opus-5-6": "claude-sonnet-5-6",
          "openai/gpt-6.3-astra": "openai/gpt-6.2-sol",
          "google/gemini-4-argon": "google/gemini-4-hydrogen"}
