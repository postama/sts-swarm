# Control-Plane Memory Benchmarks

These historical benchmarks measured Popcorn WASM memory during live
campaigns, historical catch-up, and sustained browser swarm workloads.

## Test environment

Measurements were collected on an Apple M4 Pro (12 logical CPUs, 24 GiB RAM,
macOS) with Chrome 159.0.8154.108, Elixir 1.19 / OTP 29, and Popcorn 1.0.2
(32-bit WASM, 64 MiB initial linear memory). All browser peers ran in Chrome
contexts on the same host.

- Baseline engine version `6457ced9b6a3287e203178035f6c3e6dd7f5c2bfd384afdd048863c479a97862`
- Final engine version `ee9a7988791f1ef01e4581554e549fdd1de1901adff9b5f0502bc33326275ed9`
- Rust WASM SHA-256 for both builds `966b1fa2bbbb7a78db5778fc433102b8be941b00591477bc789d2e3370b7b99e`

The harness measured WASM linear memory with
`WebAssembly.Memory.buffer.byteLength` and live BEAM usage with
`:erlang.memory/0`. With `--beam-stats`, it also sampled process heaps and
mailboxes through `:erlang.process_info/2`. Linear memory retains its
high-water mark, so the report compares it with live BEAM usage when
interpreting growth.

## Reproduce the benchmarks

Run from `swarm/` with Chrome installed and browser assets already built.
Build the tested revision's assets to compare with the historical results.

```sh
# 1. Idle connected fixed overhead
node web/control_memory_bench.mjs --skip-build --beam-stats \
  --scenario idle --memory 128M --duration 10 --output /tmp/m8-idle.json

# 2. Live 1,024-run capacity probe (baseline failure workload)
node web/control_memory_bench.mjs --skip-build --beam-stats \
  --scenario capacity --memory 64M --slots 1,2 --runs 1024 --simulations 1 \
  --late-join-at 600 --duration 150 --settle-sec 10 --output /tmp/m8-cap-64m.json

# 3. Protocol-fixture isolation matrix (1x1024 vs 4x256 vs 16x64 vs 4x256 series)
node web/control_memory_bench.mjs --skip-build --beam-stats \
  --scenario fixture-matrix --memory 64M --output /tmp/m8-fixture-64m.json

# 4. Historical catch-up sync scalability (1,024 to 8,192 results)
node web/control_memory_bench.mjs --skip-build --beam-stats \
  --scenario sync-scale --memory 64M --sync-counts 1024,2048,4096,8192 \
  --output /tmp/m8-sync-64m.json

# 5. Sustained 60-minute multi-round endurance trial
node web/endurance_bench.mjs --skip-build --duration-min 60 --sample-sec 30 \
  --runs 64 --rounds 6 --simulations 4 --eval-runs 8 \
  --output /tmp/m8-endurance-60m.json
```

## Baseline failures

- In the live 1,024-run workload (one simulation per decision, contributors
  with one and two slots), the contributors ran out of linear memory after
  451 and 496 results at 64 MiB, and after 766 and 946 results at 128 MiB.
  At 256 MiB both finished and peaked at 191.2 MiB.
- During the 128 MiB live trial, the baseline copied complete result maps
  into the Scheduler and Session repeatedly. Near 750 results, the Session
  heap reached 3.93–5.14 MiB and the Scheduler heap reached 2.72 MiB.
- A late joiner syncing 4,096 results at 128 MiB failed on an
  `eheap_alloc` request for 11,939,512 bytes while processing a single batch.
- In a longer trial with more than 3,000 results, full-sweep collections of
  the Replica process heap triggered 1.27–3.99 MiB allocations while linear
  memory rose to 229 MiB and live BEAM usage stayed near 23 MiB.

## Before-and-after comparison

### Live capacity and fixture matrix

| Scenario | Baseline linear peak | Final linear peak | Final BEAM total | Accepted results | Outcome |
| --- | ---: | ---: | ---: | ---: | --- |
| Idle connected (`128M`, admin / observer) | 64.0 / 64.0 MiB | 64.0 / 64.0 MiB | 15.1–15.3 MiB | 0 | Passed |
| `64M` live 1,024-run (1+2 slots) | **64.0 MiB (OOM)** | **64.0 MiB** | 16.7–17.2 MiB | 451–496 → **1,024** | Failed → **Completed** |
| `64M` live 1,024-run + late observer at 600 | *(untested; OOM'd)* | **64.0 MiB** (all 4 peers) | 17.4–18.6 MiB | **1,024** (all 4) | **Completed** |
| `128M` live 1,024-run (1+2 slots) | **127.9 MiB (OOM)** | **64.0 MiB** (all 4 peers) | 18.3–24.6 MiB | 766–946 → **1,024** | Failed → **Completed** |
| `256M` live 1,024-run (1+2 slots) | 191.2 MiB (contribs) / 92.2 MiB (admin) | **64.0 MiB** | ~17–20 MiB | 1,024 | Completed (3× lower linear peak) |
| Fixture `1×1024`, `4×256`, `4×256` series | 92.2 MiB (`256M`) | **64.0 MiB** (`64M`) | 17.1–18.3 MiB | 1,024 | Completed |
| Fixture `16×64` rounds | 76.8 MiB (`256M`) | **64.0 MiB** (`64M`) | 16.6 MiB | 1,024 | Completed |

### Historical catch-up synchronization

| Synced results | Baseline (`128M`) | Final (`64M`, ETS + 64-msg chunks) | Time to first metadata | Total catch-up | Receiver BEAM / ETS / `Replica` heap |
| ---: | --- | --- | ---: | ---: | --- |
| 1,024 | 64 / 64 MiB (369 ms) | **64.0 / 64.0 MiB** | 334 ms → **119 ms** | 325 ms | 16.0 MiB / 1.04 MiB / 10 KiB |
| 2,048 | 64 / 76.8 MiB (577 ms) | **64.0 / 64.0 MiB** | 510 ms → **66 ms** | 478 ms | 16.8 MiB / 1.80 MiB / 10 KiB |
| 4,096 | **Receiver OOM (11.9 MiB alloc)** | **64.0 / 64.0 MiB** | **60 ms** | 904 ms | 18.4 MiB / 3.34 MiB / 59 KiB |
| 8,192 | *(not reachable)* | **64.0 / 64.0 MiB** | **63 ms** | 1,727 ms | 21.4 MiB / 6.42 MiB / 20 KiB |

Repeated reconnects produced **zero** additional linear-memory growth and
**zero** duplicate result records.

## Training-worker memory profile

A standalone Node (`--expose-gc`) probe measured 3 rounds × 16 runs, or
**48 genuine Act I episodes** (`width=16, heads=2, layers=1`, 1 sim/decision,
`3,048` tactical frames, `125` strategic rows):

| Stage | V8 `heapUsed` | `ArrayBuffers` | Notes |
| --- | ---: | ---: | --- |
| 1. Compressed blobs loaded | 7.6 MiB | 3.2 MiB | 2.94 MiB gzipped across 48 episodes |
| 2. Model + Adam initialized | 9.1 MiB | 4.0 MiB | +0.75 MiB for `SWC2` weights + Adam moments |
| 3. Decoded & replay prepared | 51.3 MiB | **270.2 MiB** | ~90× expansion (~89 KiB / tactical frame) |
| 4. Initial forward loss | 90.8 MiB | **291.1 MiB** | Peak temporary forward buffers |
| 5. Strategic 3 epochs + Adam | 74.8 MiB | 275.4 MiB | 125 strategic rows |
| 6. Tactical 3 epochs + Adam | 63.6 MiB | 279.0 MiB | 3,048 tactical frames |
| 7. Encoded outputs (`model` + `rollup`) | 63.7 MiB | 279.7 MiB | 329.2 KiB model + 3.6 KiB analytics rollup |
| 8. Released (post-GC) | 13.6 MiB | **4.6 MiB** | Buffers remaining after GC in the Node probe |

## Endurance results

Two sustained multi-wave endurance trials ran genuine 4-simulation campaigns
across 2 concurrent 6-round × 64-run series (8 held-out evals/round, real
`train_worker` updates, retention pruning past Round 3, periodic contributor
reconnects, a `64M` late-joining observer at minute 10, periodic Replay/Insights
checks, and idle settle windows):

- **Pre-ETS trial (v3, 41.4 min, 2,936 results, 39 trained rounds, 39 evals):**
  - `admin-256M` grew to `229 MiB` linear (`23.1 MiB` BEAM); `contrib2-256M` to
    `133 MiB` (`22.7 MiB` BEAM). Both survived with 0 failures.
  - `observer-64M` hit `eheap_alloc` at 17.1m (1,289 results) and after reload
    every ~5–7 min; `contrib1-128M` hit `128M` at 41.4m (2,936 results).
  - The diagnostic trace attributed repeated allocations to the
    `spire_swarm_replica` process, whose heap reached 5.45 MiB.
- **ETS trial (41.2 min, 3,293–3,384 results, 38 trained rounds, 38 evals):**
  - `admin-256M` dropped from `229 MiB` → **`159 MiB`** linear (`22.9–24.1 MiB`
    BEAM), 0 failures.
  - `contrib2-256M` stayed at **`133 MiB`** linear (`22.6–24.5 MiB` BEAM), 0
    failures.
  - `observer-64M` survived **25.7 continuous minutes** up to **2,888 results /
    33 trained rounds** before hitting `eheap_alloc: 1272748 bytes`, reloaded
    cleanly into `64M` linear / `19.7 MiB` BEAM, and continued to 3,293 results.
  - `contrib1-128M` reached 41.2m / 3,293 results before hitting `128M`; BEAM
    inspection isolated the remaining `2.3–3.7 MiB` heap spike to unfiltered
    `obsolete_blobs` scans over already-pruned rounds and full-manifest
    `Scheduler` queries, both subsequently fixed in `e0eeb1ff`.
  - **Runtime failure recovery verified under genuine OOM:** When `observer-64M`
    or `contrib1-128M` hit genuine `eheap_alloc`, the failed browser immediately
    stopped advertising capacity (`activeWorkers` dropped `3 → 2`), other peers
    continued computing uninterrupted, completed results remained intact in
    IndexedDB, reload recovered full history cleanly without reload loops, and
    `controlFailure` surfaced the exact `eheap_alloc` diagnostic.

## Physical-device verification

The trials used a single macOS host. They did not measure mobile OS eviction,
thermal or battery behavior, or network conditions between separate devices.

For a device trial, record the engine version, OS, browser, RAM, power state,
and network type. Run a multi-round campaign on a desktop admin, a separate
contributor, and a phone or tablet observer. Repeat with one mobile compute
slot. Check late-join catch-up with at least 1,024 results, screen lock and
background behavior, reconnection, and reload recovery after OS eviction.
Record thermal and battery behavior over at least 30 minutes.
