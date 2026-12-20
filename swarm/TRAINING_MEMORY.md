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
     sequence across the entire replay window (using an per-episode lookup cache
     to avoid redundant serialization). Dictionary storage is bounded by
     `O(catalog)` rather than `O(episodes)`. After preparation, `seal()` drops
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

In addition, every benchmark size (8, 48, 96, 192 episodes) and both Node and
Chrome (`Chrome/159.0.8154.108`) runs produced **byte-for-byte identical**
`outputModelSha256` and `analyticsSha256` digests:

| Workload | Baseline Model SHA-256 | Optimized Model SHA-256 | Match |
| --- | --- | --- | --- |
| 8 episodes (`8 × 1`) | `fc8b47520d87894e…` | `fc8b47520d87894e…` | Byte-identical |
| 48 episodes (`16 × 3`, Node & Chrome) | `f569dd5b60dbc5d8…` | `f569dd5b60dbc5d8…` | Byte-identical |
| 96 episodes (`32 × 3`) | `754fef78750f416b…` | `754fef78750f416b…` | Byte-identical |
| 192 episodes (`64 × 3`, Node & Chrome) | `b09de6968bcd5bec…` | `b09de6968bcd5bec…` | Byte-identical |

---

## 5. Reproducible Benchmark Commands

Run from `swarm/` on a quiet host (keep JSON outputs outside the repository):

```sh
# 48-episode reference workload with per-field tensor breakdown
node --expose-gc web/training_memory_bench.mjs --runs 16 --replay-rounds 3 \
  --breakdown --output /tmp/m9-48.json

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

All values are genuine measured workloads except the 384-episode baseline peak,
which is explicitly marked as projected from the linear ~91 KiB/Tactical-frame
baseline scaling to avoid unnecessary host memory pressure. Post-GC ArrayBuffer
peaks include the benchmark harness's retained compressed chunks (`0.55–23.52 MiB`).

| Episodes (Runs × Rounds) | Tactical Frames | Strategic Rows | Previous Peak AB (post-GC / pre-GC) | New Peak AB (post-GC / pre-GC) | Post-GC AB Reduction | Previous → New Post-GC Heap | Previous → New RSS | Previous → New Train Time |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 8 (`8 × 1`) | 596 | 75 | 69.4 / 95.7 MiB | **8.8 / 35.2 MiB** | **-87.3%** | 10.6 → **9.6 MiB** | 533 → **488 MiB** | 5.86 s → **5.76 s (-1.8%)** |
| 48 (`16 × 3`) | 3,308 | 109 | 300.4 / 314.4 MiB | **26.7 / 54.8 MiB** | **-91.1%** | 21.2 → **14.5 MiB** | 974 → **584 MiB** | 23.03 s → **22.69 s (-1.5%)** |
| 96 (`32 × 3`) | 6,557 | 297 | 604.8 / 627.4 MiB | **47.3 / 81.4 MiB** | **-92.2%** | 33.9 → **20.1 MiB** | 1,356 → **679 MiB** | 48.96 s → **46.74 s (-4.5%)** |
| 192 (`64 × 3`) | 12,548 | 501 | 1,142.1 / 1,156.0 MiB | **79.4 / 103.0 MiB** | **-93.0%** | 56.8 → **29.8 MiB** | 2,029 → **756 MiB** | 91.41 s → **87.65 s (-4.1%)** |
| 384 (`128 × 3`) | 24,543 | 983 | *~2,230 MiB (projected)* | **141.8 / 178.7 MiB** | **~-93.6%** | *~105 MiB (proj.)* → **48.9 MiB** | **894 MiB** | **171.92 s** (586.9 Tact ex/s) |

*Note on training time:* Rather than introducing a slowdown, the compact
representation runs **1.5%–4.5% faster** end-to-end because compiling each
unique dictionary entry once eliminates repeated string vocabulary lookups and
JS-array-to-TypedArray conversions during `campaignExamples`, offsetting the
lightweight per-epoch token copy. Tactical throughput stayed flat at
**578–602 ex/s** all the way from 8 to 384 episodes.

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
- **What is bounded by `O(catalog)` / `O(1)`:**
  - Expanded token tensors (`tokens`, `token_numbers`, `token_owners`): strictly
    **1 active frame** (~80 KiB) at a time.
  - Shared deduplicated dictionary: `O(catalog)` (~10–25 MiB across all 4
    characters, growing sublinearly with episode count).
- **Campaign depth caveat:** Fresh untrained agents in these benchmarks reached
  up to Floor 12 (Act I, avg 2.4–3.4 floors). Deeper Act II–III campaigns with
  larger decks and more combats per episode will proportionally increase
  Tactical frame count per episode (~2–4× more frames per episode), while still
  benefiting from the same >90% per-frame reduction.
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
- **Minute-41 contributor failure eliminated:** `contrib1-128M-1slot` (which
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
  (nearly 10× below linear), confirming that Emscripten 32-bit linear-memory
  fragmentation during repeated large outbound syncs and `Session` pruning is
  the next control-plane scaling limit for multi-hour campaigns past ~4,000
  results.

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
device verification following the procedure in [MEMORY.md](MEMORY.md).
