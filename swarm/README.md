# Popcorn compute proof of concept

This sibling Mix project runs seeded solo board-game simulations through the
same `:spire` APIs on native BEAM and in the browser.

## Toolchain

The Hex lock selects Popcorn **1.0.2** from the `~> 1.0` constraint. The matching
npm package is [@swmansion/popcorn 1.0.2](https://www.npmjs.com/package/@swmansion/popcorn/v/1.0.2).
The browser imports the JavaScript emitted by the Hex cook task, so a separate
npm install is unnecessary. Popcorn requires Elixir 1.19+ and an OTP 29 host for
this locked release. It builds the exported OTP 29.0.6 libraries for the bundled
WASM VM. The local toolchain is Elixir 1.20.5 compiled for OTP 29 and host OTP
29.1.2. Preserve the lock when reproducing the benchmark.

## Native benchmark

Run from `swarm/`.

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix deps.get
MIX_OS_CONCURRENCY_LOCK=0 mix test
MIX_OS_CONCURRENCY_LOCK=0 mix format --check-formatted
MIX_OS_CONCURRENCY_LOCK=0 MIX_ENV=prod mix spire_swarm.bench
```

Both workloads use solo Ironclad at 10 HP. Combat uses the printed starter
deck and one of three seeded Act I encounters. The campaign starts with a
fixed upgraded draft to give the heuristic a chance to exercise later acts.
It generates the printed Acts I–III maps, plays with normal defeat rules,
and advances after each boss while another act is available.
Each rollout has an independent policy RNG with stable action
tie-breaking. This is a lightweight heuristic workload for measuring compute.
The 4,000-decision cap reports truncations separately.

The default batch contains 32 fixed chunks per workload, with 64 combats or
16 campaigns per chunk. Each concurrency replays exactly those chunks. Use
`--chunks N` for a shorter batch and `--out PATH` to export the chunk results
and native timings as JSON. Each chunk contains aggregate counts, total
terminal HP, decisions, and how many campaigns reach Acts II and III. Its
SHA-256 digest covers the ordered records for every seed, including combat
turn and enemy HP or campaign floor, bosses defeated, deck and relic order.

## Browser benchmark

With dependencies fetched, run from `swarm/` using Node.js 22+ and a local
Chrome or Chromium installation.

```sh
node web/bench.mjs --headless
```

The runner cooks the production browser assets, generates native reference
results, serves both over loopback, and writes the browser measurements to
`web/browser-report.json`. It sets COOP to `same-origin` and COEP to
`require-corp`. On macOS it defaults to Chrome in `/Applications`. Elsewhere
it looks for `chromium` on PATH. Set `CHROME_BIN` or pass `--chrome PATH` to
select a different executable. Run `node web/bench.mjs` to open the printed
local URL yourself and select a worker count on the page. Use `--skip-build`
to serve existing assets and a native reference from the same source, or
`--chunks N` to generate a shorter batch.

Each browser worker runs one Popcorn VM with one regular BEAM scheduler.
Boot time runs from starting the pool to the last worker becoming ready.
The browser warms each worker on two seeds per workload, then times the
same chunks as native BEAM, including bridge overhead and VM replacements.
It replaces each VM after four timed chunks. It compares every digest and
aggregate field after timing. Speedup is relative to the same runtime's
one-worker result. Cooked sizes sum the WebAssembly module, JavaScript,
OTP manifest, and three archives fetched at startup.

## Milestone A results

Measured on December 4, 2026 with an Apple M4 Pro (12 cores, 24 GB), Elixir
1.20.5, host OTP 29.1.2, Popcorn 1.0.2, and headless Chrome 158.0.8127.108.
The browser page reported visible throughout. Each timing used 32 fixed
chunks per workload. The 2,048 combats (seeds 101–2148) produced 2,001 wins
and 47 losses. Of 512 campaigns (seeds 101–612), 433 reached Act II, 88
reached Act III, 13 won, 491 lost, and eight hit the 4,000-decision cap.
Throughput includes the capped campaigns.

| Cooked assets | Raw bytes | Gzip bytes |
| --- | ---: | ---: |
| Total | 14,354,405 (13.69 MiB) | 5,884,380 (5.61 MiB) |
| WASM module | 3,465,940 (3.31 MiB) | 1,415,351 (1.35 MiB) |

| Workload | Tasks or workers | Native sims/s | Native speedup | Browser sims/s | Browser speedup | Browser pool boot | Parity |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Act I combat | 1 | 341.11 | 1.00× | 83.01 | 1.00× | 172 ms | 32/32 |
| Act I combat | 2 | 666.60 | 1.95× | 158.54 | 1.91× | 153 ms | 32/32 |
| Act I combat | 4 | 1,312.33 | 3.85× | 300.65 | 3.62× | 244 ms | 32/32 |
| Act I–III campaign | 1 | 15.35 | 1.00× | 4.13 | 1.00× | 172 ms | 32/32 |
| Act I–III campaign | 2 | 29.92 | 1.95× | 8.96 | 2.17× | 153 ms | 32/32 |
| Act I–III campaign | 4 | 57.45 | 3.74× | 17.65 | 4.28× | 244 ms | 32/32 |

All 192 browser chunk comparisons matched the native digests and aggregate
stats. The initial pools shared boot measurements across both workloads.
Individual worker boot times were 172 ms, 148–153 ms, and 235–244 ms at
concurrency 1, 2, and 4 respectively. The 1-worker pool started with a fresh
Chrome profile. Later pools could reuse its asset cache.

The sustained one-worker campaign attempts hit a Wasm BEAM `eheap_alloc`
failure before completing the batch. A short-lived BEAM task per chunk did
not resolve it with Popcorn's default 2 GiB desktop memory ceiling. The
timed harness completed with bounded VM lifetimes. Campaign timings
included 7, 6, and 4 replacement boots at concurrency 1, 2, and 4. Each
combat timing included 8 replacements.

The build uses Popcorn's crypto runtime for SHA-256 and its default packaging
with tree-shaking disabled. Popcorn's cook report flags the host-only Brotli
NIF. The packaged worker booted and hashed chunks successfully in Chromium.

**Go for supplementary browser compute. No-go for browser-primary compute.**
The four-worker browser pool delivered 23% of native combat throughput and
31% of native campaign throughput on this host. Exact parity and parallel
scaling support using browser workers for bounded jobs. The allocator failure
and throughput gap favor native BEAM for sustained work. Each row represents
one timed batch. Background tabs, mobile devices, and network transfer time
remain unmeasured.
