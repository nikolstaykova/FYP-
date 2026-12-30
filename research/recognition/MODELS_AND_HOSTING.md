# Models and hosting: what runs where, and how to serve many learners (30 December 2026)

(Every API model test and the choice per key: `MODEL_API_RESEARCH.md`. Our own hosted open model: `MODEL_HOSTING_RESEARCH.md`.)

What the learner asked: should we host our own model, which one, and pay for a subscription? Price is not the only
concern. In order of importance:

1. **Many people using it at the same time**
2. **Response speed**
3. **Accuracy**
4. **Price**

(A fast answer that is wrong is worse than a slow right one: the learner trusts it and wires the circuit wrong. So
speed counts once accuracy is good enough.) The measurements behind this are in `MODEL_COMPARISON.md` (Opus, Kimi,
Qwen on the labelled photos) and `PHOTO_TUNING.md` (sections 20-24).

## 1. Which model is used where now

(Updated 30 Dec: the step check and the LED side photo moved from Opus 5.5 to Opus 5.6 with Sonnet 5.6 as backup.
The other jobs that use Opus still use Opus 5.5 until they are tested on 5.6.)

| Task | Model | Where in the code | How it performs (measured) |
|---|---|---|---|
| **Parts check, first look** (what is on the table) | Claude **Haiku** | `gather/gather_flow.py` FIRST | about 6.5 s a look; Haiku names the parts well, reads resistor bands poorly |
| **Resistor bands** | code finds the bands, **Haiku** names their colours, **Opus** when Haiku is unsure | `gather/resistor.py` | needs a close-up on white paper; 3 Dec: Haiku read 270 Ω as 2.7 kΩ, Opus right (4 s) |
| **Parts close-up** (a question the check asked) | **Haiku**, then **Opus** once if still unsure | `gather/gather_flow.py`, server `answer_closeup` | 5-12 s Haiku, 3-4 s Opus |
| **LEGO piece cards** | **Haiku**, **Opus** once | `gather/gather.py` CARD_FIRST / CARD_SECOND | |
| **A board the database lacks** (describe its pins) | **Opus** | `gather/gather.py` DESCRIBER | |
| **Step check** (is each leg and wire in the right place) | **Opus 5.6**, **Sonnet 5.6** when Opus is busy or down (code's geometry first; one small question per part, all at once) | `validator/arduino.py` FIRST, `gather_vlm.BACKUP` | from 30 Dec: about 15 s a real step on average (was 18-20 s); pins 43/43 and LED legs 10/10 in every run, wires 12-13/14, 70% of real-step parts (section 8) |
| **Finding the board and Arduino in a step photo** | **Haiku** (only when code cannot) | `validator/arduino.py` FINDER, `gather_vlm.zoom` | about 6 s; skipped when code finds both (2 Dec) |
| **The LED's legs from the side photo** | **Opus 5.6** (backup Sonnet 5.6) | `validator/led_side.py` | 10/10 in three runs, about 6 s (runs alongside the main read) |
| **A new board's reference from the web** | **Opus** | `validator/board_ref_web.py` | every pin within 0.22 of an opening on 5 boards |
| **Pip, the voice tutor** | Google **Gemini Live** (speech to speech) | `tutor/live.py` MODEL | capped at €4 a lesson |
| **Pip's free mode, and its "look" tool** | **Haiku** | `tutor/live.py` | |
| **Making an Arduino lesson from a link** | **Sonnet** (default) | `graph/lessons.py` | about 3-6 minutes, 13-25¢ a lesson |
| **Making a LEGO lesson** | **Opus** | `graph/lego_3d/lesson.py` (chosen in R28) | |
| **Part cards** (descriptions, facts) | **Sonnet** | `graph/parts` ("drafted_by") | |

Cost in use: a step check about 5-8¢ (Opus), a parts check about 5¢ (Haiku, with Opus for an unsure close-up),
so roughly 50¢-$1 a lesson, plus Pip's voice. Lessons and cards are made once, not per learner.

The rule of thumb that came out of the tests: **Haiku to find and name things, Opus to judge exactly where things are**
(which column, which pin). Every cheaper or open model tried for the "exactly where" part was clearly worse.

## 2. Ways to run the "exactly where" model

| | **Claude through the API (now)** | **Open model, someone else's servers, pay per request** (OpenRouter) | **Our own open model, serverless GPU** (Modal, RunPod...) | **Our own GPU, always on** |
|---|---|---|---|---|
| **1. Many at once** | strong: Anthropic serves many requests in parallel; the limit is our account's per-minute allowance (rises with use, or on request) | depends on the provider | one GPU serves about 8-30 at once; more start automatically, each after a cold start | fixed: one GPU's worth |
| **2. Speed** | 7-14 s a check (it writes a lot) | depends on their servers (to measure) | 1-3 s an answer when warm; a **cold start of about 30 s - 2 min** after idling | 1-3 s, always |
| **3. Accuracy** | **best measured** | as the model (none tested has matched Opus yet) | as the model | as the model |
| **4. Price** | 5-8¢ a check; nothing when idle | very low (e.g. Qwen3-VL 8B about 0.15¢ a check) | only while running: about 35-45¢ a lesson on a mid GPU ($0.80-1.10/h), 80¢ on an L40S ($1.95/h) | about €150-200 a month (server) or $600-1,400 a month (cloud GPU kept on) |

**The cold start, and how to hide it.** A serverless GPU switches on with the first request and loads the model
(about 30 s - 2 min for an 8B model). Start it when a learner **opens a lesson**, not at their first check: they
spend minutes gathering parts first, so it is warm by the first photo; it switches off a few minutes after the lesson.
`modal_kimi.py` already sleeps after 5 idle minutes.

**Our own server is a bottleneck too, whichever model.** The image work (straightening the board, the Arduino overlay)
runs on our server: four checks at once were each about 1.5x slower (PHOTO_TUNING 20.1). For many learners the server
needs more cores (the Hetzner machine) and the image work in separate processes.

## 3. Letting learners use their own key ("bring your own key")

The idea (the learner): each user enters their own Anthropic, OpenAI (ChatGPT), Google... key, and the app decides
which request goes to which model on **their** account.

**A subscription is not a key.** Claude Pro or ChatGPT Plus (the monthly chat subscriptions) do not give access to
the API that an app calls. A user would need an **API key** from the provider's developer console, paid per use on
their own account. This should be said plainly in the app.

**What it would change:**
- **Many at once (priority 1): better.** Each user's requests count against their own account's limits, not ours.
- **Speed (2):** the same per model.
- **Accuracy (3): only Claude is measured.** The prompts, geometry and checks are tuned on Opus and Haiku. Another
  provider's models would need the same labelled tests first (the harness runs any model by name:
  `gather/gather_vlm.ask` routes `claude-...`, `kimi-...`, `qwen...`, and `maker/model` through OpenRouter).
- **Price (4):** moves to the user.

**How it would work:** a table per task ("find the parts", "read the bands", "judge the step", "describe a new board")
says which model to use for each provider, the one measured best for that task; the user picks their provider and
pastes their key once.

**The key's safety (a decision to make):** the project's rule so far is that **the app holds no keys**. With own keys,
a user's key must live somewhere: on their phone (sent with each request over HTTPS, never logged or stored on our
server), or stored on our server encrypted. The first is simpler and keeps us from holding anyone's key; either way the
rule changes, so it needs a deliberate choice.

**Suggested shape:** our own Claude key stays the default, so the app works out of the box; "use my own key" is an
optional setting for heavy users, classes, or anyone who wants their own billing.

## 4. Recommendation

1. **Now: keep Claude through the API.** It is the only accurate option measured, it handles many users at once, and
   it costs nothing when idle. No subscriptions: the Qwen token plan and the Kimi credit did not give an accurate
   enough model (cancel any automatic renewal).
2. **Speed, without losing accuracy:** code answers by itself when it is sure; shorter answers from Opus; a faster
   model first with Opus only for the unsure cases; code finding what is new since the last photo.
3. **Finish the open-model test** (about $5 on OpenRouter: Qwen3-VL 235B and 8B, GLM-4.6V, Gemma 4, Nemotron),
   measuring accuracy and seconds per answer, alone and with 8 at once; and a load test of our own app (10-20 simulated
   learners at once).
4. **If an open model matches Opus:** serve it per request (OpenRouter, simplest) or on our own serverless GPU started
   when a lesson opens (more control over speed), and measure it again under load.
5. **Own keys:** an optional setting later, once the key-safety choice is made.

## 5. The target design (updated 30 December 2026): hosted for learners, own key for organisations

**Why this order.** A subscription (Claude Pro, ChatGPT Plus, Google AI Pro) is not an API key: at every company, an
app like ours can only use a developer API key with its own paid credit. Most learners will not make a developer
account, add a card and buy credit to use a learning app. So the hosted option is what nearly every learner uses, and
"use your own key" is for **schools, clubs and companies**. They may already have an API account or contract, may need
photos to go only through their own agreement (privacy, school rules), want their own billing and limits, and may
adapt the app for their own use.

| | **"Use Parts Quest's model"** (default) | **"Use our organisation's key"** (for schools and companies) |
|---|---|---|
| Who it is for | every learner: no account or key | schools, clubs, companies, makers who already have API access |
| Which model | the one model chosen for the step check (from `MODEL_API_RESEARCH.md`; not decided yet), on our account | per task, the model measured best on the organisation's provider (the line-up per key in `MODEL_API_RESEARCH.md`) |
| Many at once | our limits: a daily allowance per learner | the organisation's own account limits |
| Who pays | the learner, through a plan in the app: a free allowance, then a small subscription (the step checks cost about 25-80 cents a lesson, depending on the model) | the organisation, on its own bill |

**Conditions:**
1. **Own keys only get tested models**: a routing table per task and provider, filled from the labelled tests.
2. **Keys stay with the organisation**: kept in the phone's secure storage (or the organisation's own server), sent
   with each request over HTTPS, used for that request only, never stored or logged on our server. This changes the
   "the app holds no keys" rule: a decision to confirm.
3. **A subscription is not a key**: the setting says so, and links to each provider's developer console.
4. **Google's free tier**: a free Gemini key has daily limits that may not cover a lesson, may not include the best
   models, and its requests may be used by Google to improve its models (learners' photos). Check before offering it.

**Order of building:** (1) choose the step-check model for the hosted option; (2) the per-task routing table on the
server; (3) the free allowance and plan for the hosted option; (4) the organisation-key setting, one provider at a
time, each only once its models pass the tests.

### 5.1 What heavy use costs: 100 learners a day, one lesson each

The step checks of a lesson (about 7 steps), measured per model (`MODEL_API_RESEARCH.md`, first run on new photos), for
100 lessons a day:

| Model | A lesson | **A day (100 lessons)** | A month (3,000) | A year (36,500) | One learner, a lesson every day for a month |
|---|---|---|---|---|---|
| GPT-6.3 Astra | $0.82 | **$82** | $2,460 | $29,930 | $24.60 |
| Opus 5.6 | $0.60 | **$60** | $1,800 | $21,900 | $18.00 |
| Sonnet 5.6 | $0.32 | **$32** | $960 | $11,680 | $9.60 |
| Gemini 4 Argon | $0.25 | **$25** | $750 | $9,125 | $7.50 |
| GPT-6.2 Sol | $0.23 | **$23** | $690 | $8,395 | $6.90 |

- **Not included:**
  - the parts check (Haiku: well under 1 cent a lesson);
  - retakes and second looks (allow about 10-20% more);
  - Pip's voice (Gemini Live, capped at 4 euros a lesson; its real cost per lesson is still to be measured, and it
    could be larger than the step checks).
- **The choice of model changes the bill about 3.5 times:** from ~$23 a day (Sol) to ~$82 a day (Astra) for the same
  100 lessons.
- **Many at once is not a problem at this size:** 100 lessons a day is about 700 step checks a day, a few a minute at
  busy times, well inside each provider's normal per-minute limits.
- **Paying for it:** at one lesson a day, a learner costs us about $7-25 a month, depending on the model. A
  subscription in that range covers it; a free allowance of a few lessons costs about $1-6 per new learner.

## 6. The best Claude model per task (measured 30 December 2026)

The current Claude models on the same three labelled sets (`MODEL_COMPARISON.md`), same code and prompts, run the
same day (Opus 5.5, the model used now, re-run on the wires the same day as the baseline):

| Set | Opus 5.5 (now) | **Opus 5.6** | **Sonnet 5.6** | Fable 5.2 | Haiku 5.5 |
|---|---|---|---|---|---|
| Arduino pins (43) | 43/43 (Nov) | **43/43** | **43/43** | 38/43 | 33/43 |
| LED legs from two photos (10) | 10/10 (Nov) | **10/10** | **10/10** | 10/10 | 9/10 |
| Wire ends, geometry first (14) | 11/14 | 11/14 | 11/14 | 10/14 | 13/14 |
| Seconds per answer (median, pins / wires) | — / 11.2 | **9.7 / 9.7** | 10.1 / 10.8 | 7.5 / 8.3 | 12.0 / 11.6 |
| Price per 1M tokens (in / out) | $4 / $20 | $4 / $20 | **$2 / $10** | $8 / $40 | $0.10 / $0.50 |

- **The wire set: not a regression after all** (corrected 30 Dec). Opus 5.5's 14/14 on 17 Nov was measured at 22:45 on
  code still being edited; the version committed at 22:52 (b1162ce) already reads IMG_2640 wrong. Every version of the
  geometry since then, run on the three photos missed today, gives the same answers. The three:
  IMG_2640, code's geometry is SURE of column 46 (the truth is 45), so no model is asked: code is overconfident (a bug
  to fix); IMG_2641, the right column on the "wrong" half: since 18 Nov a bare board is turned so the half with the
  parts is on top, and the labels were made with the old rule (a scoring mismatch, not a misreading); IMG_2684, the
  model reads 3 for 2 (a real one-off). So today's 11-13/14 is the honest baseline, the same for every model.
- **Opus 5.6 and Sonnet 5.6 are as accurate as Opus 5.5** on pins and LED legs, and a little faster. Sonnet 5.6 costs
  half. **Fable 5.2** is the fastest but misses five pins (one socket off); **Haiku 5.5** misses ten.
- **The step check with a Claude key:** Sonnet 5.6 (same accuracy as Opus, half the price) or Opus 5.6 (slightly
  faster). Keep Opus 5.6 as the second look for what Sonnet is unsure of. To confirm on whole step checks (the real
  photos of the runs) before switching the app.

**With only a Claude key, each part of a lesson:**

| Lesson part | Model |
|---|---|
| Pip talking (no Claude voice model) | the phone's speech recognition -> **Haiku 5.5** writes the reply -> the phone's voice (Pip's free-voice mode) |
| Pip's look tool, the parts photo, finding the board when code cannot | **Haiku 5.5** |
| Resistor bands, close-ups | code + **Haiku 5.5**, **Opus** once when unsure |
| An unknown board's pins | **Opus** |
| Step check, LED side photo | code's geometry first, then **Sonnet 5.6 / Opus 5.6** (see above) |

**Pip's voice by key:** Google: Gemini Live (as now, their key instead of ours); OpenAI: gpt-realtime-2.1-mini (fast,
speech to speech; needs a new connection in the app); Anthropic: no voice model, so the free-voice mode above. The
user's key is used by our server once per session to make a short-lived token, never stored.

## 7. A whole step check: the wait, and making it shorter (30 Dec 2026)

Ten real step photos (Blink, Fade, 7-segment), labelled by the learner (`data/step_labels/`, git-ignored), replayed
from photo to verdict (`research/recognition/step_replay.py --model <model>`).

| | Opus 5.5 (one question) | Opus 5.6 (one question) | Sonnet 5.6 (one question) | **Opus 5.6 (per part)** | **Sonnet 5.6 (per part)** |
|---|---|---|---|---|---|
| Parts right | 12/18 | ~11/16 | 11/16 | **13/18** | **13/18** |
| Average wait per step | ~18 s | 20.4 s | 18.3 s | **14.3 s** | **12.9 s** |
| Slowest step | 33.7 s | 45.2 s | 33.3 s | 28.7 s | 23.6 s |

- The wait is the model's hidden thinking (a hard step: ~1,650 of 1,800 tokens; the answer ~150). It cannot be
  turned off on these models, and "low" is the least effort.
- So a smaller question: each part on its own, with only its own close-ups (a board part: the numbered board; an
  Arduino pin: the numbered Arduino), all parts at the same time; a second look also per part. One part's legs stay
  in one question (asked apart, a resistor's two legs were swapped).
- `PINPOINT_ONE_LOOK=1` goes back to one question for everything.

### 7.1 Three runs each, old and new question style (30 Dec)

| Real steps (10, learner's labels) | Run 1 | Run 2 | Run 3 | All | Average wait |
|---|---|---|---|---|---|
| Opus 5.6, one question | 11/16 | 11/16 | 10/16 | 67% | 18.3 s |
| Sonnet 5.6, one question | 11/16 | 10/18 | 12/16 | 66% | 17.8 s |
| **Opus 5.6, per part** | 13/18 | 13/18 | 11/17 | **70%** | **14.8 s** |
| **Sonnet 5.6, per part** | 13/18 | 13/18 | 12/18 | **70%** | **13.2 s** |

The benchmark sets after the change (they share the step check's instructions, shortened "why"): pins 43/43 in all
three runs for both; wires Opus 13, 12, 13 and Sonnet 13, 12, 12 of 14 (before: 12-13). No drop anywhere.


## 8. Anthropic: what was decided, and why (30 Dec 2026)

**In the app now:** the step check and the LED side photo use **Claude Opus 5.6**. If a request to Opus fails because
it is busy, down or rate-limited (an error 429 or 5xx, or no connection), the same question goes to **Claude Sonnet 5.6**
at once (`gather_vlm.BACKUP`). A bad request (our mistake) is not retried. Tested: an Opus "overloaded" error is
answered by Sonnet.

**How the models compare** (each test three times; a model must be right every run, not once):

| | Opus 5.6 | Sonnet 5.6 | Fable 5.2 | Haiku 5.5 | Opus 5.5 (before) |
|---|---|---|---|---|---|
| Arduino pins (43) | 43 · 43 · 43, and 43 · 43 · 43 after the change | the same | 38 · 40 · 41 | 33 (one run) | 43 (Nov) |
| LED legs (10) | 10 · 10 · 10 | 10 · 10 · 10 | 10 · 9 · 10 | 9 (one run) | 10 (Nov) |
| Wires (14, after the geometry fix) | 12 · 13 · 13; 13 · 12 · 13 | 12 · 12 · 13; 13 · 12 · 12 | 13 · 12 · 12 | 13 · 12 · 14 | 11-12 |
| Real steps (10, labelled), per part | 70%, 14.8 s a step | 70%, 13.2 s a step | (one question: 10/16, 21 s) | - | (one question: 12/18, 17.7 s) |
| Seconds per answer (pins) | ~9.4 | ~10 | ~7.7 | ~12 | ~11 |
| Price per 1M tokens in / out | $4 / $20 | $2 / $10 | $8 / $40 | $0.10 / $0.50 | $4 / $20 |

- **Opus 5.6 and Sonnet 5.6 are equally accurate** on everything measured and never varied between runs on pins
  and LEDs. Opus 5.6 is the main model (the learner's choice); Sonnet 5.6 is the backup, about 1.6 s faster a step
  and half the price, so it is also the first choice for a learner's own Claude key.
- **Fable 5.2 is the fastest per answer but misses 2-5 pins every run** (one socket off), so not for checking.
- **Haiku stays on the quick jobs** (the first look at the parts, finding the board), not on "exactly where".

**What else changed on 30 Dec:**
1. **The wire-set drop was not a regression** in the models (section 6): one overconfident geometry column (fixed:
   code is sure only when the pin end and base are both well inside one column; sure ends 7 right, 0 wrong) and the
   test scoring a bare board's halves one way only (fixed: either way round).
2. **The wait is the model's hidden thinking** (about 1,650 of 1,800 tokens on a hard step; it cannot be turned off,
   "low" is the least effort). One small question per part, all at the same time, each with only its own close-ups,
   made a step 3.5-4.6 s faster and no less accurate (section 7).
3. **A whole-step test on real photos:** `step_label_page.py` (the learner corrects what the check read, 10 photos)
   and `step_replay.py --model <model>` (photo to verdict, timed). Labels in `data/step_labels/` (git-ignored).

**Still weak (about 30% of real-step parts):** an LED leg hidden under its body when there is no side photo (the
model rightly says it cannot see it), a pin one socket off, and a few wrong answers given as sure (GND read as 10,
9 as GND, an LED leg 6 columns off): the worst kind, since a sure answer is not asked about. Next: why those are
sure, and code finding what is new since the last photo, so the model only confirms.

**Not yet moved to 5.6:** the parts describer, the parts close-up's second look, the resistor bands' second look and a
new board's reference from the web still use Opus 5.5, until tested on 5.6.

## 9. OpenAI and Google, for a learner's own key (30 Dec 2026, one run each, through OpenRouter)

The same tests, per-part step check, one run each (for orientation; the Claude models were run three times).

| Model | Real steps (10) right | Average wait a step | Median / slowest | Arduino pins (43) | LED legs (10) | Wires (14)* | Pin test cost |
|---|---|---|---|---|---|---|---|
| *Opus 5.6 (three runs)* | *70%* | *14.8 s* | | *43* | *10* | *12-13* | *$1.10* |
| *Sonnet 5.6 (three runs)* | *70%* | *13.2 s* | | *43* | *10* | *12-13* | *$0.61* |
| **Gemini 4 Argon** | 13/18 | 15.0 s | 12.8 / 32.0 s | **43** | 10 | 12 | **$0.51** |
| Gemini 4 Hydrogen | 13/18 | 13.8 s | 16.7 / 22.7 s | 42 | 10 | 12 | $0.33 |
| **GPT-6.3 Astra** | 12/18 | 13.2 s | 11.8 / 26.1 s | **43** | 10 | 12 | $2.09 |
| GPT-6.2 Sol | 13/18 | 14.9 s | 10.8 / 29.3 s | 41 | 10 | 12 | $0.50 |
| GPT-6 Luna | | | | 28 | 8 | 12 | dropped |
| Gemini 3.8 Flash | | | | | 6 | 13 | dropped (too slow) |

\* before the geometry fix (Claude then 11-13).

- **For the first time, models outside Claude match it:** Gemini 4 Argon and GPT-6.3 Astra 43/43 pins, both 10/10
  LED legs, and on real steps within a part of Claude, at about the same wait (13-15 s; through OpenRouter, so a
  direct key may be a little faster).
- **Best per company (for a learner's own key):** Google **Gemini 4 Argon** (all pins, cheapest), Hydrogen if speed
  matters more than one pin in 43; OpenAI **GPT-6.3 Astra** (all pins, fastest on average, but about 4x the price of
  Sol), GPT-6.2 Sol as the cheaper one (41/43).
- Before any is used: three runs each (as for Claude), and a direct key from Google / OpenAI timed, not only OpenRouter.


### 9.1 Correction, and the real numbers (30 Dec, later)

**The real-step rows above for every model except Opus 5.6 were wrong:** `validator/arduino.py look()` took its model
as a default fixed at import (`model=FIRST`), so a test setting `arduino.FIRST` changed only the second look and the
LED side photo; the main read was Opus 5.6 every time (that is why they all scored alike and cost the same). Fixed
(the model is read when the function runs; checked: a Sonnet run asks only Sonnet). The pin, LED and wire tests
were not affected (they pass the model directly), nor was the one-question vs per-part comparison (both Opus 5.6).
Section 7's Sonnet 5.6, Fable and Opus 5.5 real-step rows are therefore Opus 5.6 too: to re-run.

Real steps again, each model really reading (one run each, per part):

| Model | Real steps (10) right | Median wait | Slowest step | Cost a step | Price a lesson (5-11 steps, ~7) |
|---|---|---|---|---|---|
| *Opus 5.6 (three runs)* | *70%* | *~13 s* | *~30 s* | *8 cents* | *~55 cents* |
| **GPT-6.2 Sol** | 12/18 | **5.5 s** | **7.8 s** | 3.1 cents | ~22 cents |
| GPT-6.3 Astra | **14/18** | 6.7 s | 13.5 s | 11.7 cents | ~80 cents |
| **Gemini 4 Argon** | 13/18 | 7.9 s | 10.1 s | 3.2 cents | ~22 cents |
| Gemini 4 Hydrogen | 12/18 | 11.2 s | 17.4 s | 2.4 cents | ~17 cents |

## 10. The quick job: the parts first look (30 Dec, `kit_test.py`, 9 kit photos, 50 lesson parts)

| Model | Parts right | Average look | Cost a look |
|---|---|---|---|
| **Claude Haiku 5.5** (in the app) | 40/50 | **9.6 s** | 0.15 cents |
| GPT-6 Luna | 37/50 | 10.5 s | **0.11 cents** |
| Gemini 4 Hydrogen | **45/50** | 18.8 s | 2.8 cents |
| GPT-6.2 Sol | **45/50** | 22.2 s | 2.4 cents |

The big models name more parts right but take twice as long (the crowded Elegoo kit photo: 25-45 s); Haiku and Luna
are the fast, cheap pair (both miss the box-art photo: Haiku 0/5, Luna 1/5). No fast Gemini for this yet (3.8 Flash
was too slow on the step tests).

## 11. The line-up per key (decided 30 Dec 2026)

| Job | Claude key | Gemini key | OpenAI key |
|---|---|---|---|
| Step check | Opus 5.6 | Gemini 4 Argon | **GPT-6.3 Astra** (default); the learner can switch to **GPT-6.2 Sol** in settings if it costs too much |
| Backup (busy / down) | Sonnet 5.6 | Gemini 4 Hydrogen | Sol |
| Quick jobs (parts first look, finding the board) | Haiku 5.5 | Hydrogen | GPT-6 Luna |
| Pip's voice | phone speech + Haiku (no Claude voice model) | Gemini Live | gpt-realtime-2.1-mini (needs a connector) |

Astra vs Sol (real steps, one run): Astra 14/18, 6.7 s a step, ~80 cents a lesson, 43/43 pins; Sol 12/18, 5.5 s,
~22 cents a lesson, 41/43 pins. The settings screen should say this plainly (more accurate vs about a quarter of the
price). Not built yet: the per-key routing table and the own-key setting (section 5's order of building).
