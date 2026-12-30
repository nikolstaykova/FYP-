# Which model reads the board best? Opus, Kimi and Qwen (3-4 December 2026)

The question (the learner): the step checks are slow, about 10-20 s each, mostly the model reading the photos. Would a
smaller or open model be faster, and still right? Kimi (Moonshot) and four Qwen models (Alibaba Cloud) were run on the
same labelled photos, with the same prompts and code, as Claude Opus. Full details: `PHOTO_TUNING.md` sections 23-24.

## The test sets (labelled by the learner)

| Set | What is checked | Photos |
|---|---|---|
| Wire ends on the bare board | which column each wire end is in (code reads the board first; the model only where code is unsure) | 14 (the tune set) |
| The LED's legs from two photos | which two columns an LED's legs go into, from a photo from above and one from the side | 10 pairs |
| Arduino pins | which pin socket a wire is in (the header close-up, with the pin rule) | 43 |

## Results

| Set | **Claude Opus** | Kimi k3.1-pro | qwen4-max | qwen3.8-max | qwen3.8-flash |
|---|---|---|---|---|---|
| Wire ends | **14/14** | 10/14 | 9/14 | 9/14 | 6/14 |
| LED legs | **10/10** | 9/10 | 7/10 | 6/10 | 3/10 |
| Arduino pins | **43/43** | 35/43 | 24/43 | 27/43 | 11/43 |
| Seconds per answer (median: pins / wires) | **14 / 11** | 24 / 20 | 14 / 28 | 28 / 26 | 15 / 24 |
| Sure when wrong | no | yes (LED 29 read 28) | yes | yes | yes |

## What we learned

- **Opus is clearly the most accurate**, and none of the others was faster on the real checks.
- **Kimi K3 always thinks before answering**; it can only be turned down (`reasoning_effort: low`). With the default
  (max) and 2,000 output tokens it spent them all thinking and gave no answer after 64-84 s.
- **Qwen with thinking off** answered a one-photo question in 2-4 s, but on the real checks (several images, long
  instructions; nine runs at once on a shared plan) 14-28 s, and it was the least accurate.
- **Their mistakes are the board's hard parts**: one column or one socket off (the connectors lean in a photo),
  the wrong half, following the wrong wire. Being sure when wrong is the worst kind for us: the check would not ask.
- Hosting a model ourselves (Modal) was costed: the full Kimi (about 1 trillion parameters, ~600 GB) needs 8 large GPUs,
  about $36-50 an hour; the small Kimi-VL (16B) one GPU, about $2 an hour. Not started: the larger Kimi's results
  make it unlikely the small one comes close.

## Decision

Opus stays. Faster checks will come from giving the model less to work out, not from another model:
1. code finding what is NEW since the last checked photo (both photos straightened: the new hole and the new pin
   socket are the new wire's ends, so there is nothing to trace), and
2. shorter answers from Opus (its writing is most of the time).

## How to run it again

The model is chosen by name; `code/gather/gather_vlm.py` sends `claude-...` to Anthropic, `kimi-...` to Moonshot,
`qwen...` to Alibaba Cloud (keys in `.env`: ANTHROPIC_API_KEY, MOONSHOT_API_KEY, QWEN_API_KEY, QWEN_BASE_URL).

```
python research/recognition/wire_board_eval.py --geometry-first --model <model>
python research/recognition/led_pair_model.py --model=<model>
python research/recognition/arduino_pin_eval2.py --rule new --model <model>
```
Runs are saved in `research/recognition/runs/wires_board/`, `runs/arduino_pins2/` (named by date and model).

See also `MODELS_AND_HOSTING.md`: which model is used where now, ways to run a model for many learners at once (API, per request, serverless GPU started when a lesson opens), and letting users bring their own key.
