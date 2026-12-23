# Browser Training Memory & Scalable Replay

This document records the Milestone 9 training-worker memory investigation,
selected compact replay representation, exact numerical parity methodology,
before-and-after benchmarks (Node and Chrome), remaining scaling behavior,
extended endurance regression results, and engine fingerprint impact for
`swarm/web/train_worker.mjs`.

All measurements were collected on an **Apple M4 Pro** (12 logical CPUs,
24 GiB RAM, macOS) running **Node.js v25.8.1** (`--expose-gc`),
**Chrome 159.0.8154.108**, **Elixir 1.19 / OTP 29**, and **Popcorn 1.0.2**.
Same-host measurements are explicitly distinguished from physical-device testing.

---

## 1. Original Memory Bottleneck

In the pre-Milestone 9 trainer, `campaignExamples` in `train_worker.mjs` eagerly
called `frameInputs(frame, schema, episode.dictionary)` for every Tactical frame
across the entire three-round replay window and every current-round Strategic
frame, retaining all expanded `Float32Array`/`Int32Array` tensors in memory
until `worker.terminate()`.

Measuring the per-field ArrayBuffer breakdown across **3,308 genuine Act I
Tactical frames** (48 episodes: 16 runs/round × 3 replay rounds, `width=16,
heads=2, layers=1`, 1 sim/decision, `3.08 MiB` gzipped) revealed that
**95.7%** of the ~82.3 KiB/frame footprint came from duplicating each episode's
shared mechanics dictionary tokens into every frame:

| Expanded Tensor Field | Avg KiB / Tactical Frame | Share |
| --- | ---: | ---: |
| `token_numbers` (`Float32Array`, 21 floats/token) | 66.147 | 80.4% |
| `tokens` (`Int32Array`, 3 tag IDs/token) | 9.450 | 11.5% |
| `token_owners` (`Int32Array`, 1 int/token) | 3.150 | 3.8% |
| **Subtotal: expanded mechanics tokens** | **78.747** | **95.7%** |
| `entity_fields` (`Float32Array`, 28 floats/entity) | 2.108 | 2.6% |
| `actor_deltas` (`Float32Array`, 22 floats/action/actor) | 0.784 | 1.0% |
| `action_scalars` (`Float32Array`, 24 floats/action) | 0.312 | 0.4% |
| Masks, owners, actor indices, sparse joins | 0.313 | 0.4% |
| **Total expanded `frameInputs` ArrayBuffers** | **82.264** | **100.0%** |

At 192 episodes (64 runs/round × 3 rounds, 12,548 Tactical frames), eager
materialization retained **1,142.1 MiB** of live ArrayBuffers (**2,028.7 MiB**
process RSS) from just **11.90 MiB** of compressed experience.

---

## 2. Selected Representation & Architecture

We evaluated two compact representations on the 48-episode reference workload:

1. **Candidate A (decoded JS frames + per-episode compiled dictionaries + lazy
   materialization):** Cut post-GC ArrayBuffers by **90.2%**
   (`300.4 MiB → 29.5 MiB`) with exact parity and 0.7% faster wall time, but
   retained **51.3 MiB** of V8 JS heap for raw decoded JSON frame arrays
   (~11.5 KiB/frame of boxed arrays) and duplicated compiled dictionary entries
   across episodes.
2. **Candidate B (selected — single-ArrayBuffer packed typed frames +
   cross-episode deduplicated dictionaries + lazy token materialization):**
   - **Shared deduplicated dictionary (`createSharedDictionary`):** Each
     referenced mechanics token list is validated and compiled into
     `{ count, tags: Int32Array, numbers: Float32Array }` once per unique token
     sequence across the entire replay window (using a per-episode lookup cache
     to avoid redundant serialization). Dictionary storage grows with
     the total size of distinct encoded sequences. After preparation, `seal()` drops
     the interning map and vocabulary reference.
   - **Single-ArrayBuffer packed frame (`packFrame`):** Validates all frame
     invariants upfront and packs the non-token numeric fields (`entity_fields`,
     `entity_dict_ids`, `actor_entity_idx`, `action_dict_ids`, `action_scalars`,
     `actor_deltas`, `actor_affected`, `joinIndices`/`joinValues`, `joinOffsets`)
     into a single 4-byte-aligned `ArrayBuffer` (~3.4 KiB/frame, zero retained
     nested JS arrays).
   - **Bounded lazy materialization (`materializeFrame`):** `TacticalTrainer`
     and `StrategicTrainer` consume logical `{ length, get(index) }` collections
     (plus `advantage(index)` for Strategic) and materialize **at most one
     frame's** expanded token arrays (`tokens`, `token_numbers`, `token_owners`,
     `entity_owners`, `action_owners`, and masks) at a time while reusing the
     packed frame's read-only numeric views.
   - **Prompt lifecycle release:** `train_worker.mjs` clears each processed
     `chunks[idx] = null` during decoding (releasing compressed blobs as soon as
     they are unpacked), drops `episode.raw`, `episode.dictionary`, `analytics`,
     and unfinished combats immediately, releases the Strategic dataset before
     Tactical fitting, and releases the Tactical dataset before output encoding.
   - **Admin chunk transfer (`session.js`):** Avoids an extra `bytes.slice()`
     copy when `localStore.getBlob` already returns a standalone `Uint8Array`
     aligned to its backing `ArrayBuffer`.

All structured mechanics, typed numerical quantities, simulator deltas, sparse
action joins, legal-action masking, and Float32 precision are preserved
unchanged. No dual eager/lazy configuration flag was retained.

---

## 3. Preserved Training Semantics & Validation

- **Global shuffle preservation:** `shuffledIndices(length, seed)` performs the
  exact `random(seed)` Fisher–Yates permutation over `Int32Array` indices
  `0..length-1`, preserving exact shuffled frame order, minibatch boundaries,
  partial final minibatches, gradient accumulation order, and Adam step counts.
- **Strategic target preparation:** During `campaignExamples`, each current-round
  non-truncated Strategic frame is transiently materialized to compute its
  bootstrap value `strategicTrainer.forward(inputs).predictions[0].value` using
  the **initial pre-training weights** before any optimizer updates. `computeGAE`
  computes returns and advantages over those values, retaining only the compact
  packed frame and scalar targets. During PPO epochs, `#minibatch` reads raw
  advantages via `advantage(index)` to standardize the minibatch without
  materializing all 16 frames simultaneously, preserves singleton-tail merging,
  and materializes one frame at a time for forward/backward.
- **All-or-nothing upfront validation:** `packFrame` and `createSharedDictionary`
  perform all schema, bounds, finite-value, action-index, visit-policy,
  combat-target, Strategic decision, join-weight, replay-window, and
  duplicate-chunk checks during `campaignExamples` before any epoch progress
  message or model output is emitted. Invalid data in the final frame of the
  replay window fails cleanly with zero emitted epoch events.

---

## 4. Numerical Parity Methodology

Authoritative deterministic parity tests (`swarm/web/train_worker.test.mjs`)
pin exact SHA-256 digests of the encoded `SWC2` model (weights + Adam moments +
step) and `analytics_revision` rollup, plus exact Float64 initial and per-epoch
losses, across:
- Single-round multi-character training (partial minibatches)
- Three-round Tactical replay continuing from non-zero Adam optimizer state
- Truncated current-round campaigns (zero Strategic examples)
- Late-window corrupt frames across policy, dictionary, feature, join, and
  Strategic fields
- Bit-for-bit tensor equality between `frameInputs` and
  `packFrame` + `materializeFrame`
- Structural assertions verifying peak materialized example residency `=== 1`

For 8, 48, 96 and 192 episodes, the original and optimized Node reports
matched exactly on both trainers’ initial and per-epoch losses, example counts,
optimizer steps, encoded sizes and both digests below. Epoch times were
excluded. The optimized Chrome worker matched both Node digests at 48 and
192 episodes. Only the optimized Node trainer ran at 384 episodes.

| Episodes | Model SHA-256 | Analytics SHA-256 |
| ---: | --- | --- |
| 8 | `fc8b47520d87894ebab817906f954acbe44f415103a9b5c89c453436a3690ff6` | `57a565a07e2539147d343137e5b46533bcab41dc175d8c0415d8dafadfb2dc39` |
| 48 | `f569dd5b60dbc5d81302cce81bf42e127ea922e0a4def96540931d16f739c05b` | `e30ab1212ce66bd09cd93c5fe8f84e504d0df73dc305aeb16c586ccbd894938b` |
| 96 | `754fef78750f416bf0b8f5936e2071ec1fd41c7a41f7902413532ab93f6ce449` | `213c6696af282644d062f6f918cd0181ee5ca948d37bed03dea9bd8d28d4360d` |
| 192 | `b09de6968bcd5beca1b3b4e3f3aafb2dfb651292278edf37eb20fc631997993a` | `48faadfaa07b17e275692722dfa81d97e167beda21a0c5c3dc3a98d7333e6bd4` |
| 384 | `c7cc9b7e500f1cd2ebc815b0a2c5b51b2332f57075144d5496d9404f8353ca51` | `f8ab8ba34c1a678ec8cc2500ebe9b6467d2658c41c474261c33e7c7d7d68997b` |

---

## 5. Reproducible Benchmark Commands

Run from `swarm/` on a quiet host (keep JSON outputs outside the repository):

```sh
# 48-episode reference workload with per-field tensor breakdown
node --expose-gc web/training_memory_bench.mjs --runs 16 --replay-rounds 3 \
  --breakdown --repetitions 2 --output /tmp/m9-48.json

# Scaling matrix (8, 96, 192, 384 episodes)
node --expose-gc web/training_memory_bench.mjs --runs 8 --replay-rounds 1 --output /tmp/m9-8.json
node --expose-gc web/training_memory_bench.mjs --runs 32 --replay-rounds 3 --output /tmp/m9-96.json
node --expose-gc web/training_memory_bench.mjs --runs 64 --replay-rounds 3 --output /tmp/m9-192.json
node --expose-gc web/training_memory_bench.mjs --runs 128 --replay-rounds 3 --output /tmp/m9-384.json

# Architecture variants (wider / deeper)
node --expose-gc web/training_memory_bench.mjs --runs 16 --replay-rounds 3 \
  --width 32 --heads 4 --layers 1 --output /tmp/m9-48-w32.json
node --expose-gc web/training_memory_bench.mjs --runs 16 --replay-rounds 3 \
  --width 16 --heads 2 --layers 2 --output /tmp/m9-48-l2.json

# Genuine Chrome browser worker validation
node --expose-gc web/training_memory_bench.mjs --runs 16 --replay-rounds 3 \
  --browser --skip-build --output /tmp/m9-48-browser.json
node --expose-gc web/training_memory_bench.mjs --runs 64 --replay-rounds 3 \
  --browser --skip-build --output /tmp/m9-192-browser.json
```

---

## 6. Before-and-After Measurements

### Node Staged Memory & Wall-Time Comparison (`width=16, heads=2, layers=1`, 1 sim, `character=all`)

Peaks are maxima across sampled stages. Shorter allocation spikes between
samples can exceed them. The 384-episode baseline is a projection from
~91 KiB/Tactical frame. All optimized workloads were measured. Post-GC ArrayBuffer
peaks include the benchmark harness's retained compressed chunks (`0.55–23.52 MiB`).

| Episodes (Runs × Rounds) | Tactical Frames | Strategic Rows | Previous Peak AB (post-GC / pre-GC) | New Peak AB (post-GC / pre-GC) | Post-GC AB Reduction | Previous → New Post-GC Heap | Previous → New RSS | Previous → New Train Time |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 8 (`8 × 1`) | 596 | 75 | 69.4 / 95.7 MiB | **8.8 / 35.2 MiB** | **-87.3%** | 10.6 → **9.6 MiB** | 533 → **488 MiB** | 5.86 s → **5.76 s (-1.8%)** |
| 48 (`16 × 3`) | 3,308 | 109 | 300.4 / 314.4 MiB | **26.7 / 54.8 MiB** | **-91.1%** | 21.2 → **14.5 MiB** | 974 → **584 MiB** | 23.03 s → **22.69 s (-1.5%)** |
| 96 (`32 × 3`) | 6,557 | 297 | 604.8 / 627.4 MiB | **47.3 / 81.4 MiB** | **-92.2%** | 33.9 → **20.1 MiB** | 1,356 → **679 MiB** | 48.96 s → **46.74 s (-4.5%)** |
| 192 (`64 × 3`) | 12,548 | 501 | 1,142.1 / 1,156.0 MiB | **79.4 / 103.0 MiB** | **-93.0%** | 56.8 → **29.8 MiB** | 2,029 → **756 MiB** | 91.41 s → **87.65 s (-4.1%)** |
| 384 (`128 × 3`) | 24,543 | 983 | *~2,230 MiB (projected)* | **141.8 / 178.7 MiB** | **~-93.6%** | *~105 MiB (proj.)* → **48.9 MiB** | **894 MiB** | **171.92 s** (586.9 Tact ex/s) |

The matched runs took 1.5%–4.5% less time with compact frames. These
individual timings do not establish a consistent speedup. Compiling each
unique dictionary entry once saves repeated vocabulary lookups, while each
epoch incurs additional token copies.

### Repeated 48-episode check

Two passes in one Node process with `--runs 16 --replay-rounds 3 --repetitions 2`
took 22.64 and 22.42 seconds. Both reached a sampled post-GC ArrayBuffer peak
of 26.72 MiB (48.78 and 55.64 MiB before GC). Each pass started from the same
checkpoint and matched every non-timing field of the original trainer's
48-episode report. The endurance trial below covers continued learning.

### Staged Profile on the 48-Episode Reference Workload (Post-GC)

| Stage | Baseline Heap / AB | Optimized Heap / AB |
| --- | ---: | ---: |
| `initial_worker` | 7.95 / 3.45 MiB | 6.70 / 3.42 MiB |
| `compressed_chunks_loaded` | 7.93 / 6.85 MiB | 6.71 / 6.82 MiB |
| `experience_decoded` | 20.93 / 300.08 MiB | **14.36 / 26.72 MiB** |
| `strategic_trained` | 21.08 / 300.08 MiB | **14.53 / 26.72 MiB** |
| `tactical_initial_loss` | 21.10 / 300.08 MiB | **14.06 / 23.20 MiB** |
| `tactical_trained` | 21.15 / 300.08 MiB | **14.11 / 23.20 MiB** |
| `encoded_outputs` | 21.15 / 300.40 MiB | **8.51 / 4.51 MiB** |
| `released_post_gc` | 8.14 / 4.08 MiB | **8.19 / 4.07 MiB** |

### Architecture Variants (48 Episodes, Optimized)

| Architecture | Post-GC Peak AB | Pre-GC Peak AB | Post-GC Peak Heap | Train Time | Tactical ex/s |
| --- | ---: | ---: | ---: | ---: | ---: |
| `width=16, heads=2, layers=1` (default) | 26.72 MiB | 54.77 MiB | 14.53 MiB | 22.69 s | 578.0 |
| `width=32, heads=4, layers=1` (wider) | 27.73 MiB | 56.31 MiB | 14.52 MiB | 40.99 s | 317.7 |
| `width=16, heads=2, layers=2` (deeper) | 26.82 MiB | 54.61 MiB | 14.54 MiB | 27.47 s | 489.1 |

### Genuine Chrome Browser Worker Validation (`Chrome/159.0.8154.108`)

Measured directly inside `train_worker.mjs` with CDP `Target.setAutoAttach` +
`Runtime.getHeapUsage` (note: Chrome CDP `Runtime.getHeapUsage` tracks V8 JS
heap and excludes off-heap ArrayBuffer backing stores, so Node `--expose-gc`
provides the authoritative ArrayBuffer measurement):

| Workload | Baseline Wall Time | Optimized Wall Time | Peak Worker JS Heap (`used / total`) | Output Digests vs Node |
| --- | ---: | ---: | ---: | --- |
| 48 episodes (`16 × 3`) | 24.03 s | **23.47 s (-2.3%)** | 60.0 / 94.2 MiB (155 samples) | Byte-identical |
| 192 episodes (`64 × 3`) | *(not run in Chrome)* | **90.63 s** | 99.5 / 138.9 MiB (598 samples) | Byte-identical |

---

## 7. Remaining Scaling & Recommended Campaign Sizes

- **What still scales linearly with replay frames:**
  1. Compact packed frames (~3.4 KiB/Tactical frame in ArrayBuffers + ~1.7 KiB/frame
     in V8 typed-array view wrappers): at 24,543 frames (384 Act I episodes),
     ~85 MiB of packed frame ArrayBuffers + ~40 MiB V8 heap.
  2. Compressed input chunks transferred into the worker (~63 KiB/Act I episode;
     released incrementally as each chunk is decoded, so peak overlap with
     packed frames is bounded).
- **What is shared or transient:**
  - Expanded token tensors (`tokens`, `token_numbers`, `token_owners`): strictly
    **1 active frame** (~80 KiB) at a time.
  - Shared deduplicated dictionary of unique sequences: (~10–25 MiB across all 4
    characters, growing sublinearly with episode count).
- **Campaign depth caveat:** Fresh untrained agents in these benchmarks reached
  up to Floor 12 (Act I, avg 2.4–3.4 floors). Deeper Act II–III campaigns with
  larger decks and more combats per episode will proportionally increase
  Tactical frame count per episode by an unmeasured amount. Measure these campaigns by frame count.
- **Recommended practical campaign sizes (desktop administrator):**
  - **64 runs/round × 3 replay rounds (192 episodes):** Comfortable everyday
    campaign size (~80 MiB worker ArrayBuffers, ~90 s training at `width=16`).
  - **128 runs/round × 3 replay rounds (384 episodes):** Feasible on desktop
    (~142 MiB worker ArrayBuffers, ~172 s training at `width=16`); wall-clock
    CPU training time, rather than RAM, is now the primary practical limit.

---

## 8. Extended Endurance Regression (Milestone 8 Follow-Up)

A sustained regression trial ran `web/endurance_bench.mjs` (`--duration-min 60
--sample-sec 30 --runs 64 --rounds 6 --simulations 4 --eval-runs 8`) with the
final Milestone 8 control-plane fixes (`e0eeb1ff`, `a3c0d120`) and the
Milestone 9 memory-efficient `train_worker.mjs`, exercising concurrent
6-round × 64-run series (up to 192 episodes in the 3-round Tactical replay
window), held-out evaluations, retention pruning, periodic contributor
reconnects, Replay/Insights checks, and a `64M` late-joining observer at
minute 10:

- **Completed work:** **54.2 minutes**, **3,936 accepted results**, **52 signed
  training rounds**, and **52 completed held-out evaluations** with **zero
  training-worker errors** (compared to 41.2 minutes / 3,293 results / 38
  trained rounds in Milestone 8).
- **Minute-41 contributor failure did not recur in this trial:** `contrib1-128M-1slot` (which
  previously OOM'd at 41.2m / 3,293 results in Milestone 8) survived the entire
  **54.2m / 3,936 results / 52 trained rounds** with **0 failures** (peaking at
  `122M` linear before its scheduled reconnect at minute 45 reset it to `64M`,
  finishing at `111M` linear / `22.9M` BEAM).
- **`contrib2-256M-2slot`:** Survived all **54.2m / 3,936 results** with **0
  failures**, staying at **`133M` linear / `24.2M` BEAM** (identical linear
  high-water mark to Milestone 8's 41m despite +14 trained rounds and +643
  results).
- **`observer-64M`:** Joined at minute 10 (920 results), survived **24.2
  continuous minutes** up to **2,904 results / 35 trained rounds** before its
  first `eheap_alloc` (`3,332,104` bytes), reloaded cleanly into `64M` linear /
  `19.6M` BEAM, and continued syncing through 52 trained rounds (reloading on
  subsequent `eheap_alloc` spikes at minutes 38.3, 43.3, 44.9, 47.0, 52.5,
  53.1, and 53.6).
- **Next remaining control-plane limit identified:** `admin-256M` remained
  healthy through **53.6m / 3,908 results / 52 trained rounds** (`252M` linear /
  `26.4M` live BEAM) before hitting its `256M` WASM linear-memory ceiling at
  **54.2m / 3,936 results** while serving repeated 3,000–3,900-result catch-up
  syncs to the reloading `observer-64M`. Live BEAM usage was only `26.4M`
  at the last healthy sample. The gap is consistent with fragmentation,
  but transient allocations could also explain the failure. Compare stable
  and repeatedly reconnecting observers at matched history sizes, measuring
  outbound sync and pruning separately before assigning a cause.

For a follow-up using the same sync path, repeat the [control-plane
endurance procedure](CONTROL_PLANE_BENCHMARKS.md#reproduce-the-benchmarks)
at the existing memory limits. Aim for at least 60 minutes and 4,000 accepted
results across the swarm without allocation failures or recovery reloads.
Record scheduled reconnects separately.

---

## 9. Engine Fingerprint & Compatibility

- **Previous `engine_version`:** `ee9a7988791f1ef01e4581554e549fdd1de1901adff9b5f0502bc33326275ed9`
- **Final `engine_version`:** `b0a6fcc3a6e7f1b71f59c3bf0e79e6d6293ed48323b2733efd3d49d907f9fec4`
- **`rust_wasm_sha256`:** unchanged (`966b1fa2bbbb7a78db5778fc433102b8be941b00591477bc789d2e3370b7b99e`)

No new runtime modules were added; all modified browser training modules
(`train_worker.mjs`, `tactical_trainer.mjs`, `strategic_trainer.mjs`,
`experience_inputs.mjs`) remain covered by `SpireSwarm.EngineVersion` and
`web/hosting.mjs`. Upgrading starts a fresh `engine_version` IndexedDB scope as
designed. Wire protocol, experience format, `SWC2` checkpoints, and analytics
rollups are unchanged.

---

## 10. Physical-Device Limitations

No external physical devices or authorized remote deployments were available
during this session. All browser measurements are same-host macOS Chrome runs;
genuine mobile OS eviction and thermal behavior remain subject to physical
device verification. See the [device trial procedure](CONTROL_PLANE_BENCHMARKS.md#physical-device-verification).

## 11. Distributed-run preflight

At `a6ed1404`, the implementer reported a same-host Chrome rehearsal on an
Apple M4 Pro with five browser peers and five compute slots. Three rounds of
64 campaigns plus eight evaluations per round finished in 390.68 seconds
with 216 accepted results. Settings were four simulations, width 16, two
heads, one layer, and a three-round Tactical replay window. Reported peaks
were 64 MiB admin WASM linear memory and 115.9 MiB learner JS heap used.
Ten isolated catch-ups of 3,904 results each completed in 1.81–1.95 seconds
with admin linear memory at 64 MiB. The rehearsal scripts and raw reports
were unavailable in the review workspace. These are reported measurements.
The live memory ceiling from the earlier endurance trial remains unexplained.

The review reran 42 Elixir tests, the formatter, 148 JavaScript tests, and
the five-scenario Chrome suite with loopback access. The suite reproduced
same-browser reissue after producer exit, learner refresh during collection
and training, and pinned trainer execution with an explicit error when
the pinned worker was missing. The [Chrome suite](web/preflight_recovery_test.mjs)
checked that recomputation preserved one accepted result and one model
revision after producer exit. The original announcement was absent from the
post-recomputation check. The two-admin case checked eventual agreement with
ordinary publication timing. Live checkpoint export and restore were outside
the rehearsal. The [extended endurance trial](#8-extended-endurance-regression-milestone-8-follow-up)
measured sustained training and repeated catch-up together and hit the admin
memory ceiling at 54.2 minutes.

## 12. Local Tactical gradient sharding

The local benchmark runs Tactical minibatch shards in persistent Chrome
workers. Every shard reads the same weights, sums the gradients for its
examples, and returns its sum. The parent reduces the sums in shard order,
averages them, clips the aggregate gradient, and takes one Adam step.
Strategic training and the production browser trainer use the serial path.

Run from the repository root with an existing browser WASM build and Chrome.
Both commands generate the same 192 Ascension 0 campaigns with four MCTS
simulations and evaluate the trained checkpoints on the same 32 held-out
seeds. All three replay cohorts are generated from the initial checkpoint,
so this benchmark isolates fitting and evaluation within one round.

```sh
node --expose-gc swarm/web/training_memory_bench.mjs \
  --runs 64 --replay-rounds 3 --simulations 4 --seed 11001 --init-seed 777 \
  --browser --skip-build --shards 1,2,4 --eval-runs 32 --eval-start-seed 2000000 \
  --output /tmp/tactical-shards-b16.json
node --expose-gc swarm/web/training_memory_bench.mjs \
  --runs 64 --replay-rounds 3 --simulations 4 --seed 11001 --init-seed 777 \
  --browser --skip-build --shards 4 --batch-size 32 --eval-runs 32 \
  --eval-start-seed 2000000 --output /tmp/tactical-shards-b32.json
```

One shard must reproduce the serial checkpoint exactly. The unit test also
checks the summed gradient and one resumed Adam step against serial training,
and checks exact repeatability of a fixed multi-shard partition. Over many
steps, Float32 summation order can change the resulting weights. Paired
campaign outcomes therefore matter alongside weight differences and losses.

With the `de118dea` trainer, Chrome 159 on an Apple M4 Pro processed 12,287
Tactical frames and 558 Strategic decisions. Chrome timings include fitting
and its diagnostics. The development panel used seeds 2,000,000–2,000,031 at
the same search budget for every checkpoint. The replay campaigns were Act I
only.

| Tactical minibatch | Gradient workers | Tactical epochs | Total fit | Tactical steps | Mean held-out floors |
| ---: | --- | ---: | ---: | ---: | ---: |
| 16 | Serial | 64.53 s | 89.61 s | 2,304 | 5.188 |
| 16 | 1 | 64.20 s | 89.24 s | 2,304 | 5.188 |
| 16 | 2 | 43.51 s | 68.45 s | 2,304 | 4.438 |
| 16 | 4 | 33.75 s | 58.77 s | 2,304 | 4.219 |
| 32 | Serial | 63.20 s | 87.90 s | 1,152 | 4.781 |
| 32 | 4 | 32.73 s | 57.48 s | 1,152 | 4.781 |

At batch size 16, four workers reduced fit wall time by 34%. One shard
produced the exact serial checkpoint. The four-shard final Tactical loss was
1.124566 versus 1.124570 for serial, but the largest weight difference was
1.384 in the mechanics tag embedding. Across the 31 pairs that finished
without a cap for either checkpoint, the four-shard model cleared 0.90 fewer
floors on average, with 3 better, 16 tied, and 12 worse. Each multi-shard
checkpoint at batch size 16 had one capped run.

At batch size 32, four workers reduced fit wall time by 35%. Both checkpoints
matched on floors, wins, and cap status on all 32 seeds, including one capped
pair. Doubling the minibatch halved the number of Tactical optimizer steps,
and the serial batch-32 checkpoint cleared 0.55 fewer floors on average than
the serial batch-16 checkpoint across their 31 uncapped pairs. All checkpoints
had zero confirmed wins. The reported means include observed floors from
capped runs. Each configuration used one fit from the same initialization and
replay dataset. The experiment measured fit speed at fixed data coverage and
playing strength after that fit. Equal-wall-time closed-loop training and
late-act training data remain unmeasured.
