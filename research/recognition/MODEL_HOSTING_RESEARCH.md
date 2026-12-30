# Model hosting research: which open vision model we host, run and train (30 December 2026)

> **Decision (30 December 2026): we are not training or hosting our own model.** The step check will use one of
> the available API models: GPT-6.3 Astra, Claude Opus 5.6 or Gemini 4 Argon. Which one is not decided yet (see
> `MODEL_API_RESEARCH.md`). Why: the section "Why we stopped" at the end of this document. The research below is kept
> in case we come back to it.


**The question.** We want our own hosted model as the "use ours" option, so a learner without a key can use the app.
It must be accurate and give fast answers, and it must be open (weights we can download, run and fine-tune on our
own photos). Which model, how would we host it, and could training make it as good as Claude, GPT or Gemini at our
job?

Our priorities, in order:
1. many learners at once;
2. speed (as close to real time as possible);
3. accuracy, run after run;
4. price.

## Where we start from

The best hosted models on our tests (`MODEL_API_RESEARCH.md`):

| Model | Arduino pins (43) | LED legs (10) | Real steps (of 18) | Wait a step |
|---|---|---|---|---|
| GPT-6.3 Astra (3 runs) | 43 · 43 · 43 | 10 · 10 · 10 | 14 · 14 · 14 | ~7 s |
| Claude Opus 5.6 (3 runs) | 43 · 43 · 43 | 10 · 10 · 10 | 13 · 13 · 11 (of 17) | ~15 s |
| Gemini 4 Argon (3 runs) | 43 · 42 · 43 | 10 · 10 · 10 | 13 · 10 · 13 | ~8-12 s |

The open or open-ish models tried so far, on 3-4 December (one run each):

| Model | Arduino pins | LED legs | Wire ends | Seconds |
|---|---|---|---|---|
| Kimi k3.1-pro | 35 | 9 | 10 / 14 | 20-24 |
| qwen4-max (Alibaba's API model, not open) | 24 | 7 | 9 / 14 | 14-28 |

None of these was close. An independent general vision benchmark (Roboflow Vision Evals, 23 Dec 2026, low reasoning
effort) shows the same gap:

| Model | Overall | Time a sample |
|---|---|---|
| Claude Opus 5.6 | 80.1% | 8.0 s |
| GPT-6.3 Astra | 78.5% | 10.8 s |
| Gemini 4 Carbon | 78.0% | 22.0 s |
| Claude Sonnet 5.6 | 77.8% | 6.2 s |
| **The best open model, Qwen4-35B-A3B** | **59.1%** (21st of 56) | - |

So an open model out of the box will be clearly less accurate. The question is whether training on our own job
closes the gap. Our job is narrow: which column, which pin, which leg. A narrow job is exactly where fine-tuning
helps most.

## The candidates (open weights, December 2026)

| Model | Maker, date | Size (active per token) | Licence | Fits on | Why consider it |
|---|---|---|---|---|---|
| **Qwen4-35B-A3B** | Alibaba, 4 Dec 2026 | 35B (about 3B active, mixture of experts) | **Apache 2.0** (commercial use, self-hosting, fine-tuning) | one 48 GB GPU in FP8 (one 80 GB in BF16) | the best open model on the Roboflow benchmark (59.1%, object detection 50.9 mAP@50); only ~3B active, so fast; images and video in; BF16, FP8 and GGUF versions; the Qwen family is the best supported for fine-tuning (LoRA recipes for boxes, pointing and counting) |
| Qwen3.8-27B | Alibaba, 14 Aug 2026 | 27.8B (dense) | Apache 2.0 | one 80 GB GPU (56 GB BF16; FP8 less) | the best open model that runs inside Roboflow (43.7 mAP@50); dense, so slower than the 3B-active model |
| Gemma 4 31B, Gemma 4 26B-A4B | Google, 2026 | 31B dense; 26B (~4B active) | Gemma Terms of Use (not a standard open licence: read before use) | one 48-80 GB GPU | Google's open family; fine-tunable with Hugging Face Transformers; E2B and E4B versions small enough for a phone |
| Nemotron 3.5 Super VL | NVIDIA, Oct 2026 | 120B (~12B active) | OpenMDW 1.1 (commercial use, fine-tuning, redistribution: check the text) | two or more large GPUs (NVFP4: fewer) | strong at documents and charts; large for our use |
| Muse Spark Open | Meta, 15 Oct 2026 | 816B (~42B active) | Muse Model License (limited commercial; "Built with Muse Spark Open" in the app) | many GPUs | too big and too restricted for us |
| Kimi-VL (A3B) | Moonshot | 16B (~3B active) | open | one GPU | the small Kimi; its big brother scored 35/43 pins (not started: `modal_kimi.py`) |
| Small, task-specific models: Florence-2 (0.2-0.8B, MIT), Moondream2 (1.9B, Apache 2.0), SmolVLM2 (0.3-2.2B), PaliGemma 2 (3B) | various | under 4B | mostly Apache / MIT | a small GPU, or a phone | not for judging a whole step, but easy to train for one narrow job (find a wire's connector, point at its pin end), fast, almost free to run |

**First choice to try: Qwen4-35B-A3B.**
- It is the most accurate open model we know of.
- Its licence is the plainest (Apache 2.0).
- With about 3B parameters working per token it should answer in a second or two on one GPU, which is faster than
  any hosted model we tested.
- It is one of the best supported for fine-tuning.

**Second, for speed:** a small model trained for one narrow job, used together with code's geometry. More on this
below.

## How we would make it good enough: training on our job

An open model will not match Claude or GPT out of the box (59% against 78-80% on general vision). Fine-tuning on our
own job is the way to close the gap.

1. **What we teach it.** The exact questions the step check asks, with the answer we want:
   - the numbered board and Arduino close-ups that code already makes;
   - the per-part question;
   - the short JSON answer.
2. **Where the training examples come from.** Ours are far too few today (43 pins, 10 LED pairs, 14 wire photos, 10
   real steps). We need hundreds, then thousands:
   - **Learners' step photos** (kept in git-ignored `data/`, and only with permission), labelled by the learner on
     the labelling page (`step_label_page.py`).
   - **A teacher model.** GPT-6.3 Astra or Opus 5.6 answers the same questions on unlabelled photos. Its answers
     become training answers where code's geometry agrees with them. This is called distillation; check each
     provider's terms on using answers to train another model before doing it.
   - **More from each photo.** Crops, light changes, the board turned round, and each part asked separately.
3. **How.** LoRA (a small add-on trained on top of the frozen model; the published recipes use rank 8-64).
   - One 80 GB GPU should do it in a few hours (an estimate: a few to a few tens of dollars a run on a rented GPU).
   - The result is a small file loaded on top of the base model.
4. **How we know it worked.** The same tests as every model: pins (43), LED legs (10), wire ends (14) and real steps.
   - It should run three times, and stay steady.
   - It must be scored on photos it never saw in training.

**Code's geometry stays.** Code already straightens the board and numbers the columns. It is sure of a wire end when
it can see it clearly, and it writes each Arduino pin's name next to its opening. The model only has to say which
number or name a part is at, and a small trained model can learn that kind of narrow reading well. An end-to-end model
is not needed.

## How we would host it (from `MODELS_AND_HOSTING.md` section 2)

| Way | Many at once | Speed | Price |
|---|---|---|---|
| **Serverless GPU** (Modal, RunPod...), started when a lesson opens | yes: more copies start by themselves | a second or two an answer when warm; a **cold start of about 30 s to 2 min** after idling (start it when a lesson opens, so it is warm by the first check) | pay only while it runs (~$1-4 an hour per GPU) |
| One GPU always on | as many as one GPU serves at once (about 8-30 requests) | always warm | ~$700-2,500 a month |
| OpenRouter or another host, per request | yes | depends on them | cheapest to try (Qwen4-35B-A3B: $0.06 / $0.36 per million tokens, about 1/60 of Opus) |

The plan:
1. Test it through OpenRouter first, without hosting anything.
2. Host it ourselves only once a trained version passes our tests. A serverless GPU, pre-warmed when a lesson opens,
   suits our priorities: many learners at once, and fast.
3. Modal needs a payment method before it will start a GPU (`modal_kimi.py` is ready).

## Plan

| Step | What | Cost | Decides |
|---|---|---|---|
| 1 | Run Qwen4-35B-A3B, Qwen3.8-27B, Gemma 4 31B and Nemotron 3.5 Super VL through OpenRouter on our four tests (one run each) | about $1-3 | which base model to train, and how far it is from Astra and Opus |
| 2 | Collect training examples: learners label their step photos; a teacher model answers more, kept where geometry agrees | the teacher's cost, ~$5-20 | |
| 3 | LoRA fine-tune the best base model on a rented GPU | ~$10-50 a run | |
| 4 | Score it three times on photos it never saw | ~$1 | does it match Astra and Opus? |
| 5 | Host it on a serverless GPU, warmed when a lesson opens; it becomes the "use ours" option | ~$1-4 an hour while used | |

If step 1 shows a base model far behind (like Kimi's 35/43 pins), the faster route is the small, narrow model with
code's geometry. Train a small model (Florence-2 or PaliGemma 2) only to point at a connector's pin end, and let code
turn the point into a column or pin.

## Sources

- [Roboflow Vision Evals leaderboard (23 Dec 2026)](https://playground.roboflow.com/evals)
- [Roboflow object detection leaderboard](https://playground.roboflow.com/evals/object-detection)
- [Roboflow: best open-source vision language models to run locally](https://roboflow.com/blog/local-vision-language-models)
- [Alibaba releases open-weight Qwen4-35B-A3B under Apache 2.0](https://letsdatascience.com/news/alibaba-qwen-releases-open-weight-qwen4-35b-a3b-under-apache-dfa38350)
- [TechNode: Alibaba opens Qwen4 35B A3B](https://technode.com/2026/12/04/alibaba-opens-qwen4-35b-a3b-with-multimodal-input-and-million-token-context/)
- [LM Studio: Qwen4 35B A3B](https://lmstudio.ai/qwen/qwen4-35b-a3b)
- [Meta Muse Spark Open (The New Stack)](https://thenewstack.io/meta-muse-spark-open/)
- [NVIDIA Nemotron 3.5 Super VL (NeMo docs)](https://docs.nvidia.com/nemo/automodel/model-coverage/omni/nvidia/nemotron-3-5-super-vl)
- [Getting to the Point: pointing improves LVLMs at counting (LoRA on Qwen2.5-VL, Molmo, Gemma)](https://arxiv.org/pdf/2603.21746)
- [Point, Detect, Count: instruction-tuned VLMs (LoRA, Qwen2.5-VL)](https://arxiv.org/pdf/2505.16647)
- [FOCUS: in-context object localization (LoRA, Qwen2-VL)](https://arxiv.org/pdf/2605.31145)

Some details come from news coverage, not the model cards: the exact sizes, and the licence terms for Nemotron and
Muse. Check the model card and licence on Hugging Face before choosing.

## Results: open models tried through OpenRouter (30 December 2026, one run each, the app's real flow)

| Model (open weights) | Real steps (of 18) | Wait a step | LED legs (10) | Arduino pins (43) |
|---|---|---|---|---|
| Muse Glimmer-30B (Meta) | 7 | 15.7 s | 5 | **32** |
| Qwen3.8-27B | 6 | 11.5 s | 4 | 16 |
| GLM-5.4 | 5 of 16 | 11.5 s | 1 | 10 |
| Qwen4-35B-A3B | 4 of 15 | 10.8 s | 6 | 6 (32 pins with no usable answer: it ran out of room while thinking) |
| Gemma 4 31B | 4 of 10 | 22.2 s | 5 | 16 |
| DeepSeek V4.1 Flash (1214) | 1 usable answer | 18.5 s | 0 | 9 |
| Nemotron 3.5 Super VL | 1 usable answer | 10.2 s | 0 (7 of 10 empty; the rest one column off) | 4 |
| *GPT-6.3 Astra (API), Opus 5.6 (API)* | *14, 13* | *~7 s, ~15 s* | *10* | *43* |

NVIDIA's own service: Cosmos Reason 2 is not enabled for our account (404); Nemotron 3 Nano Omni did not answer one
photo in 10 minutes. **No open model is close out of the box.** Most misses are one column or socket off, and
several models often give no usable answer.

## Results: small detectors with code (30 December, on the laptop, no training): `detector_eval.py`

Code straightens the board; the detector finds each jumper wire's connector; code picks the connector's pin end (the
end away from where the wire leaves it) and reads its column. 21 labelled wire photos.

| Detector | Wire ends inside a found connector | Pin end's column exactly right | Time a photo (Mac, MPS) |
|---|---|---|---|
| **Florence-2 large** (0.77B, MIT) | **21/21** | 11/21 (most misses one column off) | 1.4 s |
| OWLv2 (Google, Apache 2.0) | 21/21 (but 4-6 boxes a photo, most not connectors) | 7/21 | 1.2 s |

Florence-2 finds every connector (the two photos every API model missed included), fast and free. Picking the
exact column from its box is the weak part: the box is the whole connector, about three columns wide.

### Florence-2 on everything we have (30 December, untrained, on the laptop)

| Test | What Florence-2 is asked | Found it | Exact answer (code reads the column / pin) | Time |
|---|---|---|---|---|
| Wire ends on the board (21 photos) | "black plastic connector at the end of a jumper wire" | **21/21** | 11/21 (most misses one column off) | 1.4 s a photo |
| Arduino pins (43 photos) | the same, only on the strips along the pin headers (code knows where they are) | - | **31/43** (was 4/43 on the whole Arduino: it boxed the black power socket) | ~5 s (two strips) |
| LED from above (10 photos) | "small round coloured plastic light bulb" ("LED" boxed the whole board) | **10/10** (the body, at its legs) | legs not read (needs training or the side photo) | ~2 s |

What untrained Florence-2 does well: it **finds** the thing (connector, LED body) almost every time, in about a second,
free, on a laptop. What it does not do: pick the exact hole. That comes from the box's edge and code's simple rule (the
end away from the wire). **That is what training should fix**: teach it to point at the pin end and each leg's hole
itself. The clicked points already exist: 21 wire ends, 43 pin ends, 10 LED pairs.

## Training Florence-2 to point at the pin end (started 30 December 2026)

**The idea.** Untrained, Florence-2 finds each connector, but its box is the whole connector (about three columns),
so the exact hole was often one off. So the work is split in two:
1. **Untrained Florence-2 finds the connector**, which already works (21/21 wire connectors found).
2. **A trained Florence-2 points at the pin end's hole** in a square close-up around that connector.

Code then reads the column (on the straightened board) or the pin name (the nearest pin opening on the straightened
Arduino).

**Model.** Florence-2 base (0.23B, MIT licence), on the Mac's GPU. The image encoder (90M parameters) stays as it
is; the part that writes the answer (141M) learns. Training everything does not fit in the Mac's 17 GB of shared
memory.

**Training data.**
- The learner's labels:
  - each wire end's typed column, at the clicked row (3 of the 21 clicks sat on the connector, one column off; the
    typed column was right);
  - each Arduino pin's opening, found by code. GND is left out, because it has several openings and which one is
    not recorded.
- **Every 4th photo is held out** and never trained on: 44 ends from 44 photos train, the rest test.
- Each training photo gives many examples: square close-ups 8-14 holes wide, the target anywhere inside, light and
  contrast changed, half of them mirrored.
- The answer taught is a small box (±0.3 of a hole) on the target, in Florence-2's own box format.

**Problems met (so the next run does not repeat them).**
- **Out of memory** when training the whole model four close-ups at a time. Fixed: the image encoder is frozen, and
  two close-ups go at a time.
- **Every weight became "nan" after the first update.** The checkpoint loads in half precision (float16), where
  AdamW's tiny constant (1e-8) rounds to zero. Fixed: load in full precision (`dtype=torch.float32`) for training.

**Run.**
- 1,500 steps, about 1.3 s a step, about 35 minutes on the laptop.
- The loss fell from 4.4 to 2.3 in the first 50 steps.
- Then the test, only on the held-out photos (`florence_train.py test`): the untrained model's connector boxes, the
  trained model's point inside each one, and code's column or pin, against the labels.

### First result (30 December, 1,500 steps, 31 minutes on the laptop; tested only on photos it never saw)

| | Untrained Florence-2 + code's rule | **Trained Florence-2** | Time a connector |
|---|---|---|---|
| Arduino pins (10 held-out photos; GND left out) | 6/10 | **9/10** | ~0.5 s |
| Wire ends on the board (7 held-out photos) | 4/7 | 4/7 | ~0.5 s |

- **Pins: 9/10.** The one miss (IMG_2716) is a photo where the untrained step found no wire connector: its only
  boxes were on the lower header. The trained model was never asked about it. Every connector that was found, it
  pointed at the right pin.
- **Wires: no better yet (4/7).** The misses are IMG_2640 (46 for 45) and IMG_2684 (3 for 2), the two photos every
  API model also got wrong, plus IMG_2688 (0 for 2).
  - It learned from only 14 wire ends, against 30 pin ends. The wire set is too small to learn from.
  - On IMG_2640 and IMG_2684 the learner's own click was also one column off.
- The loss fell from 4.4 to about 1.4 and was still falling slowly at the end.
- Speed: about half a second a connector, after one connector finder pass (~1.4 s a photo).

**Next.**
1. More labelled wire photos: about 100 wire ends, from the labelling page and the step photos.
2. Point at both LED legs, from the side photo.
3. Train longer (the loss was still falling), and Florence-2 large on a rented GPU.
4. Put it in the step check as the first reader, with the big model asked only when Florence-2 and code disagree;
   then score it on the real steps.

### LED legs from both photos (30 December, `florence_led.py`)

Both photos straightened onto the board by code. The untrained Florence-2 finds the LED's body from above. The
trained one points at both leg holes in a close-up around it, in each photo, and code reads the columns. The answer
uses the side photo when it gives two legs. Trained on 6 LEDs (12 photos), 800 steps, 16 minutes; tested on 4 LEDs it
never saw.

| LED (unseen) | Legs | From above | From the side | Answer | Time |
|---|---|---|---|---|---|
| IMG_2890 | 10, 14 | 10, 14 | 10, 14 | **right** | 3.7 s |
| IMG_2896 | 41, 44 | 41, 44 | 41, 44 | **right** | 2.6 s |
| IMG_2903 | 30, 33 | 27, 30 | 30, 33 | **right** (the side photo fixed it) | 2.8 s |
| IMG_2909 | 29, 33 | 29, 32 | 28, 32 | wrong (one leg one column off in each) | 2.6 s |

3/4 from 6 training LEDs, about 3 s a pair, free. The API models get 10/10 (Opus 5.6, Astra, Argon), so with more
LED photos (about 40-60 pairs) it should be worth training again. As the step check's LED reader it would also get
code's rule (LED legs are 1-4 columns apart).

### New wire photos, and a numbering bug they found (30 December)

The learner took and labelled 39 new board-wire photos (`label_clicks.py board`), so there are now 61 labelled
board-wire photos; code straightened 58 of them.
- On 51 of 58 the click lands on the typed column.
- On 3 it lands one column off (the click on the connector).
- On 4 (IMG_3375, 3379, 3398, 3399) **code's column numbers are exactly 10 off**. Checked by eye against the printed
  numbers: the learner's typed numbers are right.

**The cause.** In those photos one end of the board is outside the picture. Code counts columns from the board's
end, then checks itself against the printed numbers (`printed_shift`). That check only measures a shift modulo 5,
since the numbers are printed every 5, so a count 10 off passes it.

**This affects the step check too**: a learner's photo that cuts off the board's end could be numbered 5 or 10 off.
A fix to do: read the printed digits themselves near the parts, for example with Florence-2's OCR or the model, to
anchor the count.

For training, the target is the typed column's hole near the click, or the click itself where code's numbering
disagrees by more than 1.5 columns. The test scores whether the model pointed at the right hole, not code's number.

### Second training: 42 wire ends (30 December, 2,000 steps, ~45 minutes on the laptop)

On photos it never saw. Florence-2 points; code snaps the point to the nearest hole and says how sure it is (1 = on
a hole's middle, 0 = exactly between two holes).

| | First training (14 wire ends) | **Second training (42 wire ends)** |
|---|---|---|
| Wire ends on the board | 4/7 | **14/16** |
| Arduino pins | 9/10 | 9/10 (the miss: no connector found, so it was never asked) |

How sure, and whether it was right:

| Code's certainty | Right |
|---|---|
| sure at 0.5 (within a quarter hole of a hole's middle) | 14/15 |
| sure at 0.7 | **12/12** (the 4 below 0.7: 2 right, 2 wrong) |

- The two misses are IMG_2640 (sure 0.47, flagged unsure) and IMG_2684 (0.64, one column off). They are the two photos
  every API model also got wrong, and on both the learner's own click was one column off.
- **At 0.7, every answer code called sure was right**, and both misses were among the unsure ones: those would be
  asked of the big model or the learner. A larger test set is needed before fixing the threshold.
- Compare: GPT-6.3 Astra and Opus 5.6 got 11-14/14 on the earlier wire set, at 7-15 s a step; this is ~2 s (finding +
  pointing), free, on a laptop.


## Why we stopped (30 December 2026)

**What we tried.**
1. **Open vision models as they are** (Qwen4-35B-A3B, Qwen3.8-27B, Gemma 4 31B, GLM-5.4, DeepSeek V4.1 Flash, Muse
   Glimmer-30B, Nemotron 3.5 Super VL), through the app's real step-check flow.
   - The best got 7 of 18 real-step parts and 32 of 43 pins, against 13-14 of 18 and 43 of 43 for the API models.
   - None was faster.
2. **A small model with code** (Florence-2: code straightens the board, the model finds and points, code snaps to a
   hole).
   - Trained on the learner's photos, it reached 14/16 wire ends, 9/10 Arduino pins and 3/4 LEDs, on photos it never
     saw.
   - It answered in about 2 s, free, on a laptop.

**Why we did not go on.**
- **Every part type needs its own training and its own photos.** Wires only improved once the learner took and labelled
  39 more photos (4/7 to 14/16). Untrained, it found resistors in only 3 of 12 photos. Buttons, potentiometers,
  displays, sensors and every new part a lesson adds would each need the same: photos, labels, training, testing. That
  is a lot of work for every part, now and later.
- **It cannot handle what it has not learned.** A new part, an unexpected wire, or something pulled out would be
  missed. So a big model would still be needed for those, which means two systems to build and keep right.
- **A sure-but-wrong small-model answer would get through unchecked.** That was 0 of 12 so far, but on small test sets
  and only for wires.
- **Hosting is more work too:** a GPU server, cold starts, keeping it warm, scaling to many learners, updates.
- **The API models already do the whole job, for any part, and fast enough.** On the same real steps, GPT-6.3 Astra
  got 14/18 parts in all three runs at about 7 s a step. Opus 5.6 got 11-13/18 at about 15 s.

**What we kept from this work** (it helps any model):
- **The column numbering fix.** Code compares the printed numbers' shapes with saved examples, so a photo that cuts
  off the board's end is no longer numbered 5 or 10 off: 58/58 photos numbered right, was 54/58.
- **The per-part questions** (one small question per part, all at once): 3.5-4.6 s faster a step.
- **The labelling pages and the labelled photos:** 61 board-wire photos, 43 Arduino pin photos, 10 LED pairs and 12
  resistor photos. They are test sets for whichever model is chosen.

**The choice still to make**, among the available models (three runs each, `MODEL_API_RESEARCH.md`):

| Model | Real-step parts | Wait a step | Price a lesson |
|---|---|---|---|
| GPT-6.3 Astra | 14 · 14 · 14 of 18 | ~7 s | ~80 cents |
| Claude Opus 5.6 | 13 · 13 · 11 | ~15 s | ~55 cents |
| Gemini 4 Argon | 13 · 10 · 13 | ~8-12 s | ~22 cents |
| GPT-6.2 Sol | 12 · 11 · 12 | ~6 s | ~22 cents |
