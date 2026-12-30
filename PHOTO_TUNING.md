# Reading the build from photos: what went wrong, and tuning it on labelled photos

*Started 17 November 2026.* This file covers the photo checks in the app: where a wire end is on the breadboard
(the step check, `code/validator/arduino.py`) and a resistor's value (`code/gather/resistor.py`). It records every
problem we have had with real photos so far, the labelled photo set we built to measure them, the first scores
(the model as it is against our pipeline) and what to change next. See CHECKER.md for the parts check's costs.

---

## 1. The problems with photos so far (12–17 November)

What the learner saw, why it happened, and what was done. Ordered by when it came up.

| # | What happened | Why | What we did |
|---|---|---|---|
| 1 | The step check read a leg **one column off with confidence** (Haiku) | Counting tiny holes in a whole-room photo | Opus first for step checks while testing (15 Nov) |
| 2 | Whole photo too small to read the holes | The board is a small part of a 12 MP photo, then shrunk for the model | **Crop and zoom**: Haiku finds a box, code cuts it from the *full-size* photo, enlarges and sharpens it. Legs right: Haiku 60→80%, Opus 50→90% (16 Nov, `step_crop.py`) |
| 3 | Blurry, too far, too slanted photos were sent anyway | No check before the model | **Free quality gate** (`validator/board.py`, OpenCV): no board / too far / slanted / blurry → "take it again, and how" (17 Nov) |
| 4 | Read **column 9, the wire was in 10**; the learner said so and it **didn't correct** | Printed numbers sit a little off their columns in a tilted photo; the correction only worked for "unsure" legs | The learner can correct **any** reading (Pip's `tell_places` for every verdict; "Not right? Tell me where" in the app, pre-filled) |
| 5 | Hard to line the board up in the camera | No guide; the phone's own camera app | The app's own camera **full screen** with an **outline** of the board (rails, middle gap), full/half board |
| 6 | Outline too small; **Arduino and board didn't both fit** | One outline for every step | Bigger outline; the Arduino's place drawn beside the board when the step wires to it |
| 7 | **Auto line-up caught the Arduino but not the board, or the other way round** ("Move right" for ever) | The live check wanted the *board centred*, impossible with the Arduino beside it; it couldn't see the Arduino at all; the hole grid placed only ~60 of ~1000 holes on real photos | Live check rewritten: holes found by spacing (no grid), the **Arduino found by its blue board** (HSV, shape checks; not fooled by jeans), centring only when there is no Arduino, a "soft" OK after 4 frames |
| 8 | Arduino close-up: "Arduino not visible in this cropped photo" | One crop for the board only | **One photo, split**: Haiku gives a board box *and* an Arduino-header box; the model gets board close-up + Arduino close-up + whole photo; the close-ups are kept with each check |
| 9 | Read **pin 11 / column 11; the wire was in 13** | The wire's **black plastic connector covers the hole**; the model places the connector, not the metal pin | Not fixed yet: measured below (§4.2), next steps in §5 |
| 10 | Resistor value wrong (720 for 270, 2.7k) | Models misread band order and the multiplier | **Code finds the bands**, the model only names numbered colours, code works out the value: 5/7 right, 0 wrong (before 3/6 right, rest wrong). Needs **white paper**: on wood or yellow it can't find the body |
| 11 | (Found today) **The board's numbers start at 0**, and the **bottom half is numbered backwards** (60→0) | This board's print; our prompt says "1, 5, 10, 15…" | Measured below; prompt fix is step 1 in §5 |
| 12 | (Found today) **Close-up came out sideways** (IMG_2641) | iPhone photos taken **looking straight down** get an unreliable rotation tag: 7 of 21 say "turned 90°", 5 say "upside down". The model is shown the board on its side | Next: turn the board upright with code before the model (§5) |
| 13 | (Found today) "Top half / bottom half" is ambiguous when the **board is upside down** | Top in the photo is the board's bottom half | Score the column first, the half separately; the row letters (a–e vs f–j) say which half |

---

## 2. The labelled photo set

**Wires, bare breadboard** (17 Nov): 28 phone photos of one or two jumper wires, one end pushed in, the other loose.
6 skipped (couldn't tell) and deleted, **21 labelled**. Some photos have two wires and only one end labelled; only
labelled ends are scored.

- Labelling: a click-to-label page (click the end, type the column as printed on that half, pick the half; row letter
  optional). Labels in `data/wires/board/labels.json` with where each end is in the photo (x, y).
- Photos: `data/wires/_inbox/` (HEIC), JPEGs in `data/wires/board/`. `data/` is git-ignored: photos stay on this Mac.
- Mix: white paper and wood; sun and shade; straight and tilted; board upright, sideways (by tag) and upside down;
  columns from 1 to 60, both halves.
- Caveat: the labels were read from the photos by the person who placed the wires. A label can be wrong too; a
  disagreement is checked by eye before it counts as a model error.

**Resistors**: 23 photos of the learner's 220 Ω in `data/resistors/220/` (not scored yet). Other values from Wikimedia
Commons ("Resistors by value", free licences, credits kept) into `data/resistors_web/` (download is rate-limited,
slow).

**Lesson-step wires** (`data/wires/<step>_<places>/`, e.g. `step3_pin13_c10t`): the format is ready, no photos yet.

---

## 3. How it is measured

| Script | What it scores |
|---|---|
| `research/recognition/wire_board_eval.py` | Wire ends on a bare board against the clicked labels |
| `research/recognition/wire_eval.py` | The full step check (`arduino.check`) on lesson setups |
| `research/recognition/resistor_eval.py` | The resistor reader; `--free` runs only the code stages |

- **Raw** (`--raw`): the model as it is: the whole photo (sized as the API takes it, 1600 px) and a plain question
  ("Where is each jumper-wire end plugged into this breadboard? Column and half"). No crop, no explanation.
- **Pipeline** (default): what the app does: Haiku finds the board, code cuts it from the full-size photo, enlarges
  and sharpens it; the model gets the close-up + the whole photo, with the step check's own breadboard explanation
  (`arduino.LOOK`), and is told to read the number row of the half the end is in and count from the nearest number.
- Scores: **column right** (the main one), column **and** half right, **one column off**.
- Each run writes `research/recognition/runs/wires_board/<time>/`: `results.json` and a page with every photo, the
  close-up and the model's own reason.
- `--model` picks the model (any Claude model now; others need a small connector in `gather_vlm.ask`).
- Tune/test split fixed by file name (~70/30). The first runs below are on **all 21** (nothing tuned yet: the
  baseline). From here, changes are judged on the tune set and the test set is run once at the end.

---

## 4. First results (17 November, all 21 photos)

### 4.1 The model as it is against our pipeline

| Model | As it is (whole photo, plain question) | Our pipeline (close-up + explanation) |
|---|---|---|
| **Opus 5.5** | 14/21 columns right (67%), 7 one column off · $0.41 | **18/21 (86%)**, 3 one column off · $0.74 |
| **Haiku 5.5** | 12/21 (57%), 7 one column off (half wrong in 3 more) · $0.015 | 11/21 (52%), 6 one column off · $0.04 |

- With Opus, the pipeline takes it from 67% to **86%**. Every miss in either version is one column off: it never
  guesses wildly, it miscounts by one.
- With Haiku, the crop doesn't help: it is the reading, not the picture, that fails. Haiku first is not good enough
  for wire positions yet; keep Opus for step checks.

### 4.2 Why it misses: the model looks at the coloured connector, not the tip

Without the pipeline, Opus's own reasons show it places **the black plastic connector** (or the wire's colour),
not where the **metal pin** goes in:

> "The black connector housing of the grey wire sits in the upper terminal strip, just right of the '45' label …
> roughly column 46. The column could be off by one because the housing hides the exact hole." (true: 45)

> "The red wire's black connector sits in the top half, between the printed column labels 35 and 40 and slightly
> closer to 40, which is about column 38." (true: 37)

> "It appears tilted, so the pin is likely at column 1, though it could be column 0 or 2." (true: 2)

The connector is about 2.5 mm wide and sits over the hole and its neighbour; seen at an angle it covers the next
column. The model also **snaps to a printed number** ("directly above the '50' column marking": true 49; "right above
the partly hidden '45' label": true 44).

The pipeline's explanation ("count holes from the nearest printed number") fixes most of these with Opus. The three
it still misses:

| Photo | True | Read | Why |
|---|---|---|---|
| IMG_2641 | column 7 | 6 | **Close-up sideways** (rotation tag, problem 12) |
| IMG_2645 | column 1 | 2 | Next to the "0": our prompt says numbers start at 1 (problem 11) |
| IMG_2651 | column 12 | 11 | Connector covering the hole; counted "one right of 10" |

### 4.3 Other findings

- **Half (top/bottom)**: Opus as it is gets the half right whenever it gets the column; with the pipeline it puts one
  end in the wrong half (IMG_2646, column 60 at the very end of the board). Haiku as it is puts 3 ends in the wrong
  half (the upside-down boards). The row letter (a–e / f–j) is the reliable way to tell the half.
- **Cost per photo**: Opus pipeline ≈ 3.5¢ (the close-up adds an image), Opus as it is ≈ 2¢, Haiku < 0.2¢.

---

## 5. What to change next (one at a time, each measured on the tune set)

1. **Board numbering**: the explanation says numbers start at 1 and run the same way on both halves. Say instead: the
   first column may be labelled 0 or 1, and the two halves may be numbered from opposite ends; read the number row of
   that half. (Targets IMG_2645-type misses.)
2. **Look for the pin, not the connector**: tell the model the black plastic connector is wider than the hole and
   hides it; the pin is at the connector's centre where it meets the board, and the wire leaves from its top. Ask for
   the columns on both sides of the connector before choosing. (Targets the connector misses.)
3. **Upright before reading**: ignore the phone's rotation tag for top-down photos; turn the image with code so the
   board's long side is horizontal (the hole grid gives the angle) and the numbers read upright (the + / − rail
   colours tell which way up). The close-up then always looks the same. (Targets IMG_2641; also the half confusion.)
4. **Mark the end, then count**: code finds the connector (dark blob at the end of a coloured wire) and the hole grid,
   draws numbered ticks on the columns near it in the close-up, so the model reads a tick number instead of counting
   holes. The same idea that worked for resistor bands.
5. **More photos**: 21 is a start. Aim for ~150: both wire colours, connectors at many angles, the lesson setups
   (`data/wires/step3_…`) with the Arduino in the photo.
6. Re-run Haiku after each change: if it reaches Opus's score, step checks go back to Haiku first (cheaper, faster).
7. Then the test set, once, for the numbers in the report.

The same photos can later score other models (`--model`; an open model such as Kimi, Llama or Gemma through a
connector): the photos, labels, crop and rules carry over; only prompt wording may need re-checking.

---

## 6. How to run

```bash
# wire ends on a bare board
python research/recognition/wire_board_eval.py --raw --model claude-opus-5-5   # the model as it is
python research/recognition/wire_board_eval.py --model claude-opus-5-5         # our pipeline (tune set by default)
python research/recognition/wire_board_eval.py --set test                      # once, at the end

# resistors
python research/recognition/resistor_eval.py --free                            # code stages only, free
python research/recognition/resistor_eval.py                                   # with the models
```

Use `.venv-research/bin/python`. Results: `research/recognition/runs/…/index.html`.

---

## 7. Geometry: code counts the columns (17 November, later)

The holes form an exact grid, so code can do the counting the models get wrong. `validator/board.py` already finds
the holes, works out the grid and fits a homography (the board warped flat). New in
`research/recognition/wire_geometry.py`:

- **The two halves** are the two 5-row blocks with the most holes (the printed numbers' row is left out).
- **The board's end**: the board has 65 hole columns; the 65 with the most holes are the board (stray blobs on the
  paper past the ends are left out).
- **This board's numbers**: printed number = hole column from the end − 3 (top half, left to right; bottom half,
  right to left). In the straightened image the upper half always counts up left to right and the lower half right
  to left, *whichever way up the photo was taken*, so the column number needs no "which way up" at all.
- **Which way up** (only for top/bottom half): on an upright board each rail has its blue line above its red one.
- Fixed in `board.py` on the way: a board standing upright in the photo found "up" and "down" as its two grid
  directions (angles compared mod 360 instead of mod 180); a grid could come out mirrored (a photo never is).
  All 173 tests pass.

### 7.1 Geometry alone (no model, free, ~1 s a photo)

Where the learner clicked the wire end, put through the grid: **18/21 columns right**. The 3 misses are clicks
between two holes (0.3–0.5 of a column off a hole) and one sideways photo.

### 7.2 Geometry + model ("hybrid")

Code straightens the board and writes the true number on **every column** in yellow (upper half's numbers above it,
lower half's below); the model only finds the wire end and reads the yellow number (`wire_board_eval.py --hybrid`).

| Model | As it is | Pipeline (crop) | **Hybrid (geometry + model)** |
|---|---|---|---|
| Opus 5.5 | 14/21 · $0.41 | 18/21 · $0.74 | **17/21 · $0.38** |
| Haiku 5.5 | 12/21 | 11/21 | 11/21 · $0.015 |

- Hybrid Opus is as good as the pipeline (17 vs 18, within one photo) at **half the cost**: one straightened image
  instead of a close-up plus the whole photo, and no Haiku box.
- Haiku is still at ~half right whatever it is shown: it reads the label of the connector's *middle*.

### 7.3 What is still wrong (looked at by eye)

1. **The model reads the connector's middle, not the pin.** IMG_2660: connector over 12–13, wire leaves to the lower
   right, so the pin is at the upper-left end: 13 (label right, model 12). IMG_2659 the same (49, model 50).
   The pin is at the end of the connector **away from where the wire leaves it**.
2. **Anchoring off by one on some photos.** IMG_2640: the yellow 46 sits over the printed 45 in the top half (the
   bottom half lines up). Counting from the board's end is fragile when the end column is in shadow or the fit is
   slightly off; the printed numbers are a second anchor.
3. A few labels may be off by one themselves (clicks between holes); they were read from the photos.

### 7.4 Next

1. **Code finds the pin**: the connector is a dark, elongated blob in the straightened image; the wire (coloured)
   leaves one end; the pin is the other end. Its column comes straight from the grid. The model then only confirms
   ("is the connector at the yellow 13?") or handles what code can't find.
2. **Anchor to the printed numbers too**: check that yellow 5, 10, 15… sit under the printed 5, 10, 15 (one cheap
   Haiku look or template matching); shift by one when they don't.
3. Then the full pipeline in the app: geometry first, the model's crop as the fallback when no grid is found.

---

## 8. The pin rule, geometry + pipeline, and code finding the connector (17 November, later)

### 8.1 One sentence that helps every version: where the pin is

"The metal pin is at the connector's end **away from where the wire leaves it**, at that end's middle." Added to the
prompt (`--pin-rule`), all on the same 21 photos:

| Opus 5.5 | Without the rule | With the rule |
|---|---|---|
| Crop pipeline | 18/21 · $0.74 | **19/21** · $0.70 |
| Geometry + model (numbered board) | 17/21 · $0.38 | **19/21 · $0.39** |
| Geometry + pipeline in one look (numbered board + crop + photo) | — | **19/21** · $0.64 |

| Haiku 5.5 | Without the rule | With the rule |
|---|---|---|
| Crop pipeline | 11/21 | 16/21 · $0.04 |
| Geometry + model | 11/21 | 17/21 · $0.015 |
| Geometry + pipeline in one look | — | **18/21** · $0.036 |

- The rule is the biggest single gain (it is exactly the "looks at the connector, not the tip" problem).
- Geometry gives the same Opus score at half the price, and lifts Haiku most (11 → 17–18 of 21).
- Opus pipeline and Opus geometry make **different** mistakes: they agree on 16/21 (15 right), and where they
  disagree one of them is always right.

### 8.2 Code finds the connector (no model)

`wire_geometry.connectors`: on the straightened board, dark blobs bigger than a hole (gaps from the glossy top
closed first). Found on 18/21 photos. Which point of it is the pin?

| Point used | Columns right (of 21) |
|---|---|
| Middle of the black blob | 12 |
| End away from the wire | 12 |
| **Base** (camera geometry: the connector stands up, so its top leans away from the point under the camera; the base is the blob's end nearest the photo's centre, half a width in) | **13** |

On its own the code is not good enough (it misses 3 connectors, takes another dark blob once, and is one column out
on ~4). As a **second opinion** it is very useful:

| Model's answer and code's answer (base or middle) … | agree | of which right | disagree (ask the learner) |
|---|---|---|---|
| Opus, geometry + pipeline in one look | 15 | **15 (none wrong)** | 6 |
| Opus, crop pipeline + pin rule | 14 | **14 (none wrong)** | 7 |
| Opus, geometry + model + pin rule | 16 | 14 | 5 |
| Haiku, geometry + pipeline in one look | 15 | 13 | 6 |

So: accept when the model and the code agree, otherwise ask (the app already asks the learner to say where a leg is
when it is unsure). On these photos that never confirms a wrong column with Opus.

### 8.3 Our numbers against the printed numbers

`wire_geometry.printed_shift`: slides a strip over the 3 rows outside each half and keeps the line with ~13 marks
(the printed 0, 5 … 60; a line of holes has 65), then checks they sit over the columns our numbering gives them.
Found on 40 of 42 halves; our numbering matched the printed numbers on all of them (shift 0). When the printed line
can't be found it keeps the count from the board's end.

---

## 9. Geometry first, the model where geometry is not sure — now in the app (17 November, later)

**Rule** (the learner's: "keep geometry; the model is to fine-tune it when geometry is not sure"): code finds every
connector and is **sure** of one when it is connector-sized (at least one hole cell) and three estimates of the pin
give the same column: the black blob's middle, its end away from the wire, and its **base**. The base uses the
connector's radius: a connector stands up, so in a photo from above its top leans away from the point under the
camera; the pin is at the blob's end nearest the photo's centre, moved in by half the blob's width (the radius).
Where code is sure, its column stands; elsewhere the model reads (numbered board + crop + photo, pin rule).

| `wire_board_eval.py --geometry-first` | Columns right | Settled by geometry alone | Cost (21 photos) |
|---|---|---|---|
| Opus 5.5 | **21/21** | 7 (all right) | $0.42 |
| Haiku 5.5 | 18/21 | 7 (all right) | $0.02 |

Caveat: these 21 photos were also used to find the rules (the board's numbering, the size check), so this is a
tuning score, not a test score. New photos are needed for the honest number (§5.7).

Fixes on the way: the RANSAC fit is seeded (the same photo always gives the same grid; one run had placed a shadow as
a "sure" connector); the straightened image was one row lower than the code assumed (columns unaffected; the code-only
base estimate went from 13 to 15/21 once fixed).

**In the app** (`code/validator/geometry.py`, used by `validator/arduino.check`):
1. `geometry.analyse(photo)`: straighten, number every column, check the numbers against the printed ones, find the
   connectors. **Trusted** only when the board has this board's 65 columns and its printed numbers are where ours say
   (at most one out, corrected); otherwise nothing from geometry is used and the check runs as before.
2. The model gets the numbered board first ("these numbers are exact: read them instead of counting"), then the board
   and Arduino close-ups and the whole photo; the breadboard explanation now has the pin rule.
3. After the model: a wire end within one column of a connector code is sure of takes code's column (the offset moves
   with it); when they agree, the reading counts as sure. Resistor and LED legs are never moved (no connector).
4. Each check records the geometry step (used or why not, connectors found, legs set by geometry).
On the learner's step photo b2c4 (blink step 3): geometry sure of column 13; with their earlier columns the board end
passes (it had been misread as 11 before any of this).

---

## 10. First real step checks with geometry, and fixes (17 November, late)

The learner's two step checks (blink steps 1 and 2, board held upright in the photo):

| Problem seen | Why | Fix |
|---|---|---|
| The close-up showed empty columns 25–45; the parts were at 10–20 ("LED not visible") | Haiku's box was wrong on an upright board | **Geometry makes the close-up**: on the straightened board, the columns where something sits (much more coloured or darker than the board's usual column) ±4, cut from the full-size photo at 56 px a column, with the yellow numbers. Haiku is only asked when the step wires to the Arduino |
| The resistor was read as "bottom half" | Which way up came from the rails' colours, but this board's rails clip on either way round (red above blue in one photo, blue above red in another), and the board itself is printed the same both ways | **The half with the parts is the top half**: the straightened board is turned round so that half is on top (blink builds in one half) |
| A frame that is blurry means "take it again" | One photo per check | **A few frames**: the app keeps the frames taken while lining up where the board was found; with the photo that takes itself go the 2 sharpest others. The server reads the sharpest one geometry knows the board on, sends one more as a second view, and asks for a retake only if none will do |

Re-run on the same two photos: step 1 resistor in the top half, column 13 (one bent leg unsure), cost 3.5¢ (was
6.5¢: no Haiku); step 2 LED in the top half, its legs hidden under its body from straight above: unsure (honest),
the learner is asked. Also: the live outline (board and Arduino found by their corners) now has to have found the
board before the photo takes itself.

---

## 11. The Arduino's pins (17 November, late)

The learner's check of blink step 3 read **pin 12; the wire was in 11**. A labelled set started from the checks'
own photos: `data/arduino_pins/<pin>/` (pin11: 3 frames, pinGND: 6), scored by
`research/recognition/arduino_pin_eval.py` (the real step check, the pin it reads against the folder).

**Why it is off by one:** the labels and their little gold dots are printed on the board, but the black header and
the wire's connector stand 1–2 cm above it. In a photo from above (the Arduino away from the photo's middle) the tall
parts shift against the print (parallax): on the close-up the socket openings sit about half a socket past their
dots, the connector's top a whole socket. "The label next to the connector" is then one off, always towards the
edge of the photo (AREF here).

| Prompt for an Arduino pin | Right (of 9) |
|---|---|
| Before ("which pin socket is it in?") | 4 (11 read as 12 ×3, GND as AREF, 1 not read) |
| + "the connector leans away from the photo's middle; its socket is under its other end" | 4 |
| "Don't take the label next to it: **count the header's own openings** from its end (AREF, GND, 13 …)" | 6 |
| Both: count the openings, and the opening is under the connector's end that meets the header | **8** |

The one left: a spare frame with the Arduino almost out of the picture (no reading: right to say so). Tuning score
on 9 photos; fresh photos needed. Also fixed: the live camera missed the learner's Duemilanove in warm light (its
dark blue reaches V 10–20; the range began at 25): found in 8/9 frames with it, 0 without.

### 11.1 Fair test on new photos (18 November)

43 new photos of the Arduino with a wire (15 different pins: 0–12, GND, AREF; the Arduino in different places in
the frame), labelled by clicking (`data/arduino_pins/board/labels.json`), none of them used to find the rule.
`research/recognition/arduino_pin_eval2.py`: the step check's Arduino close-up (Haiku box, cut from the full photo),
then the pin question with or without the rule (`arduino.PIN_HOW`).

| Model | Before (no rule) | With the rule (count the header's openings; the one under the connector's end at the header) |
|---|---|---|
| **Opus 5.5** | 39/43 (all 4 misses one socket towards 0) · $1.14 | **43/43** · $1.25 |
| Haiku 5.5 | 25/43 (12 one socket off; also "12" read as "2": the digits are printed stacked) · $0.07 | 35/43 · $0.08 |

The rule holds on photos it was not tuned on. Opus stays first for step checks; Haiku is not good enough for pins.

---

## 12. Resistors: the learner's photos (18 November)

The 23 photos in the "220" folder are **270 Ω** (red-violet-brown-gold: the second band is clearly violet; earlier
checks had found 270 too): moved to `data/resistors/270/`. `resistor_eval.py --set all` (HEIC converted with sips;
the converted copies no longer counted twice):

| Outcome (23 photos, mostly from about 30 cm, resistor small in the frame) | Photos |
|---|---|
| Right and sure | 6 |
| Right but marked not sure | 2 |
| Wrong and sure | **1** (brown multiplier read as black: 27 Ω) |
| Wrong, marked not sure (not used) | 3 |
| Bands or body not found (resistor too small, or end-on) → the app asks for a close-up on white paper | 10 |
| Colours make no value | 1 |

Safe (1 confident mistake in 23) but it reads only about a third of these far photos; close-ups (§ earlier: 5/7)
do much better. Other values are untested: the Wikimedia download was rate-limited after 5 photos.

---

## 13. Whole-flow test, 18 November: blur, the LED's hidden leg, the outline

From the learner's run (blink steps 1–4, 15 live frames, 7 checks):

| Seen | Why | Fix |
|---|---|---|
| Steps 3 and 4 "unsure" first ("pin header blurry"), right on the retake | The photo took itself when the **board** was sharp; nothing looked at the Arduino. Sharpness (Laplacian, 1200 px): unreadable photos board 302 / Arduino 1,083; readable ≥ ~800 / ≥ ~3,300 | The live check also measures the Arduino's box; the photo takes itself only with board ≥ 500 and Arduino ≥ 1,500 ("Hold still, tap the Arduino to focus"). Spare frames are ranked by the weaker of the two |
| LED short leg never read | From above the LED's body covers both legs | `_hidden_leg`: an LED leg read unsure one or two columns from its sure other leg, same half, is taken (its legs are one column apart). Re-run of step 2: the short leg worked out (column 35), step passes |
| The board/Arduino had to match the outline | — | The app sends where its outlines are; the live check only wants the board's holes inside the board outline (7% margin) and the Arduino's middle inside its outline; code finds the exact edges in the photo afterwards (geometry; the Arduino by its blue board) |
| — | — | When Haiku's header box finds no Arduino, code cuts the Arduino out by its blue board (Haiku's tight header crop stays first: it is what scored 43/43) |

Open: two step-3 photos taken 30 s apart read pin 12 and pin 11 (asked the learner which it was).

---

## 14. Geometry for the Arduino: overlay on a reference of the same board (18 November)

The model kept wavering on pins next to each other (the same photo read 11, 12 or 13; pin 11 was right). Code
couldn't count the header's openings in the raw photo (black in black, half covered), and the gold dots by the
labels were confused with other gold pads. The learner's idea: once the gather check knows the board, use what all
boards of that kind share, and overlay to find the board's rotation.

`code/validator/uno_overlay.py`:
1. **Overlay.** The Arduino in the photo (its blue board, or the whole photo) is matched to a reference photo of the
   same board by SIFT features of its print (text, chips, pads); RANSAC gives the homography: position, rotation, which
   way round, slant, in one go. Reference: `code/graph/parts/arduino/refs/arduino-duemilanove.jpg` (+ `.json`, made by
   `research/recognition/uno_reference.py` from the clicked photos).
2. **The openings.** In the straightened photo the header is a straight row; a comb of the header's known shape (16
   openings 2.54 mm apart, 1.6 spacings between 8 and 7) is slid along it until its teeth sit on the dark openings,
   the spaces between them on lighter plastic, and the spots past both ends and in the 8/7 gap on no opening.
3. **The names.** Each pin's name is written in yellow just outside the header with a line to its opening; the model
   gets this image first and reads the name at the connector.

| On the 43 clicked photos | |
|---|---|
| Overlaid on the reference | 40 (3: no blue board found) |
| Pin nearest the click, positions learned from the other photos | **40/40** |

| The step check on the 12 photos from the learner's checks (not used to make the reference) | Right | Sure and wrong | Cost |
|---|---|---|---|
| No overlay, one read | 8–10/12 (varied run to run) | 1–2 | $0.63 |
| No overlay, read twice (disagreement → ask) | 9/12 | 0–1 | $1.20 |
| **Overlay, one read** (run twice) | **11/12 both times** | **0** | $0.69 |

The one left is a frame with the Arduino almost out of the picture (no reading: right). The second read is off
again (`PINPOINT_PIN_TWICE=1` turns it on). Only the Duemilanove has a reference so far; another board needs one
reference photo and a few clicked photos (the check works as before without one).

### 14.1 More boards (18 November)

The database has 44 boards. By how a wire meets them: **Uno-shaped with female headers** (Uno R3, R4 Minima/WiFi,
Uno WiFi Rev2, Leonardo, Duemilanove, Zero, Due, Yún, Mega: this overlay); **plugged into the breadboard** (Nano
family, ESP32 DevKits, Pi Pico, MKR, Pro Mini, Blue Pill...: the wires go into breadboard columns, so the breadboard
geometry already covers them); **Raspberry Pi** (2x20 male pins: needs its own template); micro:bit and Opta (rare).

References from openly licensed top-down photos on Wikimedia Commons (`code/graph/parts/arduino/refs/CREDITS.md`),
made without clicked photos: the two ends of the header row read once off a pixel grid, then the comb finds the
openings (`uno_overlay.build_from_row`). Header layouts per board (`LAYOUTS`): Duemilanove 16 openings (AREF..8 |
7..0); Uno R3 and later 18 (SCL, SDA, AREF, GND, 13..8 | 7..0).

| Board | Reference | Recognised (synthetic phone photos: any rotation, scale, slant, blur, darker) | Labels at the openings |
|---|---|---|---|
| Duemilanove | learner's photos | all 11 of the learner's photos with the board in view picked it (none mistaken for another) | — |
| Due | Commons, Arduino SA | 6/6 | 6/6 |
| Leonardo | Commons | 6/6 | 6/6 |
| Uno R4 WiFi | Commons (slightly angled: faint openings) | 6/6 | 0/6 within 0.4 opening (about 0.4 off along the row) |

Not yet: the Uno R3 and the Mega 2560 (Commons has them only at an angle or as a clone); the R4 WiFi needs a straighter
photo. On the learner's Duemilanove, the step check scored 11/12, 11/12 and 9/12 on three runs: the labels were right on
the miss (the connector leans over the next opening and the model took that one). Next: code tells which opening the
connector covers (the plastic between openings it hides; its base is at the end away from the wire), as on the
breadboard.

### 14.2 The Mega, both header rows, and teal boards (18 November)

- **Mega 2560** (newer teal print): a reference from a straight-down product photo the learner found (licence unknown,
  so it is kept out of git: `data/board_refs/local_refs/`, loaded with the repo's references). Its main row is 26
  openings: SCL..8 | 7..0 | 14..21; the gap before 14 is 2.0 spacings (fitted: 2.0 put the row's ends on the header,
  1.6 slid it a whole opening). Turned 170 degrees in a synthetic phone photo: recognised, both rows labelled right.
- **Both header rows.** References now hold several rows: the digital header and the power + analog header
  (Duemilanove: RESET, 3V3, 5V, GND, GND, VIN | A0-A5; Uno R3 / Leonardo / R4: NC, IOREF, RESET, 3V3, 5V, GND, GND,
  VIN | A0-A5; Mega: ... | A0-A7 | A8-A15; Due: ... | A0-A7 | A8-A11, DAC0, DAC1, CANRX, CANTX). Checked by eye on each
  reference: right on the Due, Leonardo and Mega; the R4 WiFi's power block looks one opening off (its photo is
  angled).
- **Which way round:** the overlay finds the board at any rotation, upside down included.
- **Finding the board in the live camera:** the colour range now starts at hue 84 (teal boards, Mega Rev3: 89), the
  shape may be up to 2.4 : 1 (the Mega is 2.06 : 1), and a board must be "busy" (edge density at least 0.06: the
  learner's Arduinos 0.11-0.26, dark clothing that matched the colour 0.01-0.03). The 21 photos without an Arduino:
  none found; the 55 with one: 52 found.

### 14.3 Uno R3 and a straight Uno R4 WiFi (18 November)

- **Uno R3** (the most common board, card `arduino-uno`) and **Uno R4 WiFi**: references from straight-down product
  photos the learner pasted (licence unknown: kept out of git in `data/board_refs/local_refs/`). Both rows fitted
  with the tight comb (the loose one slid the Uno's digital row a whole opening, past pin 0); every pin checked by eye
  against the printed labels.
- A local reference **replaces** a repo reference of the same board: the R4 WiFi's angled Commons photo (whose power
  row was one opening off) is no longer used when the straight one is there.
- **Recognition:** six references, six synthetic phone photos each (tilted, turned 0-290 degrees, blurred,
  darkened): 36/36 recognised as the right board. The learner's 55 Duemilanove photos: 53 Duemilanove, 2 no board
  found (as before), never the Uno R3, although the two boards look alike.

## 15. The LED leg hidden under the body: a second photo from the side (24 November)

**The problem.** From above, an LED's body hides a leg. In the whole-flow run of 24 November the hidden leg was
guessed as column 27 (one column from the read leg, "an LED's legs are one column apart") and called sure; the next
step's photo showed it in 28. The guess now stays unsure and the learner is asked (`arduino._hidden_leg`).

**Geometry from above alone does not settle it.** 15 learner photos of an LED, both legs labelled
(`data/leds/led_labels.json`, `research/recognition/led_eval.py`):
- the learner's LED legs are 3-5 columns apart, not 1: one leg is usually bent out (seen), the other goes straight
  down under the body, and the bent leg tilts the body, so it does not stand over its own base;
- `geometry.leds` (the coloured body, its base from the lean away from the camera, legs half a column either side):
  both legs right 0/13; the hidden leg in the predicted pair 3/9; under or next to the body always (13/13 bodies
  found of 14): a short list of 3-5 columns, not an answer.

**Two photos of the same position: from above, and low from the side (30-45 degrees, from the near long edge).**
The board is flat, so its hole grid straightens from any angle: all 10 side photos straightened and matched the
printed numbers (`geometry.analyse`). A leg's tip is at board level, so in the straightened side photo it lands on
its true hole; from low down the legs are seen under the body. 10 positions (`data/leds/pairs/labels.json`):

| Read by | Both legs right | Of those, sure |
|---|---|---|
| Opus, the photo from above alone (straightened, numbered) | 9/10 | 1 |
| Opus, both photos (straightened, numbered, centred on the LED) | **10/10** | **10** |
| code alone, tracing the legs in the side photo (`geometry.led_legs_side`) | 2/10 | - |

About 2 cents a position. Code finds and straightens both photos and centres both close-ups on the LED (the
body found from above: `analyse(..., around=columns)`, the half chosen by where the body is); the model reads the
holes the legs go into. Tracing the thin grey legs in code found the right holes visually in several photos but was
one column off or lost a leg in most: kept as research, not used.

Notes: `analyse` is not thread-safe (it seeds OpenCV's random generator): straighten photos one at a time.
**In the app (24 Nov).** Only a step that puts an LED into the board asks for it (`arduino.shots` adds "side"):
after the photo from above takes itself, the camera says "Now low from the side, aimed at the LED" and the side photo
takes itself too (`board.side_hint`: the board's holes found, seen at a slant: the spacing across the rows over the
spacing along them, from above 0.99-1.00, the learner's side photos 0.84-0.95, so at most 0.96; sharp at 200, as the
side photo's far rows are out of focus: 227-864 all read right). The step check reads the LED's legs from both
(`validator/led_side.py`) and puts the two columns on the legs: a leg read for sure from above keeps its column, the
other leg takes the other; else the model's long leg; the side reading unsure changes nothing. Checked on two pairs
through the whole step check: 20/23 and 41/44, right (about 5.5 cents a check).

## 16. The Arduino read as another board (24 November run)

One of the four step-3 photos was overlaid on the Leonardo's reference: 58 matched points, but along a line, so the
fit was degenerate (the board squashed flat), and it won on point count; the Uno layout's names (SCL, SDA...) were
drawn on a meaningless image. `uno_overlay._plausible` now rejects such fits: the reference mapped into the photo
must be convex, of a sensible size (5%-400% of the crop) and not squashed (shortest side at least 15% of the
longest). The four photos: all Duemilanove now. Recognition test (`research/recognition/overlay_refs_test.py`):
the six references 6/6 each, the learner's 55 photos 53 Duemilanove and 2 not found, as before.
The other three photos: the labels sat on the openings; the red wire's end, bent in from above, lands between 13
and 12 (two photos) or near AREF (one): which opening it is in is the open question there.

## 17. The Arduino's pin labels a socket off; the learner's wire colours (25 November run)

Run of 25 Nov: step 4 (signal wire) passed as pin 13, step 5 (ground wire) was finally passed as GND, but the red
ground wire was in AREF (the learner). Two causes:

1. **The pin labels were drawn in the wrong place.** The comb that finds the header's openings in each photo searched
   up to 2.5 sockets along the row, and the Duemilanove's reference row was where the connectors had been clicked
   (their tops, about half a socket from the openings). The header is black plastic with black openings, so a comb
   slid by one or more sockets often scored best: even on the reference photo itself it slid 2.5 sockets. The
   printed labels on this board are also about 0.7 of a socket from their openings.
   Fix: the reference row rebuilt on the openings themselves (`add_row`, tight, from the reference photo), and in a
   photo the comb only nudges the row by under half a socket (it can no longer jump to the next opening; the SIFT
   overlay already puts the row within a few pixels).

   | The 43 clicked photos: the pin label nearest the click | |
   |---|---|
   | Before (connector-click row, comb ±2.5 sockets) | 28/43 (the misses one socket towards AREF, a few 1.5) |
   | **After** (openings row, comb ±0.4) | **43/43** |

2. **The step check did not know the learner's wire colours.** The lesson's ground wire is black; the learner's was
   red (their green was the signal wire). With no black wire in the photo, Opus took the green one for the ground wire
   ("No black wire; assumed the green wire"). The app now sends its colour swaps with the step check
   (`state.theirs`: "black wire" → "red wire") and the prompt names them.

   Step 5 re-checked (both photos): before GND / 12, with the new labels only GND / GND (the wrong wire), with the
   labels and the colours **AREF** (last photo) and **11** (first photo): both "not GND", as the learner said.
   About 7¢ a check.

Also from this run: the outlines are two again (breadboard and Arduino), but only roughly: beside the Arduino the
board's middle has to be inside its outline (its holes' extent is pulled towards the Arduino by the Arduino's own
dots), and the Arduino's middle inside its box. On the run's 12 step photos, framed for the old single frame, 7 would
have taken themselves (4 of the others are steps without an Arduino wire, where it is not asked for).

## 18. Which half is "top": set once per lesson, kept by the rails (26 November run)

The resistor was in the half the learner calls top (A–E as they hold it), columns 25 and 29; the check said
"bottom half". This board is printed the same both ways round (each half has A–E at one end and F–J at the other),
so "top" is a choice: geometry picked the half with the parts. A warm light over one end of the board counted as
"parts" in the other half (the colour test compared with the whole board), the board was turned round, and the
resistor came out on the bottom. The next photos (the LED) came out the other way, so the LED was "top" and no
longer matched the resistor's "bottom".

- Parts are now found against the board right around them (coloured and dark against the next few columns), so a
  warm light or a broad shadow no longer counts.
- Which way up is set once per lesson and kept: the first clear photo (parts clearly in one half) decides; the
  rails (blue line above red, `upside_down`) say the same physical half in every later photo, and the decision goes
  back and forth with the app (`state.orient`). The LED's side photo uses it too, and the LED's half comes from the
  step check.
- Replayed on all 15 step photos of 24, 25 and 26 November in order: every one the same way up as the parts (the 26 Nov
  resistor now in the top half).

Also from this run: Pip worked out the LED's short-leg column itself (29, the resistor's own column). The app now
fills in the lesson's other columns from the checked ones (10 → 29 and 14 → 25: the same shift the other way round,
so 15 → 24) and gives Pip the step in the learner's columns (`step_their_way`); Pip is told never to work one out.

## 19. Board geometry in the database; layout as numbers; new boards (26 November)

- **In the database.** Every board's geometry sits under its part: `(:Part)-[:HAS_GEOMETRY]->(:BoardGeometry)`
  (`graph/parts/arduino/board_geometry.py`): its header rows and where each pin's opening is on its reference photo,
  which photo, kept where (repo, or local for unknown licence / the learner's own), source and licence, how it was
  made. `./pinpoint db geometry` loads them (`db load` and `db check` include them); a reference made or changed is
  saved straight away; the overlay reads the database, the files as the fallback. 6 boards with a photo.
- **The layout as numbers** (the learner's idea: metadata, not pictures). Every Uno-shaped board follows Arduino's
  shield standard, so its rows are stored as numbers too: the form ("uno") and each opening in mils from the board's
  edges (`validator/board_layout.py`), also for boards with no photo (R4 Minima, Uno WiFi Rev2, Yún, Zero: 4 more,
  status "standard").
- **Can the numbers place the pins in a photo by themselves?** Measured on 47 photos of the learner's Duemilanove
  against its photo overlay: from the blue board's outline, the pins land **1–2 openings off** on average, and a
  third of the photos came out turned round (the USB end mistaken). Measured on the straight reference photos, the
  same pin sits up to half an opening differently against the found outline from board to board (rounded corners,
  the outline not exact). So no: the photo overlay (the board's own print, matched point by point) is what places the
  pins to a few pixels; the numbers are the layout itself.
- **A reference made automatically from a learner's photo** (Opus reads the row ends on a pixel grid, code fits the
  openings, Opus checks the drawn names on close-ups of the ends): 0.3–0.8 openings off on average, worst pin up to 1.8,
  on 7 photos of the Duemilanove measured against the real reference; the check let some bad ones through. Not good
  enough to name a pin, so it is not switched on (`research/recognition/board_ref_auto.py`). A new board still needs a
  straight photo and its two row ends read once (`uno_overlay.build_from_row`), then it goes into the database.

### 19.1 Photos from Wikimedia Commons for the boards without one (26 November)

Openly licensed, straight-down photos found on Commons and made into references (row ends read once off a grid, the
comb fits tight): **Uno R4 Minima** (Arduino, CC BY-SA 3.0; its first power socket is printed BOOT, so it has its own
row layout `power-analog-boot`), **Yún** (Arduino SA, CC BY-SA 3.0), and a straight **Uno R4 WiFi** (Arduino,
CC BY-SA 3.0), which replaces the product photo of unknown licence (now in git). Fits: contrast 81–111 (the
Duemilanove's dark header: 22–32); the names drawn on each photo sit on their openings and match the print.
Recognition, synthetic phone photos of each reference: all 8 boards 6/6; the learner's 55 Duemilanove photos: 53
Duemilanove, 2 no board, none taken for another. Not on Commons: the Uno WiFi Rev2 and the Zero, and the Uno R3 only angled or as a clone. The **Uno WiFi Rev2**: a
straight product photo the learner pasted (licence unknown, kept out of git): contrast 173 / 86, names on their
openings; with it all 9 boards 6/6, the Duemilanove photos unchanged (53, 2 no board). The Zero: numbers only.

### 19.2 A new board's reference found on the web by code (26 November)

When the parts check sees an Uno-shaped board with no reference, `validator/board_ref_web.py` looks for one in the
background: Wikimedia Commons is searched (free licences only; titles that say angled, back, side, enclosure left
out); Opus looks at each candidate on a pixel grid (is it this board, straight from above, where each header row's
first and last openings are); code fits each row's openings, both ways round (the gap between blocks is off-centre,
so the wrong way scores lower: the Yún prints no labels by its headers and one run read its row backwards); a row
whose openings do not stand out (contrast under 32) is dropped, the digital row must be there, the rows must run the
same way and agree on the spacing, Opus checks the drawn names on close-ups of the ends, and no known board may be
mixed up with it. Then it is saved to the repo's references (with its credit) and the database (status "auto").
Nothing usable: looked for again after 30 days.

Measured on the 5 Commons photos made into references by hand (two runs, about 25¢ each):

| Board | Rows kept | Worst pin, run 1 / run 2 (openings) |
|---|---|---|
| Due | digital (power row dropped: contrast 26, it was 0.85 off) | 0.04 / 0.16 |
| Leonardo | both | 0.16 / 0.15 |
| Uno R4 Minima | both | 0.16 / 0.22 |
| Uno R4 WiFi | both | 0.12 / 0.15 |
| Yún | both | 0.09 / 0.09 |

Before the rules above: Opus's own check passed the Due's power row 0.85 off, and a backwards Yún row (17 openings
at its ends); the contrast and both-ways fit are what stop those. End to end on Commons for the Leonardo: 6 free
photos found, the first refused (not straight), the second kept: the one chosen by hand (about 8¢). The Zero: no
photo on Commons.

## 20. Speed (2 December)

Measured where the wait goes (the learner: "why is it so slow"). A step check on the server, Arduino step: about 23 s
(Opus reading the photos 12.5, Haiku finding the board and the Arduino 6.0, code 2.8); an LED step another 6 s (the
side photo's read, after the main one); the parts check about 16-23 s after tapping Check (the first look, then the
resistor close-up read after it).

| Change | Before | After |
|---|---|---|
| No Haiku when code found both the board (geometry) and the Arduino (the pin overlay) | 22.8 s | 18.2 s (Arduino step) |
| LED step: the photo from above checked as soon as it is taken; the side photo joins the running check, read alongside the main read | about 17 s after the side photo | 6.1 s after it |
| Parts check: photo 1 checked as soon as it is taken; the resistor close-up sent as soon as it is taken, with that check's question | 23.3 s after tapping Check | 5.7 s (14 s on a cold server) |

Same results: the reads are the same calls with the same inputs, only started sooner. Tried and not kept:
- smaller photos (2400 px, JPEG 85: 1 MB -> 333 KB): on 16 step photos 4 came out differently (an Arduino not
  recognised, connector ends sure or not); recompressed at full size: 15/16 the same for only 16% smaller. Kept as they are.
- the resistor close-up read on its own, without the first check's question: unsure (read 220 as 720), so read again:
  slower. It is sent with the first check's question instead, as soon as that check is back.

### 20.1 Several learners at once

The server answers each request on its own thread, and most of a check is waiting for the model, which takes many
calls at a time. Measured on the Mac (4 Arduino step checks sent at the same moment, the learner's photos): one on its
own 10.7 s; four at once 13.7-17.9 s each (all done in 17.9 s), so about 1.5 times slower, not 4 times. What they share
is the computer's processor for code's part (straightening the board, the Arduino overlay: a few seconds of image
work each), and Python runs much of that one thread at a time. For more learners: run the server on a machine with
more cores (the Hetzner server), the image work in separate processes, and keep an eye on the model provider's
per-minute limits (each check is one or two Opus calls with several images).

## 21. "It didn't find the resistor" (2 December run, 7-segment lesson)

It did: Haiku and Opus both read the close-up red, violet, brown, gold = 270 ohm, which is right (the learner thought
it was 220). Two faults after that:
- **The value was refused.** The lesson's rule for its resistor came out "not in series with an LED: keep the lesson's
  value" (330 ohm, within 10%), because only a part of category "led" counted as an LED; the display's card is
  category "display". A display made of LEDs (7-segment, LED bar, LED matrix) now counts too, with a plain LED's
  electrical figures when its card has none: the display's resistor may be 150-600 ohm, as for an LED (Blink).
  The run re-judged: every part found, no questions.
- **The question said "I can't see a resistor"** when it had seen one and refused its value. When a part is refused
  for its value, the question now says so: "I can see a resistor, but it won't do here: (why)".
Also: rebuilding a lesson kept its "verified" mark only in the catalogue row, not in the record (fixed, the mark is
set before the files are written; Blink rebuilt and still verified).

## 22. The 7-segment build (3 December run)

- **Top-half steps gave the bottom half's numbers.** On the learner's board the bottom half counts the other way, so
  the display sat in 31-35 on the top half and 29-25 on the bottom. The step check sent "their columns" as numbers
  only (10 -> 29), so the top half's steps said "column 29 on the top half" (it was 31) and Pip guessed others (30,
  31: wrong). Now each column carries its half ("10t" -> "31t", "10b" -> "29b"); the app reads "on the top / bottom
  half" in each sentence to pick the right one, and fills in a half's other columns from that half's own.
  Replayed: step 4 "column 29 on the bottom half ... column 31 on the top half", step 6 "column 34 on the top half".
- **"At position 12 on the blue rail".** A rail has no numbered places. The lesson writer is now told so (say the
  rail's colour and edge, any hole along it), and a code check sends such words back (W6). Also: every column is
  said with its half, and a part with many pins names each pin by where it is on it ("the display's second top pin
  from the right, segment a, in column 14 on the top half"). The lesson was rewritten (13 cents): one wire a step,
  each pin named, the decimal point at the bottom right so the display goes in the right way round.
- **The display step asked for the LED side photo.** That photo is for a two-leg LED (its body hides a leg); a
  display's name has "LED" in it. Now only a part with two LED legs, not a display, bar or matrix.
- **Wires swapped between Arduino pins were refused.** Right for this lesson: each wire decides which bar lights, and
  the sketch's pin list is fixed (pin 1 is also the USB upload). Accepting a swap would need the sketch's pin list
  changed to match (not done).
- **The resistor's leg read as column 26 for sure, said to be in 27.** The leg was bent diagonally into the hole
  (between 26 and 27 from above); a bent leg should come out unsure and be asked. Open.
- **Pip said "everything is in the right place" before the check had come back** (twice on step 5; both checks
  came back wrong), after several steps had passed in a row. Pip is now told a step has a result only when the check's
  message arrives after the latest photo, never to guess from earlier passes, and that a tap on Next or Check means a
  new photo; the app's messages for a new photo now say "NO RESULT YET".
- **"The display's short leg (-)"** meant its segment c pin: the leg names (A long leg, C short leg, a / b a wire's
  ends) were used for every part. Now by the part: an LED's legs, a wire's ends, a resistor's legs, a display's
  "segment c pin", "decimal point pin", "common pin", anything else "pin X".

### 22.1 The rest of the 7-segment build (3 December)

- **Pip kept saying "everything is in the right place" before the check** (six times after the instruction above):
  telling the voice model was not enough. Now the app holds Pip's voice and captions while a step's photo is being
  taken and checked (they go to the transcript only, as "held"); the result is told to Pip after it is back. The
  "hold the phone over the board" line is gone (the camera screen shows how).
- **The Arduino pin close-up was the white table**: the photo was blurry over the Arduino, the overlay could not
  match it, and Haiku's box for the header missed the board. A close-up with too little of the board's blue is now
  replaced by code's own cut-out of the Arduino.
- **The ground wire (their green) was looked for as the lesson's yellow**, and a loose yellow wire was taken for it.
  The model is told the learner's wires can be any colour and two can share one: find the step's wire by where it
  goes (the one new since the parts already on the board) and follow it end to end.
- **Wire ends named as display pins** ("the Segment d to pin 5's segment a pin"): the wire's name says what it joins;
  a wire's ends are named first, by its type.
- Tracing one wire among eight crossing ones is the hard part (the learner). Next idea: what is NEW since the last
  checked photo, found by code: both photos straightened (the board by its holes, the Arduino by its overlay), the
  hole or pin opening that changed is the new wire's end.

### 22.2 Fade run (3 December): repeats, a wire taken for another, pins one off, slow

- **Pip said the same sentence three times**: the learner tapped Start building five times, and each tap went
  through Pip ("call start_building"), which answered by repeating itself. Buttons on the screen now act at once in
  the app (Start building moves on; Check runs the check) and Pip is told what happened.
- **The ground wire was read where the step before's wire goes** (pin 9, column 23, twice). Two wires cannot share
  an Arduino socket: a pin read that an earlier wire is already in gets one more look, told it is taken; if the
  model still says so, that wire's ends are unsure and the learner is asked. Replayed: "wrong: in pin 9" became
  "pin 9 already has the earlier wire in it ... where does this one go?".
- **A wire in pin 9 read as 8, then as 10**: the connector leans in the photo and sits between two labels. A pin
  read one socket from where it should be is now asked ("is it in pin 9?") instead of called wrong.
- **Slow parts check** (photo 1: 20 s, of which 6.5 s the model): the band reader ran on the photo of all the parts
  (about 11 s) although the resistor close-up was on its way, and read the bands again. When a close-up follows,
  the first look no longer reads bands.
- Next (the learner's point: tracing one wire among many): find what is new since the last checked photo by code.

## 23. Kimi against Opus (3 December)

Asked: would a smaller or open model be faster? Kimi (Moonshot) through its API (`gather_vlm.ask` sends a model named
`kimi-...` there; MOONSHOT_API_KEY in .env). The account offers kimi-k3.1-pro and kimi-k3 with images; both always
think first (it cannot be turned off; `reasoning_effort` low used). A first test: kimi-k3.1-pro read the right pins
(GND, 9) in 39 s, kimi-k3 the wrong ones (13, GND) in 47 s. The three labelled sets, kimi-k3.1-pro, the same method
as the Opus runs:

| Set | Opus | kimi-k3.1-pro | Seconds per answer (median), Opus / Kimi |
|---|---|---|---|
| Wire ends on the bare board, geometry first (the same 14 tune photos) | **14/14** | 10/14 (column 11, one off 3) | 10.9 / 20.2 |
| The LED's legs from two photos (10 pairs) | **10/10** | 9/10 (the miss sure: 29 read 28) | — |
| Arduino pins on the 43 clicked photos (the step check's pin rule) | **43/43** | 35/43 (7 one socket off) | 14.3 / 24.2 |

Kimi is both less right and slower here: about twice as slow (it thinks first, always), with sure-wrong answers. Not
used. Hosting a model ourselves was costed (Modal): the full Kimi (about 1 trillion parameters, 600 GB) needs 8 big
GPUs, about $36-50 an hour; the small open Kimi-VL (16B) one GPU, about $2 an hour (`research/recognition/modal_kimi.py`,
not started: the account needs a card for that GPU). Given the larger Kimi's results, the small one is unlikely to
come close; the faster way is less to read per check (code doing more, shorter answers), not a different model.

### 23.1 Kimi in detail (kimi-k3.1-pro, 3 December 2026)

**Set-up.** Moonshot's API (`https://api.moonshot.ai/v1`, OpenAI-style chat completions, photos inline as base64
data URLs). `gather_vlm.ask` sends any model named `kimi-...` there (`ask_kimi`), so every existing test runs with
`--model kimi-k3.1-pro`. The K3 models always reason before answering; `reasoning_effort` low (the default is max:
with 2,000 output tokens the first test spent them all on reasoning and returned an empty answer after 64-84 s).
Output tokens allowed: at least 16,000.

**Re-run:**
```
python research/recognition/wire_board_eval.py --geometry-first --model kimi-k3.1-pro
python research/recognition/led_pair_model.py --model=kimi-k3.1-pro
python research/recognition/arduino_pin_eval2.py --rule new --model kimi-k3.1-pro
```
Runs: `runs/wires_board/20261203-221440-geofirst-k3.1`, `runs/arduino_pins2/20261203-221440-new-k3.1` (Opus:
`runs/wires_board/20261117-224550-geofirst-opus`, `runs/arduino_pins2/20261118-000205-new-opus`).

**Wire ends (geometry first; the model only where code is not sure), 14 tune photos:** Kimi 10/14 right with the
half (11/14 the column), Opus 14/14. Misses:
- IMG_2640: column 45 top read 46 by code's geometry (sure), not by Kimi (code has changed since the Opus run of 17 Nov;
  to look into separately)
- IMG_2641: column 7 top read 6 bottom (and 46 bottom): the wrong half and one off
- IMG_2646: column 60 top read 0 top / 60 bottom: the wrong end of the board
- IMG_2656: column 4 bottom read 5 bottom: one off

**The LED's legs from the photo from above and the one from the side, 10 pairs:** Kimi 9/10, Opus 10/10. Miss:
IMG_2909+IMG_2910, legs in 29 and 33 read 28 and 33, marked sure (it would not have been asked).

**Arduino pins, 43 clicked photos (the step check's pin rule, header close-up):** Kimi 35/43, Opus 43/43. Misses
(wanted -> read): IMG_2707 GND -> AREF, IMG_2725 6 -> 2, IMG_2726 5 -> 4, IMG_2727 5 -> 7, IMG_2734 2 -> 1,
IMG_2735 2 -> 1, IMG_2736 1 -> 0, IMG_2737 1 -> 0. Seven of the eight are one or two sockets off, mostly towards 0
(the end of the header), the parallax error the pin rule is there to correct.

**Speed (seconds per answer, median):** wire ends 20.2 (Opus 10.9), Arduino pins 24.2, mean 27.3 (Opus 14.3). The
first single-photo test: kimi-k3.1-pro 39 s, kimi-k3 47 s.

**Cost:** well under $1 for all three sets (the account's balance is the measure; prices are not yet in
`KIMI_PRICES`, so the runs show $0).

**Verdict:** not used. Slower (it always reasons first) and less right, with sure-wrong answers, on every set.

## 24. Qwen against Opus (4 December)

The learner's Alibaba Cloud token plan (`https://token-plan.maas.qwencloudapi.com/apps/anthropic`, Anthropic-style:
`gather_vlm.ask` sends `qwen...` there; QWEN_API_KEY and QWEN_BASE_URL in .env). The plan has no qwen3-vl models
("Model not exist") but newer ones that read photos: qwen4-max, qwen3.8-max, qwen3.8-flash, qwen3.7-plus (glm-5.3:
text only). They think first by default (1,500 tokens spent, no answer, 31 s); with thinking off
(`thinking: {"type": "disabled"}`) a one-photo question took 2-4 s. The same three labelled sets, thinking off:

| Set | Opus | Kimi k3.1-pro | qwen4-max | qwen3.8-max | qwen3.8-flash |
|---|---|---|---|---|---|
| Wire ends, geometry first (14 tune photos) | **14/14** | 10/14 | 9/14 | 9/14 | 6/14 |
| LED legs from two photos (10 pairs) | **10/10** | 9/10 | 7/10 | 6/10 | 3/10 |
| Arduino pins (43 clicked photos) | **43/43** | 35/43 | 24/43 | 27/43 | 11/43 |
| Seconds per answer, pins / wires (median) | 14 / 11 | 24 / 20 | 14 / 28 | 28 / 26 | 15 / 24 |

The times were measured with nine runs at once on the plan (they queue), so they are not the one-photo 2-4 s; on
their own, qwen3.8-max still took 26-28 s. Accuracy decides it anyway: every Qwen model is well behind Opus (and
behind Kimi), the pins often several sockets off. Not used. The faster way stays: less for the model to read per
check (code finding what is new since the last photo; shorter answers).

## 25. The step check's rules changed on 30 December (speed and accuracy)

What changed in the step check itself (`code/validator/`, `code/gather/gather_vlm.py`), what each is for, and what
it did. Measured on 10 real step photos labelled by the learner (`research/recognition/step_replay.py`), and on the
labelled pin, LED and wire sets.

| # | Rule | Where | For | Effect |
|---|---|---|---|---|
| 1 | **One small question per part, all at once.** Each part is asked on its own, with only its own close-ups (a board part: the numbered board; an Arduino pin: the numbered Arduino). A part's legs stay in one question. `PINPOINT_ONE_LOOK=1` goes back to one question for everything | `arduino.look` (`SPLIT`) | speed | the wait is the model's hidden thinking, which cannot be turned off; a smaller question thinks less: **3.5-4.6 s faster a step** (Opus 5.6: 20.4 to ~14.8 s on average), no less accurate (3 runs each) |
| 2 | **Second look per part.** A part the model is unsure of is asked again on its own | `arduino.check` | speed | a second look is one small question, not the whole step again |
| 3 | **Opus 5.6 checks; Sonnet 5.6 answers when Opus is busy, down or rate-limited** (429, 5xx, no connection) | `gather_vlm.BACKUP`, `arduino.FIRST/SECOND`, `led_side.MODEL` | reliability | tested: an "overloaded" Opus is answered by Sonnet |
| 4 | **The model is read when a question is asked**, not fixed when the code loads (`look(model=None)`) | `arduino.look` | correctness of tests | before, a test naming another model still asked Opus 5.6 for the main read |
| 5 | **The "why" for an unsure answer is at most 10 words** (was 15) | `arduino.LOOK` | speed | a shorter answer to write |
| 6 | **Code is sure of a wire end only when the connector's pin end and base are both well inside one column** (within 0.4 of a column's middle) | `geometry._inside`, `SURE_INSIDE` | accuracy | the one sure-but-wrong end (IMG_2640, 46 for 45) now goes to the model: sure ends 7 right, 0 wrong |
| 7 | **Column numbering checked against the printed numbers' shapes.** The printed numbers are compared with saved examples of this board's numbers, so a count 5 or 10 off is caught; one correction for both halves (they count opposite ways), at most 10 | `geometry.digit_shift`, `printed_shift`, examples in `data/board_refs/breadboard_digits.npz` (git-ignored: from learner photos) | accuracy | photos with an end of the board outside the picture were numbered 10 off: **58/58 numbered right, was 54/58** |
| 8 | **The instructions no longer suggest the lesson's column.** They say the step's numbers are only the lesson's suggestion, and to read where each part really is | `arduino.prompt`, `arduino.LOOK` | accuracy | GPT-6.2 Sol had copied the suggested column (12 for a wire in 25); with this and rule 9, real-step parts right went up for every model (Argon 10-13 to 14-16 of 18, Opus to 17) |

And in the tests only (not the app):

| # | Fix | Where | Why |
|---|---|---|---|
| 9 | The LED side photo is passed in as a list, as the app sends it | `step_replay.py` | it was passed as one file name, so the side-photo reader got nothing and every model "could not see" the hidden LED leg |
| 10 | A part's two board legs count in either order | `step_replay.py`, `fair_rescore.py` | a resistor goes either way round |
| 11 | The wire test scores a bare board's halves either way round | `wire_board_eval.py` | the board is printed the same both ways |
| 12 | One wrong label corrected: Fade step 4 is GND and column 29 (it showed step 3's wire) | `data/step_labels/` | the models were marked wrong for reading the right wire |

**Speed now**, real steps with every rule above (average wait a step / slowest): GPT-6.2 Sol 5.2 / 8 s; GPT-6.3 Astra
~6.8 / 14 s; Gemini 4 Argon 9.3 / 29 s; Sonnet 5.6 14.0 / 19 s; Opus 5.6 14.9 / 31 s. All models, all tests and the
price: `research/recognition/MODEL_API_RESEARCH.md`.
