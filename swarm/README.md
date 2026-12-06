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

Use **Experiments** to launch heuristic combat and campaigns, Tactical
Self-Play, or Full-Run Self-Play, even while no workers are online. Open an
experiment to see seed ranges, peer attribution, summary metrics, and
durable chunk results. Each completed chunk
has an **Inspect** control to replay an individual seed, including campaign
room decisions and the cards played turn by turn. The inspector starts one
Popcorn worker on demand, reuses it across seeds, and replaces it if the
VM exits. Traces stay in the open view. Combat and
campaign benchmark replays verify the chunk digest using terminal records
from the other seeds. Learned experiments replay recorded public actions
and check the outcome summary. The separate model audit loads the pinned
revision and verifies the full experience record.

**Workers** charts
aggregate and per-peer rates over the latest 60 one-second samples.
**Contribute** starts or stops local compute from the same shell.
**Settings** contains room selection, the relay URL, the ICE override, the
engine version, and key backup/import.

### Build and develop locally

Use Node.js 22.12+ and the Mix toolchain below. Run from `swarm/`.

```sh
npm ci --prefix ui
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

Each tab uses the engine version in `/swarm-reference.json`. The version
covers simulator rules, portable encoding and search, replay traces, and
browser learning code and schemas. UI and signaling updates keep the same
version. Both control and compute peers advertise it in `hello` and close
connections with a different version before exchanging inventories. The
app prompts you to reload the mismatched tab.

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

1. Install the UI dependencies with `npm ci --prefix ui`, then build the
   deploy directory with `node web/build_deploy.mjs`. This cooks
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
  Claims carry a relative TTL of up to 15 seconds. Each receiver computes
  the expiration using its local clock. Sync sends the remaining TTL. A surviving peer
  can claim an expired chunk, and either execution may complete it. Restored
  sessions start with no leases.
- **Anti-entropy.** The `sync` message carries known manifest IDs,
  lifecycle revisions and statuses, training report presence, and a compact hexadecimal completion
  bitset per manifest. Bit zero of the first byte represents chunk zero.
  Each side sends unknown manifests, newer lifecycle messages, and missing
  chunks and training reports, followed by relevant live leases and a sync
  completion marker. The receiver persists accepted records in one IndexedDB
  transaction before scheduling from the catch-up batch.

The UI counts a chunk as reported when the tab accepts a result, and as
durable when remote HTTP storage acknowledges both the blob and its index entry.
Before joining the mesh or scheduling work, a tab restores cached metadata
from IndexedDB and checks any configured HTTP store. The browser cache scopes
both metadata and experience blobs to the room, admin public key, and engine
version. IndexedDB v3 clears the legacy stores on upgrade. On startup, the
tab prunes older engine versions for the current room and key before
restoring signed manifests, lifecycle updates, training reports, and chunk
summaries. Restored records pass integrity checks and the same protocol
validation as live records. When compatible peers connect, they exchange
missing records.

Use **Settings → Clear local cache** to discard local experiments and learned
models from memory and delete the browser's saved records for the current
room, key, and engine. Compatible records received later from peers or the
HTTP store can refill the cache. Tactical trajectories and learned weights
use peer transfers and the browser cache. Accepted training reports age out
experience beyond the Tactical replay window. The cache retains the latest
three rounds of model revisions per series, inputs needed by unfinished runs,
and signed analytics rollups. Older rounds can still appear in comparisons
after their Run Inspector artifacts have expired.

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
node --test signaling/*.test.mjs web/*.test.mjs ui/src/*.test.js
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
   A queued experiment reaches compatible workers over WebRTC, including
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
against the exact chunk summaries. It exercises the IndexedDB v3 upgrade,
startup pruning, and clearing a learned run from memory and both stores.
The harness checks every reference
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

## Browser Tactical self-play

The default Tactical experiment runs three rounds of 32 combats, with four
search simulations per decision. A new room starts from random Float32 weights
initialized deterministically from the start seed. Once the room has signed
training reports, the launch form defaults to continuing from the latest
revision and offers specific earlier revisions and fresh initialization.
Continuing keeps the selected revision's Adam state. Each subsequent round
uses the next contiguous seed range. Browser experiments are scoped to the
engine version that created them.

Keep a browser with the room's admin key connected through training. It gathers
verified trajectories over WebRTC and trains for three epochs in a Web Worker
on terminal decisions from the most recent three rounds. A default Tactical
revision takes 103,948 bytes in STW2, including the model dimensions, Float32
weights, both Adam moments, and step count. Compute peers fetch and verify each revision over WebRTC and
cache it in IndexedDB. The latest learned revision is also replicated to
connected peers after the final round. Signed training reports populate the
round cards and the Training loss metric under **Progress Across Runs**.

The app ships the browser engine and its mechanics schema. Fresh weights are
generated locally, and learned models and trajectories travel through peer
channels. The native EXLA weights and parity fixtures live in
`test/fixtures/tactical_exla/` for Node verification. To skip optional HTTP
storage probes for the room, open the app with `storage=off` in the URL before
sharing the worker invite.

From `swarm/`, verify two full browser learning rounds with isolated Chromium
storage contexts and a loopback signaling relay.

```sh
node web/browser_learn_test.mjs --headless
node --test web/tactical_trainer.test.mjs
```

## Browser full-run co-training

In **New Experiment**, select **Full-Run Self-Play**. The default runs three
rounds of eight Ironclad campaigns with four Tactical simulations per
decision. Each seed deals the printed Act I–III boards. A campaign ends on
victory, defeat, or a decision cap. Fresh weights are seeded locally.
Continuing from a learned campaign revision preserves both models and Adam
states.

The signing browser gathers experience over WebRTC. Its training worker
uses the current round for Strategic PPO-Clip and undiscounted GAE
(`γ = 1`, `λ = 0.95`), and up to three rounds of completed combat
trajectories for Tactical training. It publishes a signed report and
automatically launches the next round with the new revision. IndexedDB
caches the revisions and compressed experience. The campaign worker resumes
bounded decision slices in fresh WASM instances using private local
checkpoints. The experiment cards and
**Progress Across Runs** show gameplay and both losses. Use a result's
**Inspect** control to verify a seed with the exact revision that played it.

Verify the peer-only flow from `swarm/`.

```sh
node web/campaign_learn_test.mjs --headless
node --test web/strategic_trainer.test.mjs
```

The December 4, 2026 headless check used two isolated Chrome storage
contexts, two runs per round, four simulations per decision, and fresh
weights. Both peers completed both rounds and verified the signed manifests,
reports, and revision hashes. Round 2 used 49 current-round Strategic
decisions and 457 Tactical decisions across the two available replay rounds.
The learned revision occupied 163,320 bytes, including both Adam states.
The peer verified a Round 2 seed in the Run Inspector. The harness observed
zero HTTP storage and static-weight requests.

All four Chrome seeds ended in Act I. The native EXLA fixture separately
covers decisions from all three printed boards, and the Swarm tests check
resumed execution against an uninterrupted replay.

## Milestone G1: Browser experiment series

A learned series fixes Ascension (0–13), model width (even, 8–128),
attention heads (1–8 and a divisor of width), board layers (1–4), and Adam
learning rate (0.00001–0.1). Full-Run Self-Play applies the same settings to
both models. Continuing from a learned revision uses the architecture in
its checkpoint and carries forward the Adam state. The launch dialog uses
Ascension 0, width 16, two heads, one layer, and a learning rate of 0.003 for
fresh experiments.

The admin signs a training report when a round has learned from its
completed chunks. It then publishes a held-out evaluation manifest for
that round using the newly trained revision and queues the next training
round if requested. Each evaluation in a series uses the same held-out
seed range, disjoint from every training round. The defaults are 16
Tactical combats or eight full campaigns, starting at seed 1,000,000.
Evaluation uses the highest-visit Tactical action with root noise disabled
and greedy Strategic actions. Evaluation results appear in their own
inspectable experiment rows. The signed manifest creation and report
completion times replicate with the series. Result digests still cover
deterministic outcomes and experience.

Each compute peer schedules the runnable series with the fewest local
slots in use, rotating through ties. A ready evaluation takes priority
within its series. A manifest becomes runnable when it is active, has an
available chunk, and has loaded any required model bytes. Heuristic manifests
can also specify Ascension. The fixed Tactical encounters use the
simulator's encounter rules at the selected level. Their current lineups
have no Ascension variants. Full runs also exercise Ascension rules for
run setup and progression.

## Milestone G2: Empirical comparison lab

Use **+ New Experiment** to set Ascension for either a self-play workload or a
heuristic benchmark. For self-play, set the model dimensions, learning rate,
optional label, and held-out seed range. Continuing from a learned revision
locks its width, depth, and heads. Set **Eval runs** to 0 to skip evaluation.
The launch form checks the eval seeds against the full training seed range.

**Progress Across Runs** and **Experiment Comparison** share the workload and
Ascension filters. Ascension defaults to the newest launch for that workload.
For learned series, each line represents one series. **Cumulative Runs** counts
accepted training runs through each round. **Elapsed Time** measures wall-clock
time from the Round 1 manifest to each signed training report. **Held-out Eval**
becomes the default source when a completed evaluation is available at the
selected Ascension. It plots completed seed sets. **Training Self-Play** shows
training gameplay and loss metrics.

The comparison panel includes one row per series. Its evaluation metrics use
the latest trained round and show a dash while that evaluation is pending or
disabled. Select a series to open its latest round. **Copy Markdown** and
**Export JSON** include the selected workload, Ascension, and all filtered rows.

Run the verification suites from `swarm/`.

```sh
node --test signaling/*.test.mjs web/*.test.mjs ui/src/*.test.js
node web/build_deploy.mjs
node web/control_test.mjs --headless --skip-build
node web/resilience_test.mjs --headless --skip-build
node web/mesh_endurance_test.mjs --headless
node web/compute_endurance_test.mjs --headless --skip-build
node web/browser_learn_test.mjs --headless --skip-build
node web/campaign_learn_test.mjs --headless --skip-build
```

## Milestone H1: Campaign characters and round analytics

Full-Run Self-Play defaults to **All (4 characters)**. Seeds cycle through
Ironclad, Silent, Defect, and Watcher in that order using the seed modulo
four. Choose a specific character to use that starter deck and starting
HP for every seed. Training rounds, held-out evaluations, and both Run
Inspector replay modes use the signed manifest's character setting.

Campaign episodes carry analytics alongside the recorded decisions. Each
signed training report pins an `analytics_revision`, the SHA-256 of a
sorted-key JSON rollup for that round's self-play episodes, including capped
runs. The rollup records runs, wins, floors cleared, card offers, picks and
smiths, relic acquisitions, campfire and shop actions, elite encounters,
and the encounters that ended runs. Card outcome totals are weighted by
the number of times the card was picked or bought in each run. Evaluation
episodes and older Tactical replay rounds stay outside the rollup.

Tier-1 result summaries keep their existing shape. The rollup is stored
as a content-addressed blob in IndexedDB and peers can request it over
WebRTC via `session.loadAnalytics(digest)`.

## Milestone H2: Campaign Trends

Open **Trends** on the control peer to inspect Full-Run Self-Play training
rounds. Select one Ascension, all series or a single series, and all
characters or a single character. The view fetches the matching signed
reports' analytics blobs on demand over WebRTC and caches the decoded data
for the browser session. It needs only those rollups and the ordinary
replicated summaries, and starts zero WASM workers.

**Decision & Pathing Mix** covers runs, wins, floors, campfires, elites,
and shop activity. Sort the **Cards** table by any column and set
**Min offers** to focus on cards with enough observations. **Early → Late Δ**
shows the change in offer-weighted pick rate in percentage points. Rounds
that offered the card are ordered by launch time and split at the midpoint,
with an odd round assigned to the early half. At least two offering rounds
are needed for a delta. **Top Run-Enders** uses actual losses for its
denominator, including losses outside encounters and excluding capped runs. **Copy Markdown**
and **Export JSON** capture the selected filters and loaded table rows.

## Board-once browser model

Both models use pre-RMSNorm board attention and a separate value head. The
standalone CPU EXLA parity fixtures use width 16 for Tactical and width 12
for Strategic, with two heads and one board block each.

STW2 stores seven little-endian uint32 fields in order: magic, flags, width,
heads, layers, vocabulary size, and Adam step. Its Float32 weights and two
Adam moments follow in `schema.weights` order. SWC2 stores its magic and
Strategic STW2 byte length, then the Strategic and Tactical STW2 buffers.

The WASM bridge sends one Base64-encoded binary. Source, target, and route
joins appear as four-word sparse records, and mechanics tokens carry only
their live ordered-path positions. The browser restores the zero tail and
runs the Float32 network. Tactical Experience v2 and campaign Experience v3
store the board and actor slots once per decision. They share one dictionary
of token groups per episode.

### Benchmarks

From `swarm/`, run `node web/model_bench.mjs --headless`. Use `--skip-build`
to reuse the cooked assets. The command writes `web/board-once-report.json`.
These runs used Chrome 158.0.8127.108 and Popcorn 1.0.2. The combat
workload uses the Milestone E seed and encounter for each of the four
characters, with eight simulations per decision and rollout weight 0.3.

| Four combats | Milestone E (ms) | Board-once (ms) |
| --- | ---: | ---: |
| Encoding | 2,414.178 | 359.897 |
| Callback including JS decoding and inference | 1,919.420 | 508.352 |
| Bridge excluding JS decoding and inference | 1,783.575 | 354.087 |
| Encoding plus bridge | 4,197.753 | 713.984 |
| Rules and previews | 3,498.380 | 2,985.395 |
| Inference | 118.150 | 143.085 |
| Total elapsed | 7,879.693 | 3,901.803 |
| Model calls | 386 | 359 |
| Decisions | 85 | 78 |

The Milestone E component sum rounds to 7.82 s. Its measured wall time
also includes search and runner overhead. Both models won all four combats.
Packing plus bridge was 5.88× faster in the original board-once run. A
20,532-byte payload crossed the bridge exactly in all 20 trials per
transport. Base64 averaged 1.626 ms and
raw binary averaged 1.814 ms, so the worker uses Base64.

#### Transition previews

Consequence previews use the engine state at the decision boundary. Tactical
pass-loss checks reuse that transition, and descendant lethal checks compute
only the consequences they score.

| Metric (ms) | Original board-once | Baseline rerun | Transition previews |
| --- | ---: | ---: | ---: |
| Rules and previews | 2,985.395 | 2,908.118 | 1,994.504 |
| Encoding | 359.897 | 348.646 | 392.875 |
| Bridge excluding JS decoding and inference | 354.087 | 352.741 | 390.119 |
| Inference | 143.085 | 141.715 | 156.110 |
| Four-combat wall time | 3,901.803 | 3,808.862 | 2,995.682 |
| Mean campaign per worker slot | 12,445.864 | 12,524.499 | 8,634.112 |

The four combat checkpoint digests, outcomes, HP, and decision counts
matched the original board-once report. The baseline rerun also recorded the
SHA-256 of each uncompressed campaign episode. All four hashes and summaries
matched after the optimization, and replay verified each Experience record.

| Four-combat rules breakdown | Time (ms) |
| --- | ---: |
| Observation | 569.647 |
| Consequence previews and action reference translation | 148.361 |
| Pass-loss and public-choice probes | 228.271 |
| Random rollouts | 861.595 |
| Lethal proofs | 102.465 |
| Steps outside rollouts and lethal proofs | 84.165 |

The profile attributes nested work to its enclosing category. Rules time
improved 1.50× against the original board-once report. The measurements
fell short of the 2× rules speedup, 2.2 s combat wall time, and 8 s
campaign mean targets. Random rollouts and observations accounted for
72% of the remaining rules time.

Campaign timings use four Tactical simulations per decision and include
VM boots and private checkpoint round-trips at 32-decision boundaries.

| Campaign seed | Original time (s) | Transition previews (s) | Gzip episode bytes | Replay |
| --- | ---: | ---: | ---: | --- |
| 101 | 17.049 | 11.817 | 127,371 | Exact |
| 102 | 14.396 | 10.471 | 119,632 | Exact |
| 103 | 7.173 | 4.778 | 67,607 | Exact |
| 104 | 11.165 | 7.470 | 101,062 | Exact |

Tactical STW2 occupies 103,948 bytes and SWC2 occupies 187,864 bytes.
For the same four seeded Tactical trajectories and 161 decisions, encoding
with Experience v1 at revision `5ffd0612` produced 764,961 gzip bytes.
Experience v2 produced 44,145 gzip bytes, a 17.33× reduction. The uncompressed
Tactical chunk fell from 17,104,832 to 1,441,020 bytes. On four paired
native campaign trajectories with 531 decisions, the same comparison
reduced gzip output from 4,139,658 to 305,945 bytes, a 13.53× reduction.
Both encoders saw the same public frames and choices on seeds 101–104.
Campaign episodes use gzip on the wire.

#### Neural-only Tactical MCTS

The benchmark used Chrome 158.0.8127.108, Popcorn 1.0.2, the same Tactical
checkpoint and combat seeds, and the same freshly initialized campaign model.
The baseline is the transition-preview report at revision `0ed83462`. The
neural-only timing below was measured with native training idle. A concurrent native run yielded
2,285.969 ms for the four combats and 3,158.490 ms per campaign slot with the
same decisions and episode digests.

| Four-combat metric | Before (ms) | Neural-only (ms) |
| --- | ---: | ---: |
| Rules total | 1,994.504 | 1,118.280 |
| Observation | 569.647 | 628.697 |
| Consequence previews and action reference translation | 148.361 | 154.603 |
| Pass-loss and public-choice probes | 228.271 | 237.477 |
| Random rollouts | 861.595 | — |
| Lethal proofs | 102.465 | — |
| Simulator steps outside those procedures | 84.165 | 97.503 |
| Encoding | 392.875 | 408.794 |
| Callback including JS decoding and inference | 558.799 | 570.618 |
| JS input decoding | 12.570 | 12.440 |
| Bridge excluding JS decoding and inference | 390.119 | 392.058 |
| Encoding plus bridge | 782.994 | 800.852 |
| Inference | 156.110 | 166.120 |
| Total wall time | 2,995.682 | 2,146.958 |

All four combats were wins in both runs, with 78 decisions and 359 model calls
before, and 79 decisions and 384 model calls after. Rules time fell 43.9%.
Four-combat wall time fell 28.3% and was 3.67× faster than the 7.880 s Milestone
E baseline.

| Campaign seed | Before (ms) | Neural-only (ms) | Decisions before / after | Playback and model audit |
| --- | ---: | ---: | ---: | --- |
| 101 | 11,816.555 | 2,664.120 | 185 / 66 | Exact |
| 102 | 10,471.240 | 3,207.600 | 201 / 97 | Exact |
| 103 | 4,778.310 | 3,211.745 | 128 / 95 | Exact |
| 104 | 7,470.345 | 2,705.350 | 189 / 84 | Exact |
| Mean per worker slot | 8,634.112 | 2,947.204 | 175.75 / 85.50 | 4/4 |

Every campaign ended in a loss. Mean settled floors fell from 10.75 to 3.25.
Campaign wall time includes earlier termination as well as cheaper search.
Across the four runs, elapsed time per decision fell from 49.13 ms to 34.47 ms,
including VM boots and checkpoint round-trips. The verified model reruns
matched the SHA-256 of each uncompressed episode. Recorded-action playback
matched the corresponding model audit's full trace on all four seeds. The
benchmark observed zero `eheap_alloc` failures. Raw timing reports are under
`ml/artifacts/pure-mcts/`.

### CPU EXLA parity

| Maximum absolute error | Tactical | Strategic |
| --- | ---: | ---: |
| Forward policy or value | 1.20e-7 | 1.11e-7 |
| Initial loss | 4.38e-8 | 1.06e-8 |
| Analytical gradient across all tensors | 4.48e-7 | 3.33e-7 |
| Post-Adam policy or value | 2.15e-6 | 5.07e-7 |
| Post-Adam loss | 1.82e-6 | 7.11e-8 |
| Finite differences across every parameter tensor | 2.36e-4 | 5.34e-5 |
| Exported ONNX policy or value | 1.43e-7 | 7.95e-8 |

Tactical predictions through the actual Popcorn bridge were within
1.20e-7 of CPU EXLA. Strategic compact-frame predictions were within
1.11e-7, and the Strategic GAE fixture passed.

Verification passed 74 ML tests, 22 Swarm tests, formatting in both
projects, and 10 Node parity and container tests. The headless Tactical
and campaign harnesses each completed two learning rounds across two
isolated Chrome peers, continued Adam, and verified a learned-model replay
in the Run Inspector.
