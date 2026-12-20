# Control-Plane Memory Scalability & Distributed Endurance

This document records the Milestone 8 memory ownership model, measurement
methodology, failure reproduction, architectural fixes, before-and-after
benchmarks, extended endurance results, training-worker memory profile, and
recommended memory budgets for Spire Swarm.

All measurements below were collected on an **Apple M4 Pro** (12 logical CPUs,
24 GiB RAM, macOS) running **Chrome 159.0.8154.108**, **Elixir 1.19 / OTP 29**,
and **Popcorn 1.0.2** (`word_size = 4`, 32-bit `wasm32` linear memory,
`initial = 64 MiB`). Same-host multi-context Chrome trials are explicitly
distinguished from genuine physical-device testing.

---

## 1. Memory Ownership Model

Each browser session separates memory across eight distinct domains. A small
renderer JS heap does not imply low Popcorn WASM or Web Worker memory.

| Domain | Owner | Primary Allocations | Scaling Behavior |
| --- | --- | --- | --- |
| **Popcorn control VM** | `out/worker.mjs` (`beam.wasm`) | Fixed OTP runtime (~15.1 MiB BEAM total: ~3.9 MiB code, ~0.3 MiB atoms, ~8.3 MiB base processes/system), ETS result table (`ets_alloc`, ~0.78 KiB/result), GenServer heaps (`eheap_alloc`), binaries | Fixed ~15.1 MiB + ~0.78 KiB/result in off-heap ETS; process heaps stay bounded (<100 KiB each for `Replica`, `Scheduler`, `Peer`, `Mesh`) |
| **Browser renderer** | Svelte 5 + `session.js` | `runs` map (manifests, results, active leases), 60-second throughput history, mounted Chart.js canvases, DOM | ~3.9 MiB idle → ~12–35 MiB peak during 1,024-run rounds (drops to ~4–14 MiB post-GC) |
| **Simulation workers** | `tactical_experience_worker.mjs` (1 per compute slot) | `spire_wasm` linear memory, cached `SWC2` model bytes, per-episode JS accumulator | Proportional to active compute slots; bounded per-slice WASM execution |
| **Training worker** | `train_worker.mjs` (ephemeral, admin only) | Gzipped experience blobs → decoded `Float32Array` tactical/strategic tensors → forward/grad/Adam buffers | Dominant peak RAM domain during learning (~89 KiB/decoded tactical frame; ~291 MiB ArrayBuffers for 48 Act I episodes); terminated immediately after round training |
| **Communication** | `Peer` + `OtpMesh` + `RTCDataChannel` | WebRTC SCTP buffers, bounded 64-message sync chunks, JS `#syncCaches` | Bounded per-chunk in BEAM (~64 messages); JS `#syncCaches` cleared on `mesh_sync_batch` or `mesh_peer_closed` |
| **Experience retrieval** | `BlobCoordinator` + `PeerBlobs` | Waiter/timer maps in OTP; in-flight 12 KiB `blob_part` arrays and reassembly buffer in JS (bypasses OTP decoder) | Proportional to concurrent active transfers (`@prefetch_limit = 3`, max 4 outbound sends/peer) |
| **Replay worker** | `replay_worker.mjs` (serialized, on-demand) | Single reconstructed trace + cached `spire_wasm` runtime | Serialized one replay at a time; paired analysis discards traces after each pair |
| **IndexedDB** | `LocalStore` (`spire-swarm` v3) | Scoped `tier1` metadata + `experience` blobs (`[room, publicHex, engineVersion]`) | Persistent on disk; obsolete experience & superseded models pruned automatically on training advancement; superseded engines pruned on load |

---

## 2. Measurement Methodology & Introspection

### Verified Popcorn 1.0.2 Introspection APIs

Verified directly inside the browser Popcorn WASM runtime via
`SpireSwarm.Control` (`["memory_stats"]`):

- `:erlang.memory/0` — reports `total`, `processes`, `processes_used`, `system`,
  `atom`, `atom_used`, `binary`, `code`, and `ets` accurately in bytes.
- `:erlang.process_info/2` — reports `heap_size`, `total_heap_size`,
  `message_queue_len`, `registered_name`, and `dictionary` (`:"$initial_call"`).
- `:erlang.system_info(:wordsize)` — returns `4` (32-bit WASM).
- `:erlang.system_info(:process_count)` — returns live BEAM process count (~56–59).
- WASM linear memory (`WebAssembly.Memory.buffer.byteLength`) — sampled in the
  benchmark harness by instrumenting `/out/worker.mjs` in memory without modifying
  production assets.

### Important Distinctions

- **WASM linear memory is monotonic:** Emscripten's `WebAssembly.Memory` starts
  at `64 MiB` (`1024 × 64 KiB` pages) and grows in ~1.2× steps up to
  `maxMemoryBytes` (`64M`, `128M`, `256M`, etc.). It never shrinks back to the
  OS. A linear buffer remaining at its high-water mark does **not** by itself
  indicate a leak; compare against live `:erlang.memory/0` (`total`, `processes`,
  `ets`, `binary`).
- **Allocator fragmentation vs. live usage:** Because WASM has no `mmap`/`munmap`
  page unmapping, repeatedly allocating and freeing multi-megabyte contiguous
  `eheap_alloc` process heaps inside 32-bit linear memory fragments `dlmalloc`
  and forces linear-memory growth far above live BEAM usage.

### Reproducible Benchmark Commands

Run from `swarm/` with Chrome installed (keep JSON outputs outside the repo):

```sh
# 1. Idle connected fixed overhead
node web/control_memory_bench.mjs --skip-build --beam-stats \
  --scenario idle --memory 128M --duration 10 --output /tmp/m8-idle.json

# 2. Live 1,024-run capacity probe (reproduces original Milestone 7 workload)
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

---

## 3. Root Cause of the Original Failure

Baseline engine fingerprint:
`6457ced9b6a3287e203178035f6c3e6dd7f5c2bfd384afdd048863c479a97862`
(`rust_wasm_sha256`: `966b1fa2bbbb7a78db5778fc433102b8be941b00591477bc789d2e3370b7b99e`).

Repeating the Milestone 7 workload (1,024-run round, 1 sim/decision, 1+2 slots)
reproduced the exact failure down to the exact failing allocation size:

- **At `128M`:** `contributor-2-2slot` failed at **766 results** with
  `eheap_alloc: Cannot allocate 3332104 bytes of memory (of type "heap")` (exact
  match to Milestone 7). `contributor-1-1slot` failed at **946 results** with
  `eheap_alloc: Cannot allocate 3998524 bytes`. Even the compute-free `admin`
  grew from `64.0 MiB` to `110.6 MiB` linear memory.
- **At `64M`:** `contributor-2-2slot` failed at **451 results** and
  `contributor-1-1slot` at **496 results**, both with
  `eheap_alloc: Cannot allocate 2059352 bytes`.
- **At `256M`:** All three peers completed 1,024 results, but **both contributors
  peaked at `191.2 MiB` WASM linear memory** (75% of the 256 MiB ceiling),
  proving that raising the desktop ceiling to 256 MiB only postponed exhaustion.

BEAM process-level profiling (`--beam-stats`) isolated three distinct root causes:

1. **Cross-process full-replica copying (`Replica.list_manifests/1`, `Replica.get_manifest/2`):**
   Every `%Replica.Entry{}` carried the entire `results` map. `Scheduler` copied
   all entries on every `schedule_slots` wake (firing on every `mesh_state` /
   `onChange` event), and `Session.record_message/4` copied the manifest's full
   `results` map on **every single incoming result** ($O(N^2)$ copied terms per
   round), plus every 1-second `:tick`. At ~750 results, `spire_swarm_replica`
   held `0.86–1.39 MiB`, while `spire_swarm_session` ballooned to `3.93–5.14 MiB`
   and `SpireSwarm.Scheduler` to `2.72 MiB`. Those repeated multi-megabyte
   copies triggered BEAM Fibonacci heap-growth steps (`2,059,352` → `3,332,104` →
   `3,998,524` bytes) in `eheap_alloc`.
2. **Monolithic historical synchronization:**
   `Replica.delta/2` built the entire delta list in memory; `Peer` buffered up to
   65,536 incoming sync messages in `pending_sync`, copied them to `Mesh`, and
   `Control` emitted a single `mesh_sync_batch` across the Popcorn WASM boundary.
   Syncing **4,096 results** at `128M` crashed the late-joining receiver with
   `eheap_alloc: Cannot allocate 11939512 bytes`.
3. **On-heap historical storage & unpruned `obsolete_blobs` scans:**
   During extended multi-round trials (3,000+ results across 70+ manifests),
   keeping all historical `results` on `spire_swarm_replica`'s GenServer heap
   caused multi-megabyte full-sweep GC churn (`1.27–3.99 MiB` `eheap_alloc`
   allocations), fragmenting WASM linear memory (`64M → 229M`) even while live
   BEAM memory stayed at `23 MiB`. Additionally, `compute_obsolete_blobs`
   re-collected and sorted digests from all already-pruned rounds on every
   training report.

---

## 4. Implemented Architectural Fixes

1. **Zero-copy `Replica` projections & bounded `Scheduler`/`Session` state (`1b7cf50e`):**
   - Added `Replica.manifest_count/1`, `get_manifest_meta/2`,
     `list_manifest_summaries/1`, `active_leases/2`, `next_lease_expiry/4`,
     `find_available_chunk/8`, and in-place `obsolete_blobs/3`.
   - `Scheduler` prunes completed/canceled manifests from `model_ready` and
     expired entries from `chunk_retry_at`; `compute.js` suppresses redundant
     `scheduler_update_peers` + `scheduler_wake` casts when peers are unchanged.
   - `Session` replaced its $O(N^2)$ `pending_prefetch` list with `:queue` +
     `MapSet` and clears expired leases on completion/cancellation.
2. **Bounded chunked historical synchronization (`2c286883`, `947d8b27`, `e24df9f4`):**
   - Added cursor-paginated `Replica.delta_chunk/4` and 64-message streaming in
     `Peer` → `Mesh` → `Control` → `OtpMesh` while preserving single-transaction
     IndexedDB persistence on `mesh_sync_batch` and safe partial persistence on
     interrupted sync (`mesh_peer_closed`).
   - Added `Process.flag(:fullsweep_after, 20)` on transient-burst coordinators
     (`Peer`, `Mesh`, `Session`, `Scheduler`) and explicit post-sync GC in `Peer`
     and `Mesh`.
3. **Off-heap ETS result storage & filtered pruning (`aeab3686`, `e0eeb1ff`):**
   - Moved `Replica`'s immutable historical `results` off the GenServer heap into
     a `:protected` `:ets` table owned by `Replica` (`ets_alloc`), cutting
     `spire_swarm_replica`'s process heap from `9.15 MiB` to **`20 KiB`** at
     8,192 results and eliminating multi-megabyte `eheap_alloc` GC churn.
   - Filtered `Replica.obsolete_blobs/4` against `Session.offered_blobs` in-place
     and added `Replica.list_active_manifest_summaries/2` for `Scheduler`.

---

## 5. Before-and-After Comparison

### Live Capacity & Fixture Matrix (1,024 results)

| Scenario | Baseline linear peak | Final linear peak | Final BEAM total | Accepted results | Outcome |
| --- | ---: | ---: | ---: | ---: | --- |
| Idle connected (`128M`, admin / observer) | 64.0 / 64.0 MiB | 64.0 / 64.0 MiB | 15.1–15.3 MiB | 0 | Passed |
| `64M` live 1,024-run (1+2 slots) | **64.0 MiB (OOM)** | **64.0 MiB** | 16.7–17.2 MiB | 451–496 → **1,024** | Failed → **Completed** |
| `64M` live 1,024-run + late observer at 600 | *(untested; OOM'd)* | **64.0 MiB** (all 4 peers) | 17.4–18.6 MiB | **1,024** (all 4) | **Completed** |
| `128M` live 1,024-run (1+2 slots) | **127.9 MiB (OOM)** | **64.0 MiB** (all 4 peers) | 18.3–24.6 MiB | 766–946 → **1,024** | Failed → **Completed** |
| `256M` live 1,024-run (1+2 slots) | 191.2 MiB (contribs) / 92.2 MiB (admin) | **64.0 MiB** | ~17–20 MiB | 1,024 | Completed (3× lower linear peak) |
| Fixture `1×1024`, `4×256`, `4×256` series | 92.2 MiB (`256M`) | **64.0 MiB** (`64M`) | 17.1–18.3 MiB | 1,024 | Completed |
| Fixture `16×64` rounds | 76.8 MiB (`256M`) | **64.0 MiB** (`64M`) | 16.6 MiB | 1,024 | Completed |

### Historical Catch-Up Synchronization (`sync-scale`, protocol fixture)

| Synced results | Baseline (`128M`) | Final (`64M`, ETS + 64-msg chunks) | Time to first metadata | Total catch-up | Receiver BEAM / ETS / `Replica` heap |
| ---: | --- | --- | ---: | ---: | --- |
| 1,024 | 64 / 64 MiB (369 ms) | **64.0 / 64.0 MiB** | 334 ms → **119 ms** | 325 ms | 16.0 MiB / 1.04 MiB / 10 KiB |
| 2,048 | 64 / 76.8 MiB (577 ms) | **64.0 / 64.0 MiB** | 510 ms → **66 ms** | 478 ms | 16.8 MiB / 1.80 MiB / 10 KiB |
| 4,096 | **Receiver OOM (11.9 MiB alloc)** | **64.0 / 64.0 MiB** | **60 ms** | 904 ms | 18.4 MiB / 3.34 MiB / 59 KiB |
| 8,192 | *(not reachable)* | **64.0 / 64.0 MiB** | **63 ms** | 1,727 ms | 21.4 MiB / 6.42 MiB / 20 KiB |

Repeated reconnects produced **zero** additional linear-memory growth and
**zero** duplicate result records.

---

## 6. Training-Worker Staged Memory Profile

Measured via a standalone Node (`--expose-gc`) probe over 3 rounds × 16 runs =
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
| 8. Released (post-GC) | 13.6 MiB | **4.6 MiB** | Browser calls `worker.terminate()` to release OS memory |

**Implication:** Decoded Tactical replay tensors (~5.6 MiB per Act I episode,
larger for Act II–III) are the dominant memory consumer during training—roughly
**15× larger** than the entire Popcorn control VM. At 64–128 runs/round across
a 3-round Tactical replay window (192–384 episodes), `train_worker.mjs` will
allocate ~1.1–2.2+ GiB of `Float32Array`s. Streaming/chunked replay decoding in
`train_worker.mjs` is the primary Milestone 9 scaling opportunity.

---

## 7. Extended Endurance Results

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
  - Diagnostic trace pinpointed `spire_swarm_replica`'s `5.45 MiB` process heap
    churning `eheap_alloc` carriers.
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

---

## 8. Recommended Memory Budgets & Worker Capacity

| Role / Device Class | Recommended Control VM Ceiling | Evidence Basis |
| --- | --- | --- |
| **Desktop (`admin`, contributor, combined)** | **256 MiB** (keep current default) | Provides >10× headroom over live BEAM usage (~16–24 MiB) and absorbs Emscripten linear-memory fragmentation across multi-hour, multi-thousand-result campaigns without constraining desktop RAM. |
| **Mobile (`observer`, 1-slot contributor)** | **64 MiB** (keep current default) | Now comfortably sustains full 1,024-run rounds, 8,192-result catch-up sync (21.4 MiB BEAM / 64.0 MiB linear), and ~2,500–3,000+ result multi-round observation. Very long multi-hour campaigns on high-RAM phones/tablets can be re-evaluated after physical-device testing. |

**Worker slot sizing (`worker_slots.js`):** Existing RAM-aware slot caps
(`deviceMemory <= 2` → 1 slot; `deviceMemory <= 4` or mobile → ≤2 slots;
desktop → `cores - 1`) remain appropriate. Control-plane memory is now small and
predictable (~16–25 MiB live BEAM), so compute worker WASM/JS memory and
admin `train_worker.mjs` replay tensors are the binding device-RAM constraints.

---

## 9. Engine Fingerprint & Compatibility

- **Baseline `engine_version`:** `6457ced9b6a3287e203178035f6c3e6dd7f5c2bfd384afdd048863c479a97862`
- **Final `engine_version`:** `ee9a7988791f1ef01e4581554e549fdd1de1901adff9b5f0502bc33326275ed9`
- **`rust_wasm_sha256`:** unchanged (`966b1fa2bbbb7a78db5778fc433102b8be941b00591477bc789d2e3370b7b99e`)

All 11 OTP coordination modules remain covered by `EngineVersion`; no modules
were removed from fingerprint coverage and no compatibility checks or storage
isolation rules were weakened. Because the production fixes modify fingerprinted
OTP coordination modules (`replica.ex`, `scheduler.ex`, `session.ex`, `peer.ex`,
`mesh.ex`, `control.ex`), upgrading starts a new `engine_version` storage scope
on load as designed.

---

## 10. Physical-Device Verification Procedure & Limitations

No external physical devices or authorized remote deployments were available
during this session; all measurements above are same-host macOS Chrome
multi-context runs. To validate on genuine hardware:

1. Deploy the updated build (`node web/build_deploy.mjs` + Wrangler) to an
   authorized staging room and record the deployed `engine_version`, OS/browser
   versions, device RAM, power state, and network type.
2. Join with: (a) a desktop administrator, (b) a separate physical laptop/desktop
   contributor (1–2 slots), and (c) a physical phone/tablet observer (`64M`
   mobile ceiling), plus a separate trial enabling 1 mobile contributor slot.
3. Run a multi-round campaign (e.g., 4 rounds × 64 runs, 4 sims, 8 eval runs)
   and verify: initial handshake, catch-up sync of ≥1,024 results on a late
   mobile observer, background/screen-lock wake-lock behavior, network drop +
   reconnection catch-up, thermal/battery stability over ≥30 minutes, and
   explicit reload recovery if a constrained mobile tab is evicted by the OS.
4. Keep room keys, invite URLs, and raw device identifiers out of committed
   reports.
