> This article mirrors the dataset report [sergioorestes/qwen38-27b-opencode-lora-8gb-report](https://huggingface.co/datasets/sergioorestes/qwen38-27b-opencode-lora-8gb-report), which keeps the dated updates.

This is a field report on running [harness-hub/Qwen3.8-27B-opencode-adapted](https://huggingface.co/harness-hub/Qwen3.8-27B-opencode-adapted)
as the local model behind the [OpenCode](https://opencode.ai) coding agent, on a laptop with an 8 GB GPU. It covers the
situation before the adapter, what went wrong when the adapter was first loaded with `--lora`, and the configuration that
replaced it: the adapter merged into the BF16 weights and requantized with the same per-tensor types as the
4-bit GGUF it replaces. The adapter card says the GGUF version "has not been re-evaluated"; this is one such
re-evaluation, at 4 bits, on real tasks from private repositories.

> [!Tip]
> **Twice as fast on real tasks, and it solves more of them, with no extra VRAM.** With the adapter merged into a
> UD-Q4_K_XL GGUF and the card's sampling, OpenCode solved 15/15 runs against 11/15 for the base model, and took a
> median of 295 s per task against 624 s. The speed-up comes from doing less work (half the model calls and half the
> generated tokens), not from faster decoding. Loading the same adapter at runtime with `--lora` cost ~140 MiB of VRAM;
> on this machine that pushed a second model off the GPU and made sessions much slower.

- **Solved:** 11/15 → 15/15 (5 tasks × 3 runs per configuration). The base model timed out on all three runs of the hardest task;
  the merged adapter solved all three.
- **Time per task:** 624 s → 295 s (median); 53% of the base model's time on average across tasks (permutation test, p < 0.0001).
- **Work per task:** 22 → 11 model calls, 2.4k → 1.1k generated tokens (medians). Decoding speed is unchanged (≈ 5.9 tok/s).
- **VRAM:** the merged GGUF has exactly the base model's footprint (1,054 MiB free with the model loaded vs 912 MiB with `--lora`).

> [!Note]
> One machine (RTX 3070 Ti Laptop, 8 GB; i7-12700H; 31 GiB RAM), llama.cpp build 12512, OpenCode 2.3.2, thinking off.
> The 5 tasks are real commits from two private repositories (a ~7k-file TypeScript/Vue front-end and a ~650-file
> C#/.NET service): 2 bug fixes, 2 features and 1 build-configuration task, each graded by the tests of the reference
> commit. The baseline is the configuration that ran in production before the adapter, including its sampler
> (temperature 0.7, top-k 20, top-p 0.8, presence penalty 1.5, repeat penalty 1.05); the adapter runs with the card's
> sampler (temperature 0.8, top-p 1.0, no penalties). The gain is therefore that of the **package** (adapter + its
> sampler), not of the adapter alone; see [What these numbers do not show](#limits). Five tasks say a lot about
> direction and little about the exact size of the effect on other work.

---

## The setup before the adapter

A 27B model doesn't fit in 8 GB, so the work model runs with most of its weights in system RAM. Qwen3.8-27B is a
hybrid: three of every four layers are linear-attention (Gated DeltaNet) blocks and every fourth layer is full attention.
The `-ot` override keeps only the full-attention layers on the GPU, where the KV cache lives, and sends everything else to the CPU:

```sh
llama-server \
  --model Qwen3.8-27B-UD-Q4_K_XL.gguf --alias qwen3.8-27b \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  --jinja -rea off --no-mmproj \
  -ngl 99 -fit off --flash-attn on \
  -ot 'blk\.(0|1|2|4|5|6|8|9|10|...|60|61|62)\.=CPU,output\.weight=CPU,token_embd\.weight=CPU' \
  --ctx-size 65536 --cache-type-k q4_0 --cache-type-v q4_0 --cache-ram 16384 \
  --parallel 1 --ubatch-size 1024 --threads 12 --threads-batch 20 \
  --temp 0.7 --top-k 20 --top-p 0.8 --presence-penalty 1.5 --repeat-penalty 1.05
```

With MTP speculative decoding this gives ~6 tok/s of generation and ~310 tok/s of prompt processing on a cold machine,
with a 64k context. The penalties were there for a reason: without them, the base model fell into a loop of
repeating the same `read` tool call.

There is a second model on the same GPU: a Qwen3.5-9B that OpenCode uses to **compact** long sessions. It keeps its
weights in RAM and only offloads prompt processing to the GPU, which needs about 1 GB of free VRAM. A small launcher
decides at start-up: with at least **1,000 MiB free** the compactor processes prompts on the GPU (~700 tok/s); with less, it
falls back to the CPU (`--device none`, ~40 tok/s on all 20 threads).

## First attempt: `--lora` at runtime

The adapter card's llama.cpp recipe loads the F16 LoRA on top of a base GGUF. That was the first configuration,
together with the card's sampler. A first, single-run evaluation on the same 5 tasks looked good:

| Configuration (1 run per task) | Solved | Median time | Median model calls |
|---|---|---|---|
| Base model, old sampler | 4/5 | 481 s | 17 |
| Base + `--lora`, old sampler | 4/5 | 427 s | 11 |
| **Base + `--lora`, card sampler** | **5/5** | **315 s** | **9** |

In daily use, though, sessions got *slower*. The cause was not the adapter's math but its memory. The LoRA targets the
FFN of all 64 layers and the attention projections of the 16 full-attention layers, and the parts belonging to
GPU-resident layers live in VRAM:

| Configuration | Free VRAM with the 27B loaded | Compactor prefill |
|---|---|---|
| Base model | 1,054 MiB | GPU |
| Base + `--lora` | 912 MiB | **CPU** |

912 MiB is below the 1,000 MiB floor. The launcher's log showed the compactor on the GPU every time before the change
and on the CPU every time after it. On the CPU, the compactor's prompt processing takes every core for minutes, while
the 27B, which also needs the CPU for its offloaded layers, is still serving the session. Generation of the 27B dropped to about **1.2 tok/s**
while both ran. The adapter made each task need fewer turns, but every compaction became a stall.

<details>
<summary><b>Options considered</b></summary>

- **Smaller micro-batch.** `--ubatch-size 512` frees enough VRAM (1,212 MiB free with the adapter loaded) but costs a
  third of the prompt-processing speed (190 vs 285 tok/s). In an agent, where every turn re-reads a growing context, that is a bad trade.
- **Lower the compactor's floor.** The floor exists because the compactor fails to allocate below it; lowering it trades a
  slow path for a failing one.
- **Merge the adapter into the weights.** A merged model has exactly the base model's tensor shapes, so it costs no extra memory. Chosen.

</details>

## Merging the adapter into a 4-bit GGUF

The card shows a PEFT merge to BF16. Here the target was a GGUF that is a drop-in replacement for the
[Unsloth](https://huggingface.co/unsloth) UD-Q4_K_XL file already in use: same per-tensor quantization types, same
importance matrix, same size. Everything is done with llama.cpp's own tools:

```sh
# 1. Join the BF16 shards and drop the split metadata (llama-export-lora refuses anything with split.* keys,
#    and gguf-split --merge leaves split.count = 0 behind)
llama-gguf-split --merge Qwen3.8-27B-BF16-00001-of-00002.gguf base-bf16.tmp
python gguf-py/gguf/scripts/gguf_new_metadata.py --force \
  --remove-metadata split.no --remove-metadata split.count --remove-metadata split.tensors.count \
  base-bf16.tmp base-bf16.gguf

# 2. Apply the LoRA to the BF16 weights (scale = alpha / rank = 64 / 32 = 2, read from the adapter)
llama-export-lora -m base-bf16.gguf --lora Qwen3.8-27B-opencode-lora-F16.gguf -o merged-bf16.gguf -t 16

# 3. Requantize with the type of every tensor copied from the UD-Q4_K_XL file, and Unsloth's imatrix
llama-quantize --imatrix imatrix_unsloth.gguf --tensor-type-file types-ud-q4_k_xl.txt \
  --output-tensor-type q6_k --token-embedding-type q4_k \
  merged-bf16.gguf Qwen3.8-27B-opencode-merged-UD-Q4_K_XL.gguf Q4_K_M 20
```

The type file has one line per tensor (`^blk\.0\.ffn_down\.weight$=q5_k`, …), generated from the UD-Q4_K_XL GGUF
with `gguf-py`'s `GGUFReader`. A final check compares type and shape for every tensor: **866 of 866 identical**, and
the output is 17.9 GB, 96 bytes smaller than the original.

<details>
<summary><b>Pitfalls</b></summary>

- **Merge into BF16, not into the quantized file.** `llama-export-lora` writes merged tensors as F16 when the base is
  quantized. You'd get a much bigger file with a different type mix.
- **Disk.** The BF16 shards, the joined BF16 and the merged BF16 are ~55 GB each; plan for ~165 GB of scratch space.
  Only the imatrix (13 MB) is worth keeping afterwards.
- **Checksums.** Verify the BF16 shards, the imatrix and the LoRA against the Hub's LFS hashes first. On this machine (NVMe, 20 threads) the whole pipeline takes about 12 minutes once the files are downloaded; the 55 GB download is the slow part.
- **The MTP head.** The UD file carries the MTP tensors and so does the BF16; the type copy keeps them, and `--spec-type draft-mtp` works on the merged file.

</details>

## Did the merge keep the adapter?

Two quantizations of the same model differ by rounding noise. The question is whether the merged Q4 file is closer
to the adapted model than the base Q4 file is. The reference is the merged **BF16** model, and the text is a real OpenCode
conversation (20 assistant turns with tool calls) rendered with the chat template: 12 chunks of 2,048 tokens,
`llama-perplexity --kl-divergence`.

| Q4 model vs the adapted BF16 reference | Mean KLD | Same top token |
|---|---|---|
| Base UD-Q4_K_XL | 0.142 ± 0.012 | 95.3% |
| Base UD-Q4_K_XL + `--lora` F16 | 0.129 ± 0.011 | 95.7% |
| **Merged UD-Q4_K_XL** | **0.115 ± 0.010** | **95.8%** |

The merged file is the closest of the three, and closer than loading the F16 adapter on top of a 4-bit base, which
makes sense: the adapter was trained against BF16 weights, not against their 4-bit rounding.

<details>
<summary><b>A first check that didn't work, and why</b></summary>

The first version of this check used the runtime-LoRA model as the reference and raw source code as the text. It
rated the merged file *further* from the reference than the base model (KLD 0.0059 vs 0.0023). Both numbers were
mostly quantization noise: the rounding difference between two Q4 realizations of the adapted model was larger than the
adapter's own effect, and on raw code without the chat template the adapter barely acts. The criteria for the second check were
written down before running it. Had the second check also failed, the merged file would have been dropped.

</details>

### Speed and memory

51,555-token prompt, greedy, same server arguments, compactor off, so the model is measured alone:

| Configuration | Min. free VRAM | Prompt processing | Generation |
|---|---|---|---|
| Base | 1,054 MiB | 310 tok/s | 6.11 tok/s |
| Base + `--lora` | 912 MiB | 286 tok/s | 5.88 tok/s |
| **Merged** | **1,054 MiB** | **312 tok/s** | **5.99 tok/s** |

The merged file matches the base model's memory and prompt speed. Generation is 2% lower, within run-to-run noise on a laptop.

<a id="results"></a>
## Results on real tasks

![Median time per task, before and after, for each of the 5 tasks](https://huggingface.co/datasets/sergioorestes/qwen38-27b-opencode-lora-8gb-report/resolve/main/time-per-task.png)

Two configurations, both served exactly as in production:

- **Before:** the base UD-Q4_K_XL with the old sampler.
- **After:** the merged UD-Q4_K_XL with the card's sampler.

Each of the 5 tasks ran 3 times per configuration, in rotated order. The 27B was restarted with an empty cache before every run, the
compactor ran as it does in production, and there was a one-hour limit per run. A run counts as solved when the
reference commit's tests pass and the agent didn't edit them. The pass criterion was set before the battery: the merged
model must solve at least as many runs **and** have a median time ≤ 85% of the base model's.

![Solved runs, time, model calls and generated tokens per task, before and after](https://huggingface.co/datasets/sergioorestes/qwen38-27b-opencode-lora-8gb-report/resolve/main/work-per-task.png)

| | Before (base, old sampler) | **After (merged adapter, card sampler)** |
|---|---|---|
| Solved | 11/15 | **15/15** |
| Median time per task | 624 s | **295 s** |
| Median model calls | 22 | **11** |
| Median generated tokens | 2,363 | **1,113** |
| Median prompt tokens processed | 31.3k | 24.5k |
| Median generation speed | 5.70 tok/s | 5.88 tok/s |
| Compactor on GPU / CPU | — | 12 / 0 (whole battery) |
| Median diff size of solved runs | 9 lines | 9 lines |

<details open>
<summary><b>Per task</b> (median time, model calls, generated tokens; solved runs)</summary>

| Task | Kind | Time | Model calls | Generated tokens | Solved |
|---|---|---|---|---|---|
| 1 | bug, TypeScript | 555 → 265 s (48%) | 18 → 11 | 2.1k → 1.1k | 3/3 → 3/3 |
| 2 | bug, C# | 737 → 267 s (36%) | 26 → 8 | 2.7k → 0.9k | 2/3 → 3/3 |
| 3 | feature, C# | 227 → 206 s (91%) | 9 → 7 | 0.8k → 0.7k | 3/3 → 3/3 |
| 4 | feature, TypeScript/Vue, 3 files | 3,600 → 1,514 s (42%) | 104 → 33 | 8.0k → 5.2k | **0/3 → 3/3** |
| 5 | build configuration | 624 → 452 s (73%) | 22 → 15 | 2.2k → 1.7k | 3/3 → 3/3 |

The merged adapter is faster on every task. Stratified by task, its time is 53% of the base model's
(geometric mean). A permutation test that shuffles the labels within each task (20,000 draws) never produced a
difference as large (p < 0.0001). Task 4 is where the solve rate differs: the base model ran out of its hour three times,
after ~100 model calls each. The base model's fourth failure was on task 2: the tests passed, but it had edited them.

</details>

<details open>
<summary><b>Where the time went</b> (median per run)</summary>

| | Generation | Prompt processing | Outside the server |
|---|---|---|---|
| Before | 420 s | 153 s | 66 s |
| After | 185 s | 94 s | 19 s |

The hardware is equally fast in both. Generation time halves because the adapter writes half as many tokens, in half
as many calls. Prompt time falls because fewer turns mean fewer re-reads of the context. This matches the card's "less work per task" result, here at 4
bits and on tasks the adapter was never trained on.

</details>

<details>
<summary><b>Evaluation checks</b></summary>

- **History leak.** The first version of the harness created each task's working copy with `git worktree`, which
  shares refs with the main repository, so the reference commit was reachable with `git log --all`. In one run the
  base model found it and read its diff. That run was discarded and redone in an isolated clone (no refs, no reflog, no
  alternates, the reference commit object absent); it solved the task in 499 s. Every other run's commands were
  audited: none touched the history. All remaining runs used the isolated clone.
- **Verifier path.** Two tasks' verifiers called a script by a stale absolute path and returned 127. The affected runs
  were re-graded with the fixed path (one per configuration on task 4). All reported outcomes come from the fixed verifier.
- **Test edits.** A run that edits the reference tests counts as unsolved even if they pass (one base-model run).
- **Timeouts.** The one-hour limit is part of the measurement. The three task-4 timeouts are failures, not exclusions.
- **Sampling, verified per run.** The server's `/slots` endpoint was read during every run, to check that each
  configuration ran with its own sampler.

</details>

<a id="limits"></a>
## What these numbers do not show

- **The adapter alone.** Adapter and sampler changed together. The earlier single-run evaluation suggests the sampler
  matters: the adapter with the old penalties was roughly a tie with the base model (427 vs 481 s), and only with the
  card's sampler did it pull ahead. The base model with the card's sampler was not part of the battery: without
  penalties it loops. On three real loop points replayed 12 times each, it looped in 5/12 generations *with* penalties,
  while the adapter with the card's sampler looped in 4/12.
- **Generality.** 5 tasks, 2 repositories, 1 machine. The direction is consistent; the size of the effect on other work is not established.
- **Q8_0.** The card recommends a Q8_0 base. A Q8_0 27B (~29 GB) would not leave room for the compactor and the OS on 31 GiB of RAM, so it was not compared.

## Update (2026-11-23): pause the compactor while the 27B is computing

The VRAM floor was not the only way the two models collided. The compactor picks its thread count once, at start-up:
all 20 threads if the 27B is idle, 4 if it is busy. With two OpenCode sessions open, one session's compaction started
while the 27B was idle, and 7 s later the other session started a turn on the 27B. Both models then shared the CPU for
the whole turn: the 27B generated at 3.2 tok/s instead of ~6.3, and the compactor at 2.2 instead of 4.4.

The fix is a small watcher: every second, if both servers are processing, it sends `SIGSTOP` to the compactor, and
`SIGCONT` as soon as the 27B is idle again. The session that asked for the compaction is blocked waiting for the
summary anyway; the session using the 27B is the one a person is watching. Measured with a synthetic compaction
(~20k-word prompt, 600 tokens) and, 5 s later, a synthetic 27B turn (~6k words, 400 tokens), in A B B A order with no
other traffic:

| | 27B turn | 27B prompt / generation | Compaction |
|---|---|---|---|
| Both running at once | 113–118 s | 222 / 4.8 tok/s | 176–185 s |
| Compactor paused while the 27B computes | **76 s** | **334 / 7.2 tok/s** | 202 s |

The interactive turn is 34% shorter; the compaction is ~13% longer. The total is longer, not equal, because the
compactor's prompt processing runs on the GPU while the 27B's offloaded layers run on the CPU, so running both at
once overlaps a little real work. Pausing gives that up in exchange for latency where it matters.

### Follow-up: with the watcher, the busy profile has nothing to protect

The 4-thread profile existed only to keep the compactor from competing with a busy 27B. With the watcher pausing the
compactor whenever the 27B computes, the two never compute together, so the 4-thread profile only made summaries slower.
It was still picked in 7 of 12 compactor start-ups on the day the watcher went in, because the 27B happened to be busy at
that instant. The launcher now starts the compactor with 10 generation / 20 batch threads whenever the watcher is
running; if the probe of the 27B's slots fails, it still falls back to 4/4.

Measured on a real compaction payload (22,067 tokens, 859 generated), 27B idle, in A B C D D C B A order, with
byte-identical summaries within each arm:

| Compactor threads (generation / batch) | Generation | Wall time |
|---|---|---|
| 4 / 4 | 4.81 tok/s | 205 s |
| 6 / 20 | 5.19 tok/s | 193 s |
| 8 / 20 | 5.51 tok/s | 184 s |
| **10 / 20** | **5.91 tok/s** | **172 s** |

Prompt processing stays on the GPU at ~820 tok/s in every arm, so the thread count only changes generation, which is now
most of a compaction: ~145 of the ~172 s.

## Update (2026-11-24): shorter compaction requests, and no waiting

Two more changes, both measured on the same long porting session.

**The compaction request carried the whole agent prompt.** OpenCode v2 sends the compaction request with the full
system prompt of the agent being compacted: tool instructions, the global and repository `AGENTS.md`, commit rules.
That was 61,340 characters (~15k tokens) in a captured request, although the compaction template itself says those
instructions reach the next agent separately. The plugin that routes compaction to the 9B now keeps only its own
summarization instruction in the system message. Replaying the captured request on the compactor:

| | Full system prompt | Plugin instruction only |
|---|---|---|
| Input | 38,377 tokens | **21,121 tokens** (-45%) |
| Generation | 4.78 tok/s | **6.23 tok/s** (+30%) |

Both arms wrote a fresh summary of the current work.

**The watcher was pausing the session's own compaction.** OpenCode v2 starts compacting in the background before the
session reaches its limit, while the session keeps working on the 27B. The watcher from the update above paused that
background work because the 27B was busy, even though the 27B turn belonged to the same session that needed the
summary. All of the work then landed after the limit, with the session blocked. The plugin now records which session
owns the latest 27B request and which owns the latest compaction, and the watcher only pauses the compactor when they
differ:

| Compaction | Watcher pauses | Session blocked waiting for the summary |
|---|---|---|
| Before both changes | ~6.6 min | 4 min 32 s |
| Trimmed system prompt only | ~5 min | 3 min 15 s |
| **Both changes** | **0** | **0 s** |

With both, the compactor ran alongside the session's own turns (slower, 2.9 tok/s generation, 353 s in all), finished
about 6 minutes before the limit, and the summary was used the moment the limit was reached. Running both models at
once costs the 27B some speed during those minutes (a 34% longer turn in the earlier bench), which matters less than a
session that stops for minutes at every compaction.

## Update (2026-11-26): mid-loop narration drifting into English

The prompts on this machine ask for Brazilian Portuguese. Between 23 and 26 November, 25 of the 258 text parts the
merged model wrote (about 10%) came out in English. All 25 were short narration between tool calls ("Now let me
look…", "The issue is…"), and every final answer (28 of 28) was in Portuguese. Two causes are confirmed, and both
are in my plugin layer, not in the adapter:

- The plugin that appended the language rule to the end of the system prompt had not been loaded since an OpenCode
  upgrade six weeks earlier. Without it, nothing countered the English text that builds up in a long session.
  Tool-catalog notices alone added 396 English blocks across 72 sessions, about 2.6k characters each.
- The trimmed compaction system prompt from the 24 November update dropped every language instruction. That left
  OpenCode's English template as the last thing the summarizer saw, and 9 of 217 summaries came out in English.
  A session that gets an English summary stays in English.

Both are fixed: the rule is back at the end of the system prompt, and the compaction system prompt asks for the
summary in Portuguese.

**Not tested:** whether the adapter itself leans toward English narration. It was trained with RL on OpenCode
trajectories, and the card's sampling (`--top-k 0 --top-p 1.0`) does not cut the tail of the distribution, so one
sampled English token can carry the rest of the sentence. None of the evaluations above had a language criterion, and I
have no base-model sessions from the same weeks to compare. If you run this model in a language other than English,
check that before relying on it.

On cost, Portuguese prose takes 0.284 tokens per character against 0.243 for English (+17%, measured with the
server's `/tokenize` on the real narration). In practice the narration that drifted into English was longer, with a
median of 132 tokens against 54. Letting the model narrate in English would not have saved time.

## Update (2026-12-13): a long-lived session grows the compaction summary past the output ceiling

A second, opposite failure mode for `Compaction summary reached the output token limit`, unrelated to an
oversized prompt. After a single OpenCode session was kept alive for two days (31 consecutive automatic
compactions on the same session), compaction began to fail. The cause is not the input: the summary **output**
grows recursively. Each compaction is handed the previous `<conversation-checkpoint>` and asked to consolidate
it with the newer history, and the 9B does not compress the carried checkpoint — it accumulates. The generated
summary grew monotonically across cycles (≈ 1,157 → 5,999 → 6,241 → … → 8,161 → 8,192 tokens) until it hit
`max_tokens`, which equals the compactor's `limit.output` of 8,192. On the server the signature is the opposite of
the prompt-overflow case: `eval time = … / 8192 tokens` with `truncated = 0` — the model generates up to the
ceiling and stops on `length`, not because the input window is full. One failure produced 8,192 output tokens from
only 2,200 of input (28,319 cached): the input fit; the target did not.

Raising `limit.output` is the wrong fix. On the 9B running on CPU, generating 8,192 tokens already costs 43–55 min
per compaction (`eval time` 2.6–3.3 M ms in the compactor log); doubling the ceiling doubles that and contends with
the 27B on the same machine. The ceiling is not the bug; the recursion is. The fix is session hygiene: a fresh
session resets the checkpoint, so the first compaction drops back to roughly 1–2k output tokens. Do not keep one
session alive for days, nor let it accumulate dozens of compactions. One trap worth naming: `opencode --continue`
re-opens the doomed session and re-triggers the same failing loop, so recover by starting OpenCode without
`--continue`.

## Update (2026-12-29): a competing CPU workload plus swap-out drops decode speed by a third

Measured on this machine, mid-session, with no llama-server config change: decode dropped from the usual ~5.8 tok/s to **3.82 tok/s**. Two conditions overlapped — a `dotnet test` process holding 62 % of one CPU core for thirty minutes straight, and **942 MiB of the 27B's working set paged out to swap** while 23 GiB of RAM were still available. Both come from outside the llama-server flags that earlier sections of this report discussed.

Decode on this configuration is DDR5-bandwidth-bound (51 of 65 layers live in system RAM; each generated token reads ~13 GB of Q4 weights over dual-channel DDR5). That is why pinning threads and tweaking `--threads` do not move the number in isolation — the `llama-launcher.sh` header had the same measurement on record: `-t 6 -C 0x555 --cpu-strict 1` on the P-cores gave 5.32 tok/s against 5.41 without pinning, within noise. What does move the number is **taking away whoever competes for the same bandwidth**. The recovery here was `vm.swappiness=10` persisted in `/etc/sysctl.d/99-llm-swap.conf`, `swapoff -a && swapon -a` to flush the 942 MiB, and killing the competing `dotnet test` — which brought decode back to **5.81 tok/s**, a 52 % recovery on the same hardware with no llama-server flag change.

The P-core pin was made permanent anyway, as a prefix on the llama-server command in the launcher:

```sh
/usr/bin/taskset -c 0-11 llama-server …
```

In isolation it changes nothing (5.78 vs 5.81 tok/s in a paired benchmark, within noise). What it does is stop threads from being scheduled onto the E-cores (CPU 12–19 on the i7-12700H, max 3.5 GHz vs 4.6–4.7 GHz for the P-cores) when another workload appears — which is when the pin earns its keep.

`--mlock` was tested on this host and dropped. The default `RLIMIT_MEMLOCK` is 8 MiB and the model needs ~16 GiB; raising it via `setcap cap_ipc_lock+ep` elevates the limit but puts the dynamic linker in secure mode, which ignores `LD_LIBRARY_PATH` — and this launcher relies on `LD_LIBRARY_PATH=/usr/local/cuda-13/lib64` to find `libcudart`. Raising the hard limit through `/etc/security/limits.d/` requires a session relogin. With `vm.swappiness=10` and `--cache-ram 16384` already keeping prompt caches in RAM, the marginal gain from `--mlock` did not justify working around either path.

The diagnostic habit that made this quick to find: before touching any llama-server flag, read `VmSwap` from the server's own `/proc` entry and look at the top CPU users —

```sh
awk '/VmSwap/{print}' /proc/$(cat ~/.local/share/llama-launcher/llama-server-ud4xl.pid)/status
ps aux --sort=-%cpu | head -5
```

If the 27B has `VmSwap > 0`, or a user-space process has held more than 50 % of one CPU for ten minutes, the bottleneck is outside the llama-server and no flag change on the server will move the number.

## Update (2026-12-30): one model entry in the OpenCode picker, two operating modes via a declared variant

Follow-up to the "merge the LoRA, don't load it" section, which noted that OpenCode addresses the thinking toggle through `chat_template_kwargs` per request. Through 2026-12-29 this machine's config declared TWO full model entries (`qwen3.8-27b-think` and `qwen3.8-27b-exec`) in order to surface both profiles in the TUI picker — same server, same weights, different sampler. The picker listed them side by side, which read as "two models" but is really one.

As of this update the config has a single model `qwen3.8-27b` with two declared variants:

```jsonc
"qwen3.8-27b": {
  "id": "qwen3.8-27b",
  "options": {
    "parallel_tool_calls": false,
    "chat_template_kwargs": { "enable_thinking": true, "reasoning_effort": "low" }
  },
  "capabilities": { "reasoning": { "supported": true, "effort": ["low"] } },
  "variants": {
    "low": {
      "options": {
        "parallel_tool_calls": false,
        "chat_template_kwargs": { "enable_thinking": true, "reasoning_effort": "low" }
      },
      "reasoning": true,
      "capabilities": { "reasoning": { "supported": true, "effort": ["low"] } }
    },
    "exec": {
      "options": {
        "parallel_tool_calls": false,
        "chat_template_kwargs": { "enable_thinking": false }
      },
      "reasoning": false,
      "capabilities": { "reasoning": { "supported": false } }
    }
  }
}
```

Agents that benefit from thinking (code analysis and writing) reference `llamacpp/qwen3.8-27b#low`; agents that don't (execution, search, subagents) reference `llamacpp/qwen3.8-27b#exec`. A `/exec <message>` slash command (`command.exec` in the config, with `model: llamacpp/qwen3.8-27b#exec`) gives any thinking-on session a one-turn escape hatch to thinking-off — the OpenCode docs state that a command's `model` overrides every other model in that turn.

Validated with `opencode run -m llamacpp/qwen3.8-27b#exec "<short prompt>"`: the step-finish event reported `reasoning: 0` tokens, confirming the server received `enable_thinking: false` and emitted no `<think>` block. No llama-server restart in between — the chat body is the only thing that changed. The `variants.<name>` shape is NOT documented on [opencode.ai/docs/config/](https://opencode.ai/docs/config/) (checked 2026-12-29 by web-fetch); it was accepted and normalized correctly by `opencode debug config`, which emits `{providerID, model, variant}` for every agent reference using `#exec`. If a future release of OpenCode rejects the shape, the two-entry split is still a working fallback.

The `variants.low` block mirrors the base model's sampler so that a variant named `low` exists at runtime. For catalogued models (Opus `xhigh`, Sol `medium`) the variant list comes from an external catalog, so `capabilities.reasoning.effort: [...]` in the config is enough. For a custom model it is not: `opencode debug config` drops `capabilities.reasoning` from the normalized model root in V2 — only `tools`, `input`, `output` survive there — so the variant list has to come from `variants.<name>` explicitly. Without `variants.low`, a reference to `low` points at a nonexistent variant, OpenCode falls back to the default, and the `· low` badge in the TUI header disappears. The redundant sampler in `variants.low` is the cost of the badge.

**Correction (same day): declare the variant on the agent, not in the saved state.** The first version of this section relied on picking `low` from the effort menu, which makes OpenCode write `variant["llamacpp/qwen3.8-27b"] = "low"` to `~/.local/state/opencode/model.json`. In OpenCode 2.7.0 the TUI resolves the variant for a new session in this order: that saved entry, then the `#variant` on the agent's `model`, then the variant of the top-level `model`. The saved entry is keyed by model, not by agent, so it also overrode the agents declared `#exec`: `build` opened as `· low`, with thinking on. The `opencode run` check above could not catch this, because it passes the variant explicitly.

The fix is to have thinking agents reference `#low`, execution agents reference `#exec`, and to delete the saved entry. The TUI then shows `· exec` for `build` and `· low` for the thinking agents. Two things to know: picking a variant in the TUI writes the entry back, and a saved value of `default` means "no variant", so it shows no badge.

## Use it

Build the merged GGUF as above, then swap the model and the sampler, and drop `--lora`:

```sh
llama-server \
  --model Qwen3.8-27B-opencode-merged-UD-Q4_K_XL.gguf --alias qwen3.8-27b \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  --jinja -rea off --no-mmproj \
  -ngl 99 -fit off --flash-attn on -ot '<your offload pattern>' \
  --ctx-size 65536 --cache-type-k q4_0 --cache-type-v q4_0 --cache-ram 16384 \
  --parallel 1 --ubatch-size 1024 \
  --temp 0.8 --top-k 0 --top-p 1.0 --min-p 0.0 --presence-penalty 0 --repeat-penalty 1.0
```

Point OpenCode at it with an OpenAI-compatible provider, as in the card's
[OpenCode section](https://huggingface.co/harness-hub/Qwen3.8-27B-opencode-adapted#use-with-opencode), with
`baseURL` set to the server's `/v1`.

### The OpenCode side of this setup

Everything above runs behind a versioned OpenCode configuration, published at
[sergioorestes/opencode-config-public](https://github.com/sergioorestes/opencode-config-public) (MIT; comments and
notes in Brazilian Portuguese, with the measurement behind each setting). It is the configuration in use today, on
OpenCode 2.4.3; the evaluations above ran on 2.3.2. The provider block for the merged 27B:

```jsonc
"compaction": { "buffer": 20480, "prune": true, "preserve_recent_tokens": 6000 },
"provider": {
  "llamacpp": {
    "npm": "@ai-sdk/openai-compatible",
    "name": "llama.cpp (Local)",
    "options": { "baseURL": "http://localhost:8009/v1", "apiKey": "llamacpp", "headerTimeout": 1800000 },
    "models": {
      "qwen3.8-27b": {
        "id": "qwen3.8-27b",
        "options": { "parallel_tool_calls": false },
        "tool_call": true, "reasoning": false, "attachment": false, "temperature": true,
        "limit": { "context": 65536, "input": 61440, "output": 8192 },
        "modalities": { "input": ["text"], "output": ["text"] }
      }
    }
  }
}
```

- `input` sits 4k below `context` on purpose: that margin absorbs the tool outputs of the turn.
- `buffer: 20480` puts the compaction trigger at 40,960 tokens (`limit.input` minus `buffer`), the same soft
  target the plugin uses when it shortens the compaction request. `buffer` is the canonical name and wins over
  the legacy `reserved` alias when both are set. Until 2026-12-01 this was `reserved: 6144`, a 55,296 trigger.
- `headerTimeout` is 30 min instead of the default 5: with a 50k+ token prefill and the CPU shared with the compactor,
  the first byte of a legitimate turn can take longer than 5 min (16 timeouts in one day before the change). It is not
  disabled, so a hung server still ends in an error instead of a session waiting forever.
- The rest of what the updates describe is in the same repository: `llama-launcher.sh` (both servers, VRAM profiles,
  compactor threads), `bin/prioridade-27b.sh` (the watcher that pauses the compactor), `plugin/llama-launcher.ts`
  (routes compaction to the 9B and trims its system prompt) and `plugin/idioma-pt-br.ts` (the language rule at the
  end of the system prompt).
- `llama-server` has no authentication: bind it to `127.0.0.1` unless something else on your network has to reach it.

## Takeaways

- **On a small GPU, a runtime LoRA is a memory cost, not just a compute cost.** Measure free VRAM with everything else that shares the card running.
- **Merging into BF16 and requantizing with the original per-tensor types** gives a drop-in file: same size, same
  speed, and closer to the trained model than a runtime LoRA on a 4-bit base.
- **Check fidelity against the right reference:** the merged BF16 model, on chat-templated agent traffic, not raw text.
- **For agents, measure tasks, not tokens per second.** The adapter's win here is entirely in doing less work per
  task: half the calls, half the tokens, and one task the base model could not finish in an hour.
- **Isolate the repository history** when grading coding agents on real commits. A model will find the answer in `git log --all` if it can.
