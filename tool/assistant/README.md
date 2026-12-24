# The statement assistant

A small language model that turns what someone says about numbered bank lines into short instructions:

```
3 was petrol, 1200 each with Rahul and Priya, skip 5
→ 3 > bought: petrol; with Rahul, Priya; each 1200
  5 > skip
```

It runs on the phone. It is told only what the person typed, never the statement, so nothing a payee writes can steer it. `lib/bank/told.dart` finds the lines and people, does the sums, and asks when something doesn't fit.

## Files

- `make_data.py` makes training messages. It picks the right answer first and then words it, so labels are right by construction. Every name, amount and shop is invented.
- `grammar.py` makes the rules the model's writing is held to for one message: only names, amounts and words that are in it. `toldRules` in the app makes the same rules. After changing either, run `python3 grammar.py > grammar_cases.json` and `flutter test test/told_test.dart`.
- `practice.txt` and `exam.txt` are written by hand and never trained on. Look at mistakes in practice as much as you like. Look only at the score of the exam, and write a new one once you've looked closer.
- `score.py` scores a model the way the app reads it.

## Teaching it

Needs a Mac with Apple silicon, [mlx-lm](https://github.com/ml-explore/mlx-lm) and [llama.cpp](https://github.com/ggml-org/llama.cpp).

1. `python3 make_data.py DATA 24000`
2. `python -m mlx_lm lora --model BASE --train --data DATA --fine-tune-type full --num-layers -1 --batch-size 16 --iters 1600 --learning-rate 5e-5 --mask-prompt --max-seq-length 512 --adapter-path ADAPTER`
3. `python -m mlx_lm fuse --model BASE --adapter-path ADAPTER --save-path FUSED`
4. For LFM2.5, swap the last two axes of each `conv.weight` in FUSED back to how Hugging Face has them. MLX stores them the other way round, and llama.cpp won't load them.
5. `python convert_hf_to_gguf.py FUSED --outtype f16 --outfile f16.gguf`, then `llama-quantize f16.gguf assistant.gguf Q4_0`
6. `python3 score.py llama-server assistant.gguf --exam`
7. Put its SHA-256 in `lib/bank/assistant.dart`, with a new number in the file's name. The app loads no other file.

## How well it does

Whole messages right, out of 94 in the exam, held to the rules in `grammar.py` and squeezed to Q4_0:

| Model | Right |
|---|---|
| LFM2.5-350M, taught 1600 steps | 76% |
| the same, 600 more steps at 2e-5 with more ways of listing people | 80% |
| LFM2.5-1.2B-Instruct, LoRA of rank 32, 2400 steps of 8 at 2e-4 | 86% |

The second is `between-assistant-1.gguf`, 219 MB. The third is 696 MB, takes 1 to 2.3 seconds, and makes about half as many mistakes that read as sensible answers. On a Galaxy M34 the second answers in 0.3 to 0.8 seconds, after about 1.5 for the first. Most of its mistakes read as sensible answers, about one line in six of the exam, so everything it says is shown as a card to check before saving.
