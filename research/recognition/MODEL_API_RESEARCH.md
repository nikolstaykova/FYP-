# Model API research: Claude, GPT and Gemini, every test and which model does what (December 2026)

One place for the model tests run from 3 to 30 December 2026: what each test checks, how every model did, which
model is best overall, and which model each learner's key uses, with the reasons. The detail behind each number is in
`MODELS_AND_HOSTING.md` (sections 6-11), `MODEL_COMPARISON.md` (Kimi, Qwen) and `PHOTO_TUNING.md` (sections 22-24).

## Final: which company's model does what (decided 30 December 2026)

| Company (learner's key) | Job | Model | Why |
|---|---|---|---|
| **Anthropic** (also our hosted option today) | Step check (exactly where each part is) | **Claude Opus 5.6** | right on every pin and LED leg in 3 of 3 runs; the learner's choice; in the app now |
| Anthropic | Backup when Opus is busy or down | Claude Sonnet 5.6 | as accurate on pins and LED legs, half the price; answers automatically (in the app now) |
| Anthropic | Quick jobs (parts first look, finding the board) | Claude Haiku 5.5 | fast (~10 s a look) and cheap (0.15 cents) |
| Anthropic | Pip's voice | the phone's own speech, with Haiku | Claude has no voice model |
| **OpenAI** | Step check | **GPT-6.3 Astra** (default) | best of all: 14/18 real-step parts in 3 of 3 runs, 43/43 pins, ~7 s a step |
| OpenAI | Step check, cheaper choice in settings | GPT-6.2 Sol | fastest (5.5 s a step), about a quarter of the price, 41/43 pins |
| OpenAI | Backup | GPT-6.2 Sol | fast and cheap |
| OpenAI | Quick jobs | GPT-6 Luna | ~10 s a look, 0.11 cents (too inaccurate for checks: 28/43 pins) |
| OpenAI | Pip's voice | gpt-realtime-2.1-mini | OpenAI's light speech-to-speech model (connector to build) |
| **Google** | Step check | **Gemini 4 Argon** | 43/43 pins in 2 of 3 runs, 10/10 LED legs, ~8 s a step, ~22 cents a lesson; no newer Gemini better |
| Google | Backup | Gemini 4 Hydrogen | 42/43 pins, cheapest (Carbon may replace it after three runs) |
| Google | Quick jobs | Gemini 4 Hydrogen | most accurate quick look (45/50), slower than Haiku (~19 s) |
| Google | Pip's voice | Gemini Live | already Pip's voice |

Built so far: the Anthropic column. The per-key routing and the own-key setting are still to build.

## After the 30 December fixes: accuracy against price and wait

The fixes: the test now passes the LED side photo as the app does; the instructions no longer suggest the lesson's
column (a model copied it); a resistor's legs count in either order; the column numbering no longer goes 5 or 10 off;
and one wrong label was corrected (Fade step 4: GND and 29). Graphs:
https://claude.ai/artifact/HETsta3JspFFqZGzchEnKw

**Fair comparison** (every model on the same code with every fix, three runs each, every real-step run re-scored on
today's labels with one rule: `fair_rescore.py`):

| Model | Real steps right (3 runs) | Average wait / slowest | Price a lesson | Arduino pins | LED legs | Wire ends (39 photos, 3 runs) |
|---|---|---|---|---|---|---|
| **GPT-6.3 Astra** | **17 · 17 · 17 of 18 (94%)** | **6.1 s / 9 s** | ~82 cents | 43 · 43 · 43 | 10 · 10 · 10 | 31 · 30 (78%)* |
| Opus 5.6 | 17 · 16 · 16 (91%) | 13.9 s / 31 s | ~60 cents | 43 · 43 · 43 | 10 · 10 · 10 | **35 · 31 · 34 (85%)** |
| Sonnet 5.6 | 16 · 16 · 16 (89%) | 13.7 s / 31 s | ~32 cents | 43 · 43 · 43 | 10 · 10 · 10 | 31 · 32 · 32 (81%) |
| Gemini 4 Argon | 16 · 15 · 14 (83%) | 9.3 s / 29 s | **~25 cents** | 43 · 42 · 43 | 10 · 10 · 10 | 33 · 33 · 30 (82%) |
| GPT-6.2 Sol | 12 · 12 · 14 (70%) | **5.2 s / 8 s** | **~23 cents** | 41 · 42 · 42 | 10 · 10 · 9 | 31 · 29 · 29 (76%) |

\* Astra's third wire run was cut off by the OpenRouter credit, so its wire ends come from two runs.
Prices are the step checks of a ~7-step lesson, from each model's first run on new photos.

- **GPT-6.3 Astra is the most accurate on real steps and steady (17/18 every run), and the second fastest** (6.1 s,
  never above 9 s). It costs the most, and is weaker on the bare-board wire set (78%).
- **Opus 5.6 and Sonnet 5.6** are close behind on real steps (91%, 89%) and best on wire ends, but about twice as slow
  (~14 s a step, up to 31 s). Sonnet is half Opus's price.
- **Gemini 4 Argon** is the best of the cheap ones: 83% of real-step parts, near-perfect pins and LEDs, at ~25 cents a
  lesson, ~9 s a step (one slow step of 29 s).
- **GPT-6.2 Sol** is the fastest and cheapest, but the least accurate (70% of real-step parts).

## Plans: which model for which plan, and what it costs (proposal, 30 December 2026)

The idea: two paid plans, each built on the models that suit its price.

| Plan | Models | For | Proposed price |
|---|---|---|---|
| Free | Gemini (Argon) | trying the app | 3 lessons |
| **Base** | **Gemini 4 Argon** for the step check, Gemini for the rest (quick jobs, Pip's voice: Gemini Live) | most learners | **€9.99 a month** |
| **Max** | **GPT-6.3 Astra** for the step check (most accurate on real steps, ~6 s a step) | the best accuracy and the fastest checks | **€24.99 a month** (€19.99 to consider) |
| Yearly | the same | | two months free |

Why these models: on the fair comparison above, Argon is the best of the cheap models (83% of real-step parts,
near-perfect pins and LEDs, ~25 cents a lesson). Astra is the most accurate and steadiest on real steps (17/18 every
run) and among the fastest, but over three times Argon's price (~82 cents a lesson).

**What a subscriber earns us a month** (the profit graph on the page linked above, with inputs to change):

    kept   = price / (1 + VAT) x (1 - app store's cut)
    cost   = lessons a month x (step checks a lesson x (1 + retakes) + parts check + voice) x euro per dollar
    profit = subscribers x (kept - cost) - hosting a month

With the starting inputs (10 lessons a learner a month, VAT 23%, app store 15%, retakes +20%, parts check 1 cent, voice
a guess of 20 cents a lesson, $1 = €0.92, hosting €20 a month):

| Plan | Kept a month | Lessons cost | **Profit a subscriber a month** | Hosting paid from |
|---|---|---|---|---|
| Base (€9.99) | ~€6.90 | ~€4.70 | **~€2.20** | ~10 subscribers |
| Max (€24.99) | ~€17.27 | ~€10.98 | **~€6.28** | ~4 subscribers |

- **Profit depends most on how many lessons a learner does.** At 30 lessons a month both plans lose money on that
  learner, so a fair-use limit (about 30 lessons, or a cheaper model past 15) matters.
- **Two inputs are guesses until measured:** Pip's voice cost a lesson (it could be larger than the step checks) and
  the real lessons a learner does a month (from a small test group).
- The page with the graphs: https://claude.ai/artifact/HETsta3JspFFqZGzchEnKw

## What matters, in order (the learner's priorities)

1. **Many learners at once.**
2. **Speed: as close to real time as possible.** A model that is slow is dropped, however accurate.
3. **Accuracy, run after run.** A model must be right every time, not once: the Claude models were run three times;
   the others once, for orientation.
4. **Price.**

## The tests

| Test | What it checks | Size | How to run |
|---|---|---|---|
| **Arduino pins** | which pin socket a wire is in, from the header close-up (code labels each opening) | 43 clicked pins | `arduino_pin_eval2.py --rule new --model <m>` |
| **LED legs** | which two columns an LED's legs go into, from a photo from above and one from the side | 10 pairs | `led_pair_model.py --model=<m>` |
| **Wire ends** | which column each wire end is in on a bare board (code's geometry first, the model where code is unsure) | 14 photos | `wire_board_eval.py --geometry-first --model <m>` |
| **Real steps** | a whole step check, photo to verdict, on the learner's own lesson photos (Blink, Fade, 7-segment), scored against the learner's labels, timed | 10 steps, 18 parts | `step_replay.py --model <m>` |
| **Parts first look** | which lesson parts are in photos of whole kits (have / missing / check), each counted once | 9 kit photos, 50 parts | `kit_test.py --model <m>` |
| One-photo speed | one simple question about one photo | 1 photo | (smoke test) |

Notes on the tests:
- **Wire ends could not tell the models apart.** Every model scored 12-14 of 14, and the learner found the
  photos hard to label (some labels may be wrong). A drop seen on 30 Dec turned out to be in code, not the models:
  an overconfident geometry column and the test scoring a bare board's halves one way only. Both were fixed.
- **Real steps is the closest to a learner's experience,** but it is small (18 parts). One part either way is
  noise.
- **A bug invalidated the first real-step runs.** Until the fix on 30 Dec, those runs read with Opus 5.6 whatever
  model was named. Only the re-runs are listed here. Sonnet 5.6, Fable and Haiku have not been re-run on real steps.

## Every model, every test

Per-run scores are separated by "·". The real-step wait is the median per step; the price per lesson counts step
checks only, for about 7 steps.

### Claude (Anthropic): three runs each

| Model | Arduino pins (43) | LED legs (10) | Wire ends (14, after the fix) | Real steps | Parts first look (50) | Seconds per answer | Price in / out per 1M tokens |
|---|---|---|---|---|---|---|---|
| **Opus 5.6** | 43 · 43 · 43, and again 43 · 43 · 43 | 10 · 10 · 10 | 13 · 12 · 13 | **70%** (13, 13, 11 of 17-18) · ~13 s · slowest ~30 s · ~55 cents a lesson | - | ~9.4 | $4 / $20 |
| **Sonnet 5.6** | 43 · 43 · 43, and again 43 · 43 · 43 | 10 · 10 · 10 | 13 · 12 · 12 | not yet measured | - | ~10 | $2 / $10 |
| Fable 5.2 | 38 · 40 · 41 | 10 · 9 · 10 | 13 · 12 · 12 | not yet measured | - | **~7.7** | $8 / $40 |
| **Haiku 5.5** | 33 (one run) | 9 (one run) | 13 · 12 · 14 | - | 40/50 · 9.6 s · 0.15 cents a look | ~12 | $0.10 / $0.50 |
| Opus 5.5 (before) | 43 (Nov) | 10 (Nov) | 11-12 | - | - | ~11 | $4 / $20 |

### OpenAI (GPT): one run each, through OpenRouter

| Model | Arduino pins | LED legs | Wire ends* | Real steps | Parts first look | One photo |
|---|---|---|---|---|---|---|
| **GPT-6.3 Astra** | **43** | 10 | 12 | **14/18** · 6.7 s · slowest 13.5 s · ~80 cents a lesson | - | 5.1 s |
| **GPT-6.2 Sol** | 41 | 10 | 12 | 12/18 · **5.5 s** · slowest **7.8 s** · ~22 cents a lesson | 45/50 · 22.2 s · 2.4 cents | **1.9 s** |
| GPT-6 Luna | 28 | 8 | 12 | - | 37/50 · 10.5 s · 0.11 cents | wrong |

### Google (Gemini): one run each, through OpenRouter

| Model | Arduino pins | LED legs | Wire ends* | Real steps | Parts first look | One photo |
|---|---|---|---|---|---|---|
| **Gemini 4 Argon** | **43** | 10 | 12 | 13/18 · 7.9 s · slowest 10.1 s · ~22 cents a lesson | - | - |
| **Gemini 4 Hydrogen** | 42 | 10 | 12 | 12/18 · 11.2 s · slowest 17.4 s · ~17 cents a lesson | **45/50** · 18.8 s · 2.8 cents | 6.0 s |
| Gemini 3.8 Flash | - | 6 | 13 | - | - | 18.8 s (dropped: too slow) |

\* Measured before the wire fix, when Claude scored 11-13.

### Open models (3-4 December): one run each

| Model | Arduino pins | LED legs | Wire ends | Seconds per answer |
|---|---|---|---|---|
| Kimi k3.1-pro (Moonshot) | 35 | 9 | 10 | 20-24 |
| qwen4-max (Alibaba) | 24 | 7 | 9 | 14-28 |
| qwen3.8-max | 27 | 6 | 9 | 26-28 |
| qwen3.8-flash | 11 | 3 | 6 | 15-24 |

All four were less accurate than Claude, and none was faster on the real checks. They were not tested further.

## Three runs each: Opus 5.6, GPT-6.3 Astra, Gemini 4 Argon (30 December 2026)

| | **Opus 5.6** (Anthropic) | **GPT-6.3 Astra** (OpenAI) | **Gemini 4 Argon** (Google) |
|---|---|---|---|
| Arduino pins (43) | 43 · 43 · 43 | **43 · 43 · 43** | 43 · 42 · 43 |
| LED legs (10) | 10 · 10 · 10 | 10 · 10 · 10 | 10 · 10 · 10 |
| Real steps (18 parts) | 13 · 13 · 11 (of 17) | **14 · 14 · 14** | 13 · 10 · 13 |
| Real steps, worst run | 65% | **78%** | 56% |
| Average wait a step (per run) | 14.3 · 15.3 · 14.9 s | **7.1 · 6.8 · 6.6 s** | 8.1 · 11.9 · 8.2 s |
| Slowest step (per run) | 29 · 34 · 31 s | **14 · 13 · 11 s** | 10 · 27 · 11 s |
| Cost a step (new photos) | ~8 cents | ~12 cents | ~3 cents |
| Price a lesson (~7 steps) | ~55 cents | ~80 cents | ~22 cents |

(Astra's and Argon's repeat runs cost less than the first, because OpenRouter cached the same photos sent again.
A learner's photos are new each time, so the price uses the first run. The spend checked against the OpenRouter
balance: $6.21 for the two extra rounds.)

**The best of the three: GPT-6.3 Astra.**
- It is the most accurate on real steps, with the same score every run (14/18).
- It was perfect on every pin and every LED leg in every run.
- It is about twice as fast as Opus 5.6 (about 7 s a step against about 15 s), and its slowest step was never above
  14 s, against about 30 s for Opus.
- Its only drawback is price: about 45% more than Opus.

**Gemini 4 Argon** is the cheapest and, on a good run, fast and accurate. It is the least steady of the three: one
run of three was slower (a 27 s step), missed one pin, and got 10/18 on real steps.

**Opus 5.6** is as steady as Astra on pins and LED legs, but slightly less accurate on real steps and the slowest.

Best per company: Anthropic Opus 5.6 (or Sonnet 5.6), OpenAI GPT-6.3 Astra, Google Gemini 4 Argon.

### GPT-6.2 Sol, three runs (30 Dec): the cheapest good fallback?

| | **GPT-6.2 Sol** | **Gemini 4 Argon** | *GPT-6.3 Astra* | *Opus 5.6* |
|---|---|---|---|---|
| Arduino pins (43) | 41 · 42 · 42 | 43 · 42 · 43 | 43 · 43 · 43 | 43 · 43 · 43 |
| LED legs (10) | 10 · 10 · 9 | 10 · 10 · 10 | 10 · 10 · 10 | 10 · 10 · 10 |
| Real steps (of 18) | 12 · 11 · 12 | 13 · 10 · 13 | 14 · 14 · 14 | 13 · 13 · 11 |
| Average wait a step | **5.7 · 6.8 · 4.9 s** | 8.1 · 11.9 · 8.2 s | 7.1 · 6.8 · 6.6 s | ~15 s |
| Slowest step | **8 · 10 · 7 s** | 10 · 27 · 11 s | 14 · 13 · 11 s | ~30 s |
| Price a lesson | ~22 cents | ~22 cents | ~80 cents | ~55 cents |

- **Sol is the fastest and the steadiest on speed** (never above 10 s).
- **Sol is slightly less accurate than Argon.** Sol misses 1-2 pins every run (one socket off) and one LED in one
  run. Argon was perfect on pins and LEDs in 2 of 3 runs, but once slow (27 s) and once weak on real steps (10/18).
- **For the fallback**, which gets only the unsure and new parts, accuracy matters more than a second or two. On a
  small one-part question both should answer in a few seconds. Argon is the more accurate; Sol is the faster and
  steadier.

### Other Google models (30 Dec, one run each): is there a better one for a Google key?

| Model (price in / out) | Real steps | Median / slowest step | LED legs | Arduino pins |
|---|---|---|---|---|
| Gemini 4 Argon ($4 / $20; three runs) | 13 · 10 · 13 of 18 | 8.1 / 10-27 s | 10 · 10 · 10 | 43 · 42 · 43 |
| Gemini 4 Neon ($3 / $15) | **14/17** | 20.3 / 31.5 s (too slow) | 9 | 43 |
| Gemini 4 Carbon ($4 / $20) | 13/18 | 8.3 / 11.0 s | 10 | 42 |
| Gemini Helium ($1.50 / $7.50, newest) | 11/18 | 8.7 / 11.8 s | 10 | 39 |

No clearly better Google model. Neon is the most accurate on real steps, but it waits about 20 s a step, slower
than Opus, so it is out on speed. Carbon is about the same as Argon (one run). Helium is cheaper, but missed 4 pins.
Argon stays the Google pick. Carbon could be its backup, if three runs of Carbon hold up; for now the backup is
Hydrogen.

## Which model performs best overall

**For the step check** (the job that matters most: exactly where each part is):

| | Most accurate | Fastest | Best value |
|---|---|---|---|
| Model | GPT-6.3 Astra, Opus 5.6, Sonnet 5.6, Gemini 4 Argon (all 43/43 pins, 10/10 LED legs) | GPT-6.2 Sol (5.5 s a step, never above 8 s) | Gemini 4 Argon (all pins, 7.9 s, ~22 cents a lesson) |

- **Best overall: GPT-6.3 Astra.** It was perfect on pins and LED legs, best on real steps (14/18) and
  second-fastest (6.7 s). It is also the most expensive (~80 cents a lesson).
- **Best for the price: Gemini 4 Argon.** It was perfect on pins and LED legs, and as good as Opus on real steps.
  It is about 40% faster than Opus, its slowest step was 10 s, and it costs ~22 cents a lesson.
- **Fastest: GPT-6.2 Sol.** It is the closest to real time, but it put 2 of 43 pins one socket off.
- **Most proven: Opus 5.6 and Sonnet 5.6.** They are the only models right on every run of three, but on real steps
  Opus was the slowest of the finalists (~13 s, up to ~30 s).
- **Caution:** Astra, Argon and Sol ran once, through OpenRouter. Before relying on them, run them three times
  each, as for Claude, and time them with a direct Google or OpenAI key.

**For the quick job** (the parts first look):
- Haiku 5.5 and GPT-6 Luna are the fast, cheap pair: about 10 s and well under 1 cent a look.
- Gemini 4 Hydrogen and GPT-6.2 Sol name more parts right (45/50 against 37-40), but take about twice as long and
  cost about 20 times more.
- No fast Gemini was found for this job.

## The line-up per key (decided 30 December 2026)

| Job | Claude key (and our own hosted option now) | Gemini key | OpenAI key |
|---|---|---|---|
| **Step check** | **Opus 5.6** | **Gemini 4 Argon** | **GPT-6.3 Astra** by default; the learner can switch to **GPT-6.2 Sol** in settings |
| **Backup** (main model busy or down) | Sonnet 5.6 | Gemini 4 Hydrogen | GPT-6.2 Sol |
| **Quick jobs** (parts first look, finding the board) | Haiku 5.5 | Gemini 4 Hydrogen | GPT-6 Luna |
| **Pip's voice** | the phone's own speech, with Haiku (Claude has no voice model) | Gemini Live | gpt-realtime-2.1-mini |

### Why

- **Claude: Opus 5.6, backup Sonnet 5.6.**
  - Both were right on every pin and every LED leg in all three runs, including after the per-part change.
  - Opus 5.6 is the learner's choice for the main model.
  - Sonnet 5.6 is just as accurate and half the price, so it is the natural backup.
  - In the app now: Sonnet answers automatically when Opus is busy, down or rate-limited (tested).
  - Haiku stays on the quick jobs, because it is fast and cheap. It is not used for "exactly where": it missed 10 of
    43 pins.
  - Fable 5.2 is the fastest Claude, but it missed 2-5 pins on every run. Not used.
- **Gemini: Argon, backup Hydrogen.**
  - Argon got every pin and LED leg right, and was fast and steady on real steps (never above 10 s).
  - Hydrogen was close (42/43 pins) and the cheapest, so it is the backup.
  - Hydrogen is also the most accurate quick model we found (45/50), but it is slower than Haiku.
  - Gemini Live already runs Pip's voice.
- **OpenAI: Astra by default, Sol as the cheaper choice.**
  - Astra was the most accurate on real steps, perfect on pins, and fast.
  - Sol costs about a quarter as much and is the fastest of all, but less accurate (41/43 pins, 12/18 parts).
  - So the learner chooses: the settings screen should say "more accurate" against "about a quarter of the price".
  - Sol is also the backup.
  - Luna is too inaccurate for checks (28/43 pins), but fast and cheap enough for the parts first look.
  - Voice: OpenAI's light realtime model. It needs a new connector, since our code only has Gemini Live.

## What the tests also taught us

- **Most of a step check's wait is the model's hidden thinking.** On a hard step, about 1,650 of 1,800 tokens are
  thinking. Thinking cannot be turned off on the current Claude models, and "low" is the least effort.
  - Asking one small question per part, all at the same time, made a step 3.5-4.6 s faster on Opus 5.6.
  - Accuracy stayed the same: 70% of parts, against 66-67% with one question for everything.
- **About 30% of real-step parts are still read wrong by every model.** The misses:
  - an LED leg hidden under the LED's body with no side photo;
  - a pin one socket off;
  - a few wrong answers given as sure. These are the worst kind, since the check does not ask about them.

  This, not the choice of model, is the next big gain. Code could find what is new since the last photo, so the
  model only confirms.

## Still to do

1. Done for Astra and Argon (three runs, above). Still to do: Sol three times, and all of them timed with a direct key (not OpenRouter).
2. Measure Sonnet 5.6 on the real steps. If it is as fast as Argon or Sol, it could become Claude's main model.
3. Build the per-key routing and the own-key setting (`MODELS_AND_HOSTING.md` section 5), and the OpenAI voice
   connector.
4. Move the other Opus jobs (the parts describer, and the second looks for close-ups and resistors) from 5.5 to 5.6,
   after testing.
