# Spire Swarm

This sibling Mix project runs seeded solo board-game simulations through the
same `:spire` APIs on native BEAM and in the browser.

## Unified browser app

The Svelte app in `ui/` uses Vite, Tailwind CSS, and Chart.js. Open `/` or
`/control.html` to join room `main` with a browser-local Ed25519 key. Control
mode starts with zero compute workers and makes no Popcorn asset requests.
**Copy Worker Invite** shares the room and its public key pin. An invite
(`/?mode=worker&admin=…`) starts local compute automatically. Legacy
`/swarm.html` invites still work.

Use **Experiments** to launch combat, campaign, or Tactical self-play, even
while no workers are online. Open an experiment to see seed ranges, peer
attribution, summary metrics, and durable chunk results. Each completed chunk
has an **Inspect** control to replay an individual seed, including campaign
room decisions and the cards played turn by turn. The inspector starts one
Popcorn worker on demand, reuses it across seeds, and replaces it if the
VM exits. Traces stay in the open view. Combat and
campaign replays verify the chunk digest using terminal records from the other
seeds. Tactical replays load the pinned model and check the selected episode
against its content-addressed experience blob. A capped Tactical episode
only records the cap and decision count. The inference provider can affect
whether a Tactical replay matches.

**Workers** charts
aggregate and per-peer rates over the latest 60 one-second samples.
**Contribute** starts or stops local compute from the same shell.
**Settings** contains room selection, the relay URL, the ICE override, the
engine version, and key backup/import.

### Build and develop locally

Use Node.js 22.12+ and the Mix toolchain below. Run from `swarm/`.

```sh
npm ci --prefix ui
npm ci --prefix web
npm ci --prefix signaling
node web/build_deploy.mjs
node web/swarm_bench.mjs --skip-build --port 8787
```

Open the printed URL to test the assembled app with local WebRTC and
disk-backed storage. For hot reload, keep that server running and run
`npm run dev --prefix ui` in another terminal. Open the Vite URL. Its
same-origin proxy forwards signaling, storage, and cooked runtime requests
to port 8787. Rebuild after changing Elixir or the cooked runtime. Vite
handles edits to the app directly.

`node web/build_deploy.mjs` cooks Popcorn, generates the matching native
reference, and builds and assembles `dist/`. Use `--skip-build` to reuse
the cooked bundle and reference while rebuilding the UI. The deployed PWA
caches the shell and native reference. Compute assets load on demand.

## Toolchain

The Hex lock selects Popcorn **1.0.2** from the `~> 1.0` constraint. The matching
npm package is [@swmansion/popcorn 1.0.2](https://www.npmjs.com/package/@swmansion/popcorn/v/1.0.2).
The rollout benchmark and opt-in compute runtime import the JavaScript
emitted by the Hex cook task. Popcorn requires Elixir 1.19+ and an OTP 29 host for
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
A VM has a budget of 256 combats or 32 campaigns, including warmups.
Oversized chunks span VMs and keep their original digest. A failed call
reboots its slot before returning the error, and the swarm retries the chunk
once. The benchmark compares every digest and aggregate field after timing. Speedup is relative to the same runtime's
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
npm ci --prefix ui
npm ci --prefix web
npm ci --prefix signaling
node web/swarm_bench.mjs
```

Open the printed `/control.html` URL in Chrome or Chromium. Set up an
admin key and use its worker invite to join the compute tabs as described
in [Milestone D](#milestone-d-signed-mobile-control). Launch from the control page. The page runs 2,048
seeded combats as 32 chunks of 64. Each tab has two Popcorn workers and
replaces each VM after four chunks. The page shows reported and durable
progress, attribution, native BEAM parity, and aggregate throughput. Choose
a new room name for a fresh run with the same engine build.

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

### Deploy to Cloudflare and test on Mac and phone

Run these three steps from `swarm/` with the Mix dependencies installed.

1. Install the UI and browser runtime with `npm ci --prefix ui` and
   `npm ci --prefix web`, then build the deploy
   directory with `node web/build_deploy.mjs`. This cooks
   Popcorn in production mode, generates the matching native BEAM reference,
   and assembles `dist/`. Use `node web/build_deploy.mjs --skip-build` to
   package an existing matching build and reference.
2. Sign in with `npx wrangler login`.
3. Run `npx wrangler deploy --config signaling/wrangler.toml`. This deploys
   both the static pages and the SQLite-backed `SignalingRoom` Durable Object
   on the Worker’s HTTPS origin. The static assets use COOP `same-origin`
   and COEP `require-corp` so the Mac can start the Popcorn worker VMs.
   [Cloudflare Workers Static Assets](https://developers.cloudflare.com/workers/static-assets/)

Open the HTTPS URL printed by Wrangler **on the phone**. It opens the
control page, which joins `main` and saves its admin key in the browser.
Select **+ New Experiment** and launch before the Mac joins. Use **Copy Worker
Invite** and open the link **on the Mac**. The worker connects automatically
and picks up the queued experiment. Check the **Workers** view on the phone
for two live worker slots. Return to **Experiments** to pause and resume,
then check for 32/32 native BEAM parity on the Mac. Start another
experiment to try **Cancel**. To check the store-only view across devices,
enable the [optional R2 binding](#optional-cloudflare-r2) before deploying.

Both pages use the same-origin WebSocket relay by default on hosted HTTPS.
They accept `room`, `signaling`, and `admin` (public key) query parameters.
An empty **ICE override** selects automatic ICE. Hosted pages request TURN
from the signaling origin and fall back to Cloudflare STUN when TURN is
unavailable. Loopback defaults to direct ICE.

#### Enable automatic TURN

In the Cloudflare dashboard, create a TURN key under **Realtime → TURN
Server**. From `swarm/`, set the key ID and its TURN key secret, respectively,
at the Wrangler prompts. [Cloudflare TURN credential setup](https://developers.cloudflare.com/realtime/turn/generate-credentials/)

```sh
npx wrangler secret put TURN_KEY_ID --config signaling/wrangler.toml
npx wrangler secret put TURN_KEY_API_TOKEN --config signaling/wrangler.toml
npx wrangler deploy --config signaling/wrangler.toml
```

Reload both devices after enabling TURN. Each connection requests a new
one-hour credential. The Worker keeps the service secret server-side. The
credential endpoint has the same public CORS policy as the blob API, so
anyone who can reach it can request credentials. Apply access or rate
limits if exposing it beyond trusted testing. To supply your own ICE
configuration, open **Debug / Advanced → Edit connection settings** and enter
the JSON array before reconnecting.

The Worker handles discovery and point-to-point SDP/ICE signaling, using
hibernatable WebSockets to retain peer IDs. Manifests, lifecycle commands,
claims, results, and sync inventories travel on the WebRTC DataChannel.
The same signaling messages work with the local relay.
[Cloudflare WebSocket Hibernation example](https://developers.cloudflare.com/durable-objects/examples/websocket-hibernation-server/)

### Benchmark

```sh
node web/swarm_bench.mjs --headless
```

The benchmark uses two workers per tab and runs the identical manifest
with one tab and then two connected tabs. It warms the workers and waits
for the DataChannel handshake before timing. The launcher measures from
manifest publication until it has accepted every distinct chunk, including
VM replacements and result delivery. The current harness uses a separate control page to sign each launch. The
two-tab case replays a result from each tab and checks the retained
digest and summary on both. It verifies that both tabs contribute accepted chunks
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

The two-tab batch was **2.65× as fast** (+165.0%). Under the Milestone B
protocol, each tab discarded one altered-summary replay with zero digest
mismatches or duplicate corruption. The first tab became hidden during the paired run.
The headless harness disabled background timer throttling and renderer
backgrounding. These measurements cover one batch per configuration on a
single host. Wrangler bundled the Cloudflare Worker in a dry run. A live
Cloudflare deployment and cross-machine NAT/TURN performance remain unmeasured.

## Milestone C: Leaderless mesh and durable recovery

Each new tab establishes an ordered WebRTC DataChannel to every other tab
in the room. All tabs can schedule work and forward newly learned state.
A surviving tab can keep working after the publisher or signaling connection
drops. Connections that reopen repeat the inventory exchange.

- **Immutable data.** Each manifest fixes the workload, seed range, chunk
  layout, and engine fingerprint. A result fixes its manifest ID, chunk index,
  rollout digest, and aggregate summary. Identical results are idempotent.
  Conflicting digests or summaries for the same chunk are rejected. Peer
  attribution records where a result was observed first and can differ across
  tabs.
- **Replicated state.** The manifest map and per-manifest grow-only completion
  set join by union. Lifecycle messages carry an increasing revision for
  `active`, `paused`, or `canceled`. Milestone D accepts only signed updates
  above the current revision. Pausing or canceling stops
  scheduling new chunks while in-flight results can still be accepted.
- **Ephemeral state.** Connected peers and chunk leases are scheduling hints.
  Claims carry an absolute Unix-millisecond expiration and use a 15-second
  TTL. Roughly synchronized clocks reduce duplicate work. A surviving peer
  can claim an expired chunk, and either execution may complete it. Restored
  sessions start with no leases.
- **Anti-entropy.** The `sync` message carries known manifest IDs,
  lifecycle revisions and statuses, and a compact hexadecimal completion
  bitset per manifest. Bit zero of the first byte represents chunk zero.
  Each side sends unknown manifests, newer lifecycle messages, and missing
  chunks, followed by relevant live leases and a sync completion marker.
  The receiver applies the catch-up batch before scheduling from it.

The UI counts a chunk as reported when the tab accepts a result, and as
durable when remote HTTP storage acknowledges both the blob and its index entry.
Before joining the mesh or scheduling work, a tab restores cached metadata
from IndexedDB and checks any configured HTTP store. The browser cache is
scoped to the room and admin public key. It retains signed manifests, signed
lifecycle updates, and chunk summaries. Restored records pass integrity checks
and the same protocol validation as live records. When peers connect, they
receive missing records through the same inventory exchange.

Use **Settings → Clear local cache** to remove the browser's saved records for
the current room and key. The browser may refill the cache as it accepts new
records. Tactical trajectories and ONNX weights use the remote blob API.

The HTTP API exposes `PUT /blobs/<sha256>` and `GET /blobs/<sha256>`. The
SHA-256 address covers the stored bytes. Blobs support up to 16 MiB and
indexed protocol messages up to 16 KiB. For the heuristic workloads the
separate rollout digest covers deterministic native or WASM execution records. The per-room
`/rooms/<room>/index?admin=<public-key-hex>` lists the blob addresses of the
manifests, lifecycle updates, and completed chunks for that pin. Result and manifest index entries are
write-once. The local relay and interactive benchmark server use
`swarm/.swarm-store/` by default, or an absolute path supplied through
`SWARM_STORE_DIR`.

### Optional Cloudflare R2

Create an R2 bucket and add its binding to `signaling/wrangler.toml`.

```toml
[[r2_buckets]]
binding = "SWARM_BLOBS"
bucket_name = "your-spire-swarm-bucket"
```

Redeploy with the Cloudflare deploy command above. The browser derives the
HTTP storage origin from its signaling URL. The Worker uses conditional
writes for index entries and exposes storage to the static page via CORS.
Without the binding, the storage API returns HTTP 501. The control page
shows **Durable storage unavailable** for HTTP storage and skips remote writes.
IndexedDB provides recovery in the same browser profile, subject to its
storage retention. Treat the bundled endpoint as a trusted-room development
service and put authentication in front of it before exposing a writable
bucket to untrusted users.
[Cloudflare R2 Workers API](https://developers.cloudflare.com/r2/api/workers/workers-api-reference/)

### Resilience verification

Run from `swarm/`.

```sh
node web/resilience_test.mjs --headless
node --test signaling/local.test.mjs signaling/storage.test.mjs signaling/turn.test.mjs
MIX_OS_CONCURRENCY_LOCK=0 mix test
MIX_OS_CONCURRENCY_LOCK=0 mix format --check-formatted
node web/build_deploy.mjs
npx wrangler deploy --dry-run --config signaling/wrangler.toml
```

The Chrome suite builds the WASM assets and native reference from the same
source and checks every chunk digest and summary after each fault. The current
harness publishes through a separate admin control page. It uses
a temporary disk store for the durability scenario and peer sync alone for
the first two scenarios. Use `--skip-build` to reuse both generated assets
and their matching native reference.

Measured on December 4, 2026 on a single Apple M4 Pro host with Chrome
158.0.8127.108. Every comparison covered all 32 chunk digests and summaries.

| Fault | Observed recovery | Exact native BEAM parity |
| --- | --- | --- |
| Originator closed mid-run | Closed at 4 reported chunks. The two survivors completed the run and reclaimed both orphaned leases. | 32/32 on both survivors |
| Late join, reconnect, and duplicate execution | The late tab synced with 3 chunks. An RTC link reopened and resynchronized, then a replacement tab joined while paused and synced 8 chunks. Two peers executed chunk 1 and converged after its replay. | 32/32 on all three peers |
| All tabs closed mid-run | A fresh tab recovered 4 chunks from disk, executed exactly the other 28, and durably stored all 32. | 32/32 on the fresh tab |

The ExUnit suite passed all 10 tests, and the two signaling and storage
tests passed. Wrangler bundled the Worker in a dry run without an R2
binding. The durability run used the local disk store. Live R2 and
cross-machine ICE were outside this run.


## Milestone D: Signed mobile control

Run `node web/swarm_bench.mjs` from `swarm/` to host the worker and mobile
pages with local signaling and durable storage. On a phone, open
`/control.html` over HTTPS. Use the browser's install or Add to Home Screen
action for standalone display. Loopback HTTP also works on the development
machine. The service worker caches the control shell. When every compute
peer disconnects, the control page marks the view **Stale / store-only**.
It restores browser-cached records on reopen and checks remote storage
when its HTTP endpoint is reachable.

1. Open `control.html` to connect to `main`. The control page creates or
   loads the Ed25519 admin key saved for that signaling origin and room.
   Use `?room=NAME` or **Settings → Reconnect with settings** for an isolated
   room. Settings also has the relay and ICE settings, public key,
   engine version, and backup or import controls. Keep the private backup
   secure when moving admin duties to another device.
2. Select **Copy Worker Invite** and share it with compute operators.
   It carries the room and public pin, plus a relay override if needed.
   The worker joins on load with the pin from its invite or a pin cached
   locally for that room. A fresh worker browser needs the invite. An
   observer can open `control.html` with the same room and pin. Workers can
   remain disconnected while you launch.
3. Use **Experiments** to launch and monitor shared runs. The deployed
   native reference provides the engine version while workers are absent.
   If connected workers advertise a different version, the next launch can
   use it. A queued experiment reaches later workers over WebRTC, including
   after the control page reopens and restores it from the browser cache.
   The default launch uses 32 chunks of 64 combat rollouts starting at seed
   101. Reported progress counts distinct accepted results. Durable progress
   counts indexed results with verified blob hashes. The **Workers** view
   lists responsive slots by runtime and shows each slot’s latest measured
   chunk rate. The aggregate sums the fresh rates.
4. Use **Pause**, **Resume**, or **Cancel** on the selected experiment. A
   verified pause or cancel stops new claims. In-flight chunks can complete
   and be stored. Use a single active signing device per room so it issues one
   command per revision. A canceled experiment requires a new launch to
   run again.
5. Open an experiment's detail view to copy a Markdown summary or download
   JSON with the signed manifest, lifecycle, metrics, attribution, and chunk
   summaries ordered by chunk index.

### Authority and trust

- Protocol version 3 signs manifests and lifecycle commands with Ed25519.
  Both runtimes sign the UTF-8 JSON object with lexically sorted keys and
  no insignificant whitespace, excluding only the signature field. Signed
  fields include the room, message type and protocol version. Lifecycle
  commands bind the manifest ID, status and positive revision. Public keys
  and signatures use lowercase hexadecimal encodings.
- Peers pin the public key from a trusted invite or local configuration.
  They apply the same verification to live messages, sync, and stored
  commands. Stale or equal revisions cannot replace the current lifecycle.
  A fresh peer learns the highest valid revision available from its sources.
  If you lose the private key, existing peers can keep executing the last
  valid command and observers can read progress. Use a new room for a new authority.
- The durability index is scoped to the room and public key, and the local
  relay and Cloudflare Worker verify admin signatures before indexing
  commands. This format starts a fresh namespace for signed rooms. Version 2
  peers and unsigned runs require a fresh signed launch.
- The pin authorizes admin changes. Room discovery, scheduling hints,
  throughput, and worker results remain part of the trusted-worker model.
  A relay or store can delay or withhold messages. Share the pin over a
  trusted channel and control access to writable production storage.

### Verification

```sh
node web/control_test.mjs --headless
node web/resilience_test.mjs --headless
node web/swarm_bench.mjs --headless
node --test signaling/local.test.mjs signaling/storage.test.mjs signaling/turn.test.mjs
MIX_OS_CONCURRENCY_LOCK=0 mix test
MIX_OS_CONCURRENCY_LOCK=0 mix format --check-formatted
node web/build_deploy.mjs
npx wrangler deploy --dry-run --config signaling/wrangler.toml
```

The control harness uses a narrow touch viewport, two Chrome compute tabs
with two Popcorn slots each, actual WebRTC DataChannels, a temporary disk
store, and a native BEAM reference. It tests worker-originated unsigned and
wrong-key commands, a legitimate stale signed replay, signed launch with
zero workers, automatic pickup over WebRTC when workers join, pause/resume,
cancel, and restoration in a fresh store-only observer. It also checks
automatic admin key recovery, default-room startup, and worker invite
copying. With the HTTP store disabled, it closes all swarm tabs and verifies
that the reopened tab restores the signed run and shares its results with an
empty browser context. It checks the copied Markdown and downloaded JSON
against the exact chunk summaries, then verifies that Settings clears the
local cache. The harness checks every reference
chunk digest and aggregate field against native BEAM and checks the control
PWA for zero compute worker boots. Use `--skip-build` to reuse the cooked
bundle and reference from the same build.

On December 4, 2026, headless Chrome 158.0.8127.108 rejected six unauthorized
commands at each receiving peer. The 390 × 844 control page queued a signed
run with zero workers. Both compute tabs picked up the manifest over
WebRTC. The phone paused with 2 chunks reported and resumed to 32/32 exact
matches on both compute tabs and the phone. A second experiment stopped
issuing claims after cancel. A fresh observer recovered 6 durable chunks
in store-only mode and imported the admin key backup. The control page booted zero compute
workers. The test deliberately paces chunks for the mid-run assertions, so
the throughput sample is a presence check.

All three resilience scenarios still matched 32/32. The signed-launch
benchmark matched 32/32 with either one or two compute tabs and recorded
115.82 and 318.40 sims/s respectively. The ExUnit suite passed 13 tests,
including verification in both directions between OTP and Node Web Crypto.
All six Node tests passed, including mocked TURN issuance and fallback.
Wrangler 4.171.0 bundled the
Worker and the static assets in a dry run. Local Wrangler served the root
redirect and WASM with the isolation headers, upgraded the signaling
WebSocket, and routed the optional storage endpoints. Physical phone
installation, live Cloudflare/R2, and cross-machine NAT/TURN remain
unverified.

## Milestone E · Tactical ONNX in browser workers

From `swarm/`, install the pinned ONNX Runtime Web package and run the
benchmark. The local Tactical v4 checkpoint and its experiment artifact
must be available in `ml/artifacts/`.

```sh
npm ci --prefix web
node web/model_bench.mjs --headless
```

The driver exports checkpoint
`1e4aa395334a59245cd79e8def280999f6359a6144a6446faa8fbce7d6a15d6e`
with CPU EXLA, verifies the bundle's content digest, cooks Popcorn, measures
the same seeded combats on CPU EXLA, and serves all browser assets locally.
It writes the per-combat measurements and parity errors to
`web/model-report.json`. Use `--wasm-only` to run just the browser WASM
provider, or `--bundle DIR` to reuse an exported bundle. Use `--skip-cook`
with an up-to-date `web/out/`.

The browser runs ONNX Runtime Web in a module worker. That worker owns a
Popcorn VM whose BEAM code runs in a nested Web Worker. The worker can use
WebGPU or fall back to WASM when the adapter or WebGPU inference fails.
Popcorn computes public observations, consequence previews and public-choice
enemy-turn previews, and runs the same seeded PUCT search as native Elixir.
Both Mix projects compile the pure-Elixir feature and search sources in
`ml/portable/`. The browser packs float32 and int32 tensors into
little-endian byte buffers and sends them across the Popcorn bridge as base64.
ONNX returns masked logits and two combat values. The JS worker normalizes
the legal logits before returning policy and value to the search. The
Popcorn build uses the zero-dependency `:spire` package and the shared
Elixir sources. [ONNX ScatterND operator](https://onnx.ai/onnx/operators/onnx__ScatterND.html)
[ONNX Runtime Web](https://onnxruntime.ai/docs/get-started/with-javascript/web.html)

Single-combat search evaluates leaves sequentially. Batched search groups the
next requested leaf from each active combat. Each combat owns its tree and RNG,
and completed combats leave the batch. The benchmark checks each character's
frame and one mixed batch both directly in ONNX and through Popcorn. ExUnit
also compares all tensor bytes against the exported CPU EXLA inputs.

The timing workload is one seeded Act I combat per character, each run with
0, 4, and 8 simulations. It uses the checkpoint's search configuration
(depth 32, root preview weight 0.75, lethal proofs, and rollout weight 0.3)
and a 120-decision limit. The native run warms each replay to cache EXLA
compilation. The browser warms fixture inference and the Popcorn bridge,
then boots a fresh one-scheduler Popcorn VM for each timed combat. Boot and
asset loading are excluded. Browser WASM inference uses one thread.

### Measured on Apple Silicon

Headless Chrome 158.0.8127.108, Apple Metal 3 adapter, ONNX Runtime Web
1.24.3, Popcorn 1.0.2, Elixir 1.20.5, OTP 29, and CPU EXLA 1.0.0.
Bundle SHA-256
`3f8552aa2ff32f4fc59814e93c815ee2593210a4a99edfa0bfcc215c2d6883cc`.

| Browser provider | Max policy error through Popcorn | Max value error through Popcorn | Serial replays matching CPU EXLA |
| --- | ---: | ---: | ---: |
| WASM | 2.38e-7 | 5.96e-8 | 12/12 |
| WebGPU | 2.43e-7 | 1.19e-7 | 11/12 |

The four matchups were Ironclad vs. Cultist, Silent vs. 2 Louse,
Defect vs. Easy Small Slimes, and Watcher vs. Jaw Worm (Easy), all at seed 101.
All four combats won at each budget on all three runtimes. The table is
elapsed wall time summed over the four serial combats, in milliseconds.
Rules includes observations, previews, steps, and search rollouts. Encoding
includes Elixir preparation, tensor packing, and JS tensor handling. The
bridge column measures callback time after subtracting JS encoding and
inference. Search and runner is the remaining time after subtracting the
other phases, including tree bookkeeping, belief sampling, and result
accounting.

| Runtime | Sims | Wall | Rules | Encoding | Bridge | Inference | Search and runner |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| CPU EXLA | 0 | 348 | 65 | 143 | 0 | 137 | 3 |
| CPU EXLA | 4 | 1,249 | 496 | 361 | 0 | 379 | 13 |
| CPU EXLA | 8 | 2,153 | 805 | 643 | 0 | 678 | 26 |
| Browser WASM | 0 | 1,237 | 311 | 515 | 356 | 27 | 29 |
| Browser WASM | 4 | 4,801 | 2,240 | 1,422 | 1,020 | 69 | 50 |
| Browser WASM | 8 | 7,880 | 3,498 | 2,414 | 1,784 | 118 | 65 |
| Browser WebGPU | 0 | 1,843 | 309 | 520 | 362 | 628 | 24 |
| Browser WebGPU | 4 | 6,205 | 2,250 | 1,431 | 1,033 | 1,440 | 51 |
| Browser WebGPU | 8 | 10,301 | 3,491 | 2,411 | 1,798 | 2,535 | 66 |

Median inference time from 20 warmed repetitions, in milliseconds. The last
two columns evaluate the same four fixture frames.

| Runtime | One Ironclad frame | Four individual calls | One batch of four |
| --- | ---: | ---: | ---: |
| CPU EXLA | 1.85 | 6.30 | 2.48 |
| Browser WASM | 0.33 | 0.80 | 0.56 |
| Browser WebGPU | 5.59 | 20.76 | 7.28 |

At eight simulations, grouping active browser leaves cut inference calls from
386 to 171. End-to-end time fell from 7.88 to 7.30 seconds on WASM and from
10.30 to 8.38 seconds on WebGPU. All batched replays matched their serial
combat digests in the reported run. The eight-simulation Silent combat
produced two terminal digests across WebGPU runs, with the same win,
HP, and decision count.
Encoding and the bridge accounted for 4.20 seconds of the eight-simulation
serial WASM run, with 3.50 seconds in rules and 0.12 seconds in ONNX.

## Milestone F · Hybrid Tactical self-play

A signed Tactical self-play manifest pins a model revision, seed range, chunk
size, and PUCT simulation budget. Each ONNX worker verifies the SHA-256 of
the revision descriptor, ONNX graph, and schema before inference. Workers use
ONNX Runtime Web's WASM provider by default. A worker invite can add
`provider=webgpu` to request WebGPU with WASM fallback. Milestone E observed
differences in replay digests between providers, so mixed-provider workers can
disagree when they repeat the same chunk.

Workers run seeded Ironclad starter-deck combats against three Act I matchups
in Popcorn. Each result carries a SHA-256 address for the public mechanics
frames in legal-action order, the corresponding root visit distributions, and
a terminal `[win, hp_fraction]` label per combat. Truncated combats count toward
completion and contribute no training rows. Workers upload the experience blob
before gossiping the result on WebRTC. The durable index records one result per
manifest and chunk index. The native learner needs the local disk-backed
signaling store or a Cloudflare deployment with an R2 binding.

From `ml/`, publish the initial model to the same store used by the workers.
The final component of the printed bundle path is the model revision.

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.export \
  --checkpoint CHECKPOINT_SHA256 --out artifacts/models --store STORE
```

Launch **Tactical Self-Play** with that revision in the advanced ONNX override.
Once the manifest has all chunks durably indexed, run the learner from `ml/`.

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.swarm_learn \
  --store STORE --room ROOM --admin ROOM_PUBLIC_KEY \
  --manifest-id MANIFEST_ID --checkpoint CHECKPOINT_SHA256
```

`STORE` accepts the signaling HTTP(S) origin or the path to its local store
directory. The learner verifies the signature, completion index, content
digests, and seed coverage. It fits terminal frames with CPU EXLA using the
checkpoint's schema, weights, and Adam state. The final JSON line contains
`checkpoint_sha256` and `model_revision` for the next signed manifest. The
default epoch count comes from the parent Tactical experiment and can be
overridden with `--epochs`. Checkpoints and exported bundles default to
`ml/artifacts/` and `ml/artifacts/models/`.

### Closed-loop verification

From `swarm/`, with Chrome, the pinned npm dependencies, and the Tactical v4
checkpoint and experiment artifacts available under `ml/artifacts/`:

```sh
npm ci --prefix ui
npm ci --prefix web
npm ci --prefix signaling
node web/hybrid_learn_test.mjs --headless
```

The driver uses two compute tabs, the control page, local WebRTC signaling,
and the disk-backed store over HTTP. It starts both rounds with signed
manifests, checks that both compute peers contribute, and verifies all
trajectory digests and seed ranges. It trains for one epoch per round and
checks each updated export against native CPU EXLA predictions. It uses
temporary directories for the store and the new checkpoints. Use
`--checkpoint SHA256` and `--root DIR` to select a different Tactical checkpoint.

### Verified results

Headless Chrome 158.0.8127.108 used ONNX Runtime Web 1.24.3 with the WASM
provider. Both peers contributed in each round. Round 2 loaded the model
published by Round 1, and both rounds completed and published a new checkpoint.

| Round | Seeds | Verified chunks | Training decisions | Input → output model revision prefixes | Max ONNX policy error | Max ONNX value error |
| --- | --- | ---: | ---: | --- | ---: | ---: |
| 1 | 101–104 | 4/4 | 109 | `3f8552aa` → `ec5907ad` | 2.28e-7 | 1.19e-7 |
| 2 | 201–204 | 4/4 | 76 | `ec5907ad` → `db588250` | 5.96e-8 | 1.19e-7 |

The focused CPU EXLA test verified that training used the parent's parameters
and schema and advanced its Adam step counter. The ML and swarm suites passed
66 and 17 tests respectively. The simulator suite passed 1,654 tests. A
64-rollout Campaign chunk spanning two replacement boots matched the native
digest and all aggregate fields. The seven Node tests, headless control and
resilience tests, signed-launch benchmark, and Wrangler dry-run also passed.
The hybrid test used loopback WebRTC and the disk-backed store. Live
Cloudflare/R2 and cross-machine runs remain unverified.

## Browser Tactical self-play

The default Tactical experiment runs three rounds of 32 combats, with four
search simulations per decision. Choose the bundled Tactical v4 weights or a
fresh initialization seeded by the start seed. Each subsequent round uses the
next contiguous seed range. The advanced ONNX revision override launches the
rollout mode used by the hybrid learner.

Keep a browser with the room's admin key connected through training. It gathers
verified trajectories over WebRTC and trains for three epochs in a Web Worker
on terminal decisions from the most recent three rounds. Each published model
revision addresses 80,504 bytes containing the Float32 weights, Adam moments,
and step count. Compute peers fetch and verify each revision over WebRTC and
cache it in IndexedDB. Signed training reports populate the round cards and
the Training loss metric under **Progress Across Runs**.

Browser learning uses the static application assets and WebRTC signaling.
Trajectory and model transfers use the peer channels. To skip optional HTTP
storage probes for the room, open the app with `storage=off` in the URL before
sharing the worker invite.

From `swarm/`, verify two full browser learning rounds with isolated Chromium
storage contexts and a loopback signaling relay.

```sh
node web/browser_learn_test.mjs --headless
node web/browser_learn_test.mjs --headless --fresh
```
