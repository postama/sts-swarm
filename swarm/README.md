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

## Milestone B: Two-tab WebRTC swarm

From `swarm/`, with the Mix dependencies and browser toolchain above:

```sh
npm ci --prefix signaling
node web/swarm_bench.mjs
```

Open the printed `/swarm.html` URL in two Chrome or Chromium tabs. Join the
same room from both, wait for each to show one connected peer, then launch
from either tab. The page runs 2,048 seeded combats as 32 chunks of 64.
Each tab has two Popcorn workers and replaces each VM after four timed
chunks. The page shows accepted chunks per peer, deduplicated progress,
parity against the bundled native BEAM reference, and aggregate throughput.
Reload both tabs for a new run.

The driver builds the Popcorn bundle and native reference from the same
source. Use `--skip-build` to reuse both outputs together. Use `--host` and
`--port` to set the listener address and port. The embedded local relay
works offline after dependencies and assets are available. To run signaling
separately on the LAN:

```sh
HOST=0.0.0.0 PORT=8787 node signaling/local.mjs
```

Enter the relay URL in the page's **Signaling URL** field. The page appends
`/rooms/<name>` using the **Room** field. Loopback HTTP works in Chrome.
For cross-machine access, serve the page on HTTPS with
`Cross-Origin-Opener-Policy: same-origin` and
`Cross-Origin-Embedder-Policy: require-corp`. Put the local relay behind a TLS
reverse proxy with WebSocket upgrades and use its `wss://` URL from the page.

### Cloudflare signaling

From `swarm/`, sign in to Cloudflare and deploy the Worker:

```sh
npx wrangler login
npx wrangler deploy --config signaling/wrangler.toml
```

The migration creates the SQLite-backed `SignalingRoom` Durable Object.
The Worker routes each room by name. Hibernatable WebSocket attachments
retain peer IDs, and the relay handles room discovery and point-to-point
SDP/ICE signaling. Rollout manifests, claims, and results travel on the
WebRTC DataChannel. The same signaling messages work with the local relay.
[Cloudflare WebSocket Hibernation example](https://developers.cloudflare.com/durable-objects/examples/websocket-hibernation-server/)

Host `swarm.html`, `swarm.mjs`, `rtc_room.mjs`, `protocol.mjs`,
`worker_pool.mjs`, `swarm-reference.json`, and the cooked `out/` directory
on the HTTPS static origin using the isolation headers above. Enter the
deployed Worker's `wss://` hostname as the signaling URL in both tabs. The
page also accepts `room` and `signaling` query parameters.

The **ICE servers** field accepts a JSON array. It defaults to `[]` for
direct host candidates on the same machine or LAN. For internet peers,
provide a reachable STUN server, for example
`[{"urls":"stun:stun.example.net:3478"}]`. STUN can discover public
addresses, while restrictive NATs or firewalls can require TURN. Add an
`RTCIceServer` object with your TURN URL, username, and credential on both
tabs to allow that relay path. Cloudflare signaling and the local WebSocket
relay have no TURN service. Use room names shared with trusted peers.
[WebRTC peer connections and ICE](https://webrtc.org/getting-started/peer-connections)

### Protocol and benchmark

The compute protocol uses JSON text with `protocol_version: 1` on every
`hello`, `manifest`, `claim`, and `result`. Each peer checks the engine
fingerprint built from the simulator and rollout source before accepting
work. A chunk starts at `start_seed + chunk_index * chunk_size`. Claims
expire after 15 seconds of the receiver's monotonic clock. Peers can
reclaim expired chunks and accept late results. The first result for a
manifest and chunk wins. An identical digest is a replay even when the
peer or summary differs, and a conflicting digest raises an error. State
is held in browser memory for one manifest per page session.

```sh
node web/swarm_bench.mjs --headless
```

The benchmark uses two workers per tab and runs the identical manifest
with one tab and then two connected tabs. It warms the workers and waits
for the DataChannel handshake before timing. The launcher measures from
manifest publication until it has accepted every distinct chunk, including
VM replacements and result delivery. The two-tab case sends one replay
with a modified summary from each tab and checks the retained digest and
summary on both. It verifies that both tabs contribute accepted chunks
and that the selected ICE path uses direct host candidates. The test
Chrome profile permits loopback ICE and disables mDNS candidate masking
to run independently of the local mDNS service. The detailed report goes
to `web/swarm-report.json`.

Measured December 4, 2026 on one Apple M4 Pro (12 cores, 24 GB), with
Chrome 158.0.8127.108, Elixir 1.20.5, host OTP 29.1.2, and Popcorn 1.0.2.

| Tabs | Total workers | Elapsed | Aggregate sims/s | Accepted chunks by tab | Native matches |
| --- | ---: | ---: | ---: | --- | ---: |
| 1 | 2 | 17.16 s | 119.32 | 32 | 32/32 |
| 2 | 4 | 6.48 s | 316.23 | 16 + 16 | 32/32 on each tab |

The two-tab batch was **2.65× as fast** (+165.0%). Each tab received and
discarded one altered-summary replay, with zero digest mismatches or
duplicate corruption. The first tab became hidden during the paired run.
The headless harness disabled background timer throttling and renderer
backgrounding. These measurements cover one batch per configuration on a
single host. Wrangler bundled the Cloudflare Worker in a dry run. A live
Cloudflare deployment and cross-machine NAT/TURN performance remain unmeasured.
