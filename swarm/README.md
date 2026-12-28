# Spire Swarm

A 100% browser-native, peer-to-peer compute and reinforcement-learning swarm.
Browsers run the deterministic Rust simulator (`spire_wasm`) in Web Workers,
exchange manifests, chunks, models, and experience blobs over WebRTC
DataChannels, and retain the Elixir/OTP/Popcorn (`:spire_swarm`) runtime shell.
Full-Run Self-Play trains Tactical (combat MCTS) and Strategic (full-run
PPO-Clip + GAE) models in Web Workers. Tactical uses hardware WebGPU when
available and deterministic CPU training otherwise. Strategic uses CPU
training. Both Tactical backends use the same SWC2 format for weights and
Adam state. Training can produce different floating-point values across
backends.
Peers store training artifacts locally in IndexedDB.

OTP Session schedules training once the replay window is complete and the input
checkpoint is ready. A failed trainer worker retries with backoff. The browser
stores the signed report under the parent manifest ID in its durable outbox
before applying it. After reload, a pending report can be applied with the
original signature. A report already present in the replica skips training.

When a compute peer is ready, the Tactical CPU trainer can send one minibatch
at a time through the same scheduler slots and leases as self-play. A signed,
short-lived batch pins the parent lifecycle revision and the input blob.
The remote worker returns the accumulated gradient; the learner applies Adam
locally in minibatch order. Training continues locally if offload expires or
returns unusable data. Gradient batches and their data are transient.

## Unified Browser App (PWA)

The Svelte 5 + Vite + Tailwind + Chart.js app in `ui/` opens in **compute-free
control mode** by default (`/` or `/control.html`), joining room `main` with a
browser-local Ed25519 admin keypair without booting compute workers or the Rust
simulator:

- **Experiments:** Follow self-play, model training, and held-out evaluation
  across concurrent series. Launch with any of the four characters or train
  across all four, at Ascension `0..13`. Set round size and starting model
  directly, with search, model, evaluation, and seeds under Advanced
  configuration. Filter by Ascension, choose training or held-out results,
  and plot performance against cumulative runs or elapsed time. The experiment
  comparison and round details support Markdown and JSON exports. Use
  **Compare rounds** to review paired held-out evaluations within one series,
  then open a seed for comparative playback.
- **Instant Run Inspector:** Replay highlighted runs from the overview or
  choose any completed run in round details. The inspector reconstructs
  gameplay from recorded public action indices and plays it back on an
  illustrated route. Step through card plays, targets, enemy phases, room
  choices, and rewards manually or at 0.5× to 4× speed. Run details includes
  the final deck and relics and an optional full model audit that re-runs
  self-play with the pinned model and verifies the exact experience record.
- **Insights:** Research training behavior by Ascension, series, character, and
  round range. Follow performance and decision measures, open illustrated card
  research, and investigate which encounters or events most often end runs.
  Detailed card, relic, and run-ending records remain sortable and exportable.
  The paired evaluation tab opens a separate workspace for held-out recordings.
- **Swarm:** Follow direct connections between the observing browser and its
  WebRTC peers. Select a browser to inspect its advertised worker slots,
  observed leases, recorded chunks, and contribution to rolling throughput.
  Start, pause, or resize local compute from the same workspace. **Invite
  device** copies a signed 30-day contributor link that starts compute
  automatically when opened. The contributor view shows local slot activity,
  recorded contributions, and current work, with the same compute controls
  and low-brightness fullscreen screensaver.
- **Settings** (in the header): Match the device theme or choose light or dark,
  configure room/relay/ICE, inspect the engine version, and manage Ed25519
  key backup/import and the local experiment cache.

## Toolchain & Local Development

Requires Rust (with `wasm32-unknown-unknown` target and `wasm-pack`), Elixir 1.19+ / OTP 29 (locked to Popcorn `1.0.2`), and Node.js 26.
On a clean checkout, ensure the Cargo dependency cache is populated (`cargo fetch --manifest-path sim/Cargo.toml`) before running `build_deploy.mjs` (which builds `spire_wasm` with `--offline`).
Run from `swarm/`:

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix deps.get
npm ci --prefix ui
npm ci --prefix signaling
node web/build_deploy.mjs
node web/dev_server.mjs --skip-build --port 8787
```

Open the printed URL for full local WebRTC testing. For UI hot reload, keep
that server running and run `npm run dev --prefix ui` in another terminal.
Cross-origin isolation headers (`COOP: same-origin`, `COEP: require-corp`) are
required for `SharedArrayBuffer` / Popcorn WASM workers.

After building, run `node web/replica_projection_test.mjs --headless --skip-build`
to verify catch-up, duplicate delivery, reissue, and IndexedDB recovery in Chrome.

## Deploy to Cloudflare Workers

From `swarm/`:

```sh
node web/build_deploy.mjs
npx wrangler login
npx wrangler deploy --config signaling/wrangler.toml
```

This deploys the static PWA (with `COOP`/`COEP` headers and an
`engine_version`-keyed Service Worker cache) alongside the hibernatable
SQLite-backed `SignalingRoom` Durable Object for peer discovery and WebRTC
SDP/ICE signaling. The build writes `/engine-version.json` with the compiled
simulator and browser compute fingerprint. The PWA reads it at startup, and
compute peers check it against their WASM runtime before claiming chunks.
The Service Worker caches pinned compute assets, including the Tactical
WebGPU shader, when requested and serves cached copies if the network fails.

The signaling relay announces engine changes across versions. Browsers verify
the deployment, finish and publish in-flight work, then reload and rejoin with
their previous local worker count. The Swarm view shows peers that are still
updating. A UI-only deploy keeps the existing workers running. Headless
observers and controllers expose the update in `spire swarm status` and
remain on their configured engine until restarted with the new engine pin.

### Private Swarm Access

In the admin browser, copy the 64-hex **Ed25519 public key** from **Settings**
and back up the admin keypair. Configure the public key in Cloudflare:

```sh
npx wrangler secret put ALLOWED_ADMIN_KEY --config signaling/wrangler.toml
```

For local Wrangler development, set `ALLOWED_ADMIN_KEY` in
`signaling/.dev.vars` using the same public key. Leave the variable unset to
keep room signaling and same-origin TURN open.

With the key configured, the Worker requires a signed invite for each room
upgrade and same-origin TURN request. Admin browsers sign their own tokens.
Use **Copy Worker Invite** to share a 30-day link for a room. Treat the link as
a bearer credential. The contributor browser saves it for that relay and room
and can reuse it on reload. After it expires, use a fresh link to reconnect.
Changing the configured key invalidates older links for subsequent requests.

### Automatic Same-Origin TURN

Create a TURN key under **Cloudflare Dashboard → Realtime → TURN Server**,
configure secrets, and redeploy:

```sh
npx wrangler secret put TURN_KEY_ID --config signaling/wrangler.toml
npx wrangler secret put TURN_KEY_API_TOKEN --config signaling/wrangler.toml
npx wrangler deploy --config signaling/wrangler.toml
```

`/turn-credentials` enforces same-origin requests (rejecting cross-origin
requests with HTTP 403), issues 24-hour credentials, and clients automatically
refresh credentials after 12 hours (falling back to Cloudflare STUN if
unavailable).

## Protocol, Persistence & Browser Model

- **Strict `engine_version` isolation:** A compile-time SHA-256 fingerprint
  ([engine_version.ex](lib/spire_swarm/engine_version.ex)) covers `sim/`
  (`spire_core`, `spire_wasm`, `board_game_catalog.json`), the Popcorn worker
  shell (`swarm/lib/spire_swarm/{application,worker}.ex`), and all browser
  model/schema/trainer/experience `.mjs`/`.wasm` files—excluding Svelte UI and
  signaling. Peers reject mismatched `engine_version` handshakes before sync,
  and IndexedDB `v3` (`spire-swarm`) scopes records by
  `[room, publicHex, engine_version]` and prunes superseded engines on load.
  Changes to slicing, search, or manifest validation start a new scope for
  browser peers and cached experiments.
- **Bounded WASM campaign slices:** Each fresh VM advances at most
  `max(4, div(128, simulations))` steps. The private checkpoint keeps live
  game state, in-progress combat, counters, and the dictionary lookup.
  Completed combats, strategic rows, new dictionary entries, and settled
  audit floors accumulate in JavaScript. The final episode is assembled and
  gzipped there, and the Run Inspector audits the exact uncompressed record.
- **Leaderless WebRTC mesh & signed authority:** Protocol v3 signs manifests,
  lifecycle revisions (`active` / `paused` / `canceled`), and training reports
  with Ed25519 over canonical sorted-key JSON. Chunk claims use relative
  `ttl_ms` leases (clock-skew safe), catch-up sync batches IndexedDB writes
  with SCTP backpressure pacing, WebRTC connections use heartbeats, reconnect
  tokens, glare tie-breaking, and a 5-second reconcile loop, and active
  concurrent series share compute slots fairly (fewest busy slots +
  round-robin, prioritizing ready `eval` manifests).
- **Replica and browser cache:** The OTP replica accepts experiment messages
  and emits the resulting changes for the browser to display and persist.
  Reload replays cached manifests, lifecycle records, results, and training
  reports through the replica. Claims expire in memory. A recomputed result
  carries its reissue lifecycle revision so catch-up and reload preserve open
  reissues until the corresponding result or training report arrives.
- **Endurance & blob pruning:** Failed self-play chunks retry once on a
  replacement worker before backing off without stopping the pool. Signed
  training reports prune experience blobs outside the replay window while
  retaining recent models and all compact `analytics_revision` rollups. The
  admin eagerly prefetches experience blobs as results arrive and uses
  per-series backoff to prevent head-of-line blocking.
- **Encode-Board-Once Float32 campaign model (`SWC2`):** Both Tactical and
  Strategic models use pre-RMSNorm board attention, catalog-generated 4-character
  vocabularies, sparse action joins (`STI2`), and dynamic `(width, heads, layers,
  learning_rate)` parameters. Tactical uses pure AlphaZero MCTS; Strategic uses
  PPO-Clip (`ε = 0.2`, importance ratio capped at `10`), undiscounted GAE
  (`γ = 1.0, λ = 0.95`), and global L2 gradient clipping (`maxNorm = 5.0`) with
  atomic Float32 Adam updates.
- **Round-rollup analytics (`analytics_revision`):** Each campaign training
  report pins the SHA-256 of a canonical sorted-key JSON rollup (`O(catalog)`
  size per round, independent of run count) served over WebRTC via `PeerBlobs`.

## Swarm readouts

| Readout | Source and scope |
| --- | --- |
| Connected peers | Distinct browser sessions with ready mesh links from this browser. The diagram shows these direct links. The same physical machine can host multiple sessions. |
| Contributing browsers and advertised slots | The local running pool plus fresh compute advertisements from ready peers. Presence publishes nominally every two seconds and also after completed chunks. A ready control connection may advertise no compute. |
| Active leases | Unexpired assignments this browser has observed for active experiments. An assignment may outlast a disconnected worker or expire before its outcome arrives. Local slot details show the compute engine’s own booting, ready, and running states. |
| Runs/min | Completed campaign runs over the trailing 60 seconds. The wire rate is rounded to thousandths of a run per second and converted for display. A measured zero includes slots that have never finished a run. Departed or unmeasured peers leave gaps and the aggregate can have partial coverage. |
| Recorded contribution | Accepted result summaries visible to this browser, attributed by peer session ID. Local totals span the current session and its known experiments. |
| Experiment activity | Active and paused manifests, completed chunks, observed leases, and this browser’s model-training state. Remote CPU use and remaining times are unavailable. |
| Metadata | A local indicator when an incoming mesh batch is being applied. Sent manifests, sent results, and sync requests are cumulative mesh-instance counters. |
| Experience prefetch | The active and pending counts come from the OTP Session snapshot. The panel samples the existing local API every 15 seconds while Technical diagnostics is expanded. Counts cover local prefetch operations including cache checks and peer waits. Expanded diagnostics also shows active local peer retrievals by purpose. |
| Replay evidence | Known retention eligibility comes from the session’s offered digest set. A successful read confirms access at the time of retrieval. The overview never probes the blob cache or reconstructs recordings. Retrieval failures can be retried from the replay view. |

Resizing uses the existing stop/start lifecycle and preserves accepted results.
Stopping can interrupt in-flight chunks, which can be reassigned after their
leases expire. The workspace introduces no new wire messages, storage scope,
or inputs to the engine fingerprint.

For repeatable monitoring, recording diagnostics, and physical-device
verification, see [Monitoring and recording retrieval](MONITORING.md).

## Headless Read-Only Observer

`/observer.html` is a dedicated browser entry point for a future local research
daemon. It mounts a frozen, read-only adapter at `window.spireObserver` backed
by `createSession(..., { mode: "observer" })` with verification-only authority
(`pinAuthority`), zero compute workers, and all signing, training advancement,
chunk reissue, lifecycle publication, key import/backup, cache clearing, and
replay operations disabled. Matching admin backups in `localStorage` are ignored
and failed joins never generate an admin key.

- **Initialize:** Call `await window.spireObserver.init({ room, admin, engineVersion, signaling?, ice?, invite? })`.
  `room`, `admin` (64 lowercase hex Ed25519 public key), and `engineVersion`
  (64 lowercase hex) are required. Pass private-room `invite` tokens through
  `init(...)` rather than in the page URL; tokens stay in memory and are
  scrubbed from status and errors. `engineVersion` is verified against
  `/engine-version.json` before IndexedDB pruning, replica restore, or mesh
  connection.
- **Wait for readiness:** Poll `window.spireObserver.status()`, which returns
  plain JSON-serializable state distinguishing `otpReady`,
  `connection.relayAdmitted`, `connection.admissionRejected`,
  `connection.readyPeerCount` / `readyPeers`, `connection.applyingSync`, and
  `connection.receivedSyncBatches` / `lastSyncBatchAt`. Absence of a sync batch
  (or receiving one from a subset of peers) does not prove the replica is
  complete.
- **Read the replica & analytics:** Call `window.spireObserver.replica()` for
  plain serializable manifests, lifecycles, results, training reports, learned
  models, and final panels, or `await window.spireObserver.loadAnalytics(digest)`
  for a 64-hex round analytics rollup. Call `window.spireObserver.close()` for
  explicit shutdown.

### Persistent Observer Daemon & `spire` CLI

The repo-local CLI executable lives at `swarm/bin/spire` and manages a detached
Node daemon owning a dedicated persistent headless Chrome profile against
`/observer.html` over a private `--remote-debugging-pipe` (no DevTools TCP port)
and a private `0600` Unix domain socket inside a `0700` runtime directory.

Select a daemon/state directory consistently across commands with `--state-dir PATH`
or `SPIRE_STATE_DIR` (defaults to `$XDG_STATE_HOME/spire-swarm` or
`~/.local/state/spire-swarm`; keep the path short on macOS to stay within the
Unix socket `sun_path` limit). Within `<state-dir>`, the daemon stores its
runtime socket and lock under `run/` and its persistent Chrome profile under
`profile/` unless `profileDir` is overridden in the config file.

Example config (`observer.json`):

```json
{
  "origin": "http://127.0.0.1:8787",
  "room": "main",
  "admin": "<64-hex-ed25519-public-key>",
  "engineVersion": "<64-hex-engine-version>",
  "inviteFile": "./invite.token"
}
```

For private rooms, store the raw invite token in a user-owned `0600` file
referenced by `inviteFile` (inline invites in config or CLI arguments are
rejected). Replace `inviteFile` and run `reconnect` to recover from an expired
invite. Select Chrome with `chrome` in the config, `--chrome PATH`, or
`CHROME_BIN`.

```sh
./swarm/bin/spire swarm start --config observer.json --state-dir /tmp/spire-obs --json
./swarm/bin/spire swarm status --state-dir /tmp/spire-obs --json
./swarm/bin/spire swarm reconnect --state-dir /tmp/spire-obs --json
./swarm/bin/spire swarm stop --state-dir /tmp/spire-obs --json
```

- **Offline restart:** After a warm session activates `/control-sw.js` (which
  caches `/observer.html`, observer assets, `/engine-version.json`,
  `/control_vm.mjs`, and the Popcorn OTP control VM assets), stopping and
  restarting against the same origin and engine pin restores cached IndexedDB
  coverage (`state: "cached_offline"`) even when both the app host and relay
  are unreachable.
- **Crash recovery:** Profile ownership is enforced on the canonical resolved
  profile path (including symlinks). If a daemon crashes and leaves a stale lock
  or dead socket, `start`, recovery, and `stop` share one exclusive state-lock
  ownership path: the process probes the socket and verifies the recorded PID,
  reclaims the stale lock inode, and removes a stale socket only after holding
  exclusive ownership of the state lock—never deleting a live socket or
  terminating a foreign process. A normal `stop` closes the observer, waits for
  Chrome to exit, removes `run/d.sock` and locks, and preserves the profile for
  future starts.

#### Read-only experiment reports

With the observer daemon running (online or after a cache-only offline restart),
query series summaries, round-level progress, and paired held-out comparisons
without dumping the raw replica:

```sh
./swarm/bin/spire experiments list --limit 3 --state-dir /tmp/spire-obs --json
./swarm/bin/spire experiments show SERIES --state-dir /tmp/spire-obs --json
./swarm/bin/spire experiments show SERIES --limit 20 --before-round 41 --state-dir /tmp/spire-obs --json
./swarm/bin/spire experiments behavior SERIES --from-round 1 --to-round 20 --character all --state-dir /tmp/spire-obs --json
./swarm/bin/spire experiments preview --config launch.json --state-dir /tmp/spire-obs --json
./swarm/bin/spire rounds compare SERIES 2 3 --state-dir /tmp/spire-obs --json
./swarm/bin/spire rounds compare SERIES 2 3 --seed 1000000 --state-dir /tmp/spire-obs --json
./swarm/bin/spire rounds replay SERIES 2 --seed 1000000 --phase eval --state-dir /tmp/spire-obs --json
./swarm/bin/spire rounds analyze SERIES 2 3 --limit 10 --state-dir /tmp/spire-obs --json
./swarm/bin/spire rounds wait SERIES 2 --timeout-ms 60000 --state-dir /tmp/spire-obs --json
```

#### Read-only launch preview

Validate and project a proposed fresh or resumed experiment against the
observer's current replica (online or `cached_offline`) without creating or
fetching checkpoint bytes, signing records, or publishing manifests:

```json
{
  "launchMode": "fresh",
  "initSeed": 777,
  "label": "ironclad-baseline",
  "character": "ironclad",
  "ascension": 0,
  "rounds": 5,
  "runsPerRound": 8,
  "startSeed": 101,
  "simulations": 4,
  "learningRate": 0.003,
  "width": 16,
  "layers": 1,
  "heads": 2,
  "evalRuns": 8,
  "evalStartSeed": 1000000,
  "strategicReplayRounds": 1,
  "tacticalReplayRounds": 3
}
```

- **Fresh vs. resume:** Set `"launchMode": "fresh"` with an explicit
  non-negative integer `"initSeed"`, or `"launchMode": "resume"` with
  `"starting": "latest"` (or a 64-hex checkpoint digest). Resume inherits the
  target checkpoint's pinned `(width, layers, heads)` and `"restored"`
  optimizer state; explicit architecture overrides that conflict with the
  checkpoint are rejected.
- **Bounded schedule & caveats:** Preview resolves `latest` to a concrete
  revision, reports separate training and held-out workloads and per-round seed
  ranges (summarizing large round counts via `--schedule-limit`, default `20`,
  max `50`), checks self and ancestor seed overlaps, and leaves unpublished
  `seriesId` and `modelRevision` unset (`null`). A valid preview is not
  authorization to publish (`publishAuthorized: false`,
  `bytesVerifiedAvailable: false`, `revalidationRequired: true`); a future
  launch must revalidate against current state and verify checkpoint
  availability.

#### Designated Controller Daemon & Bounded Launch

To enable authorized, budget-bounded launches while keeping `/observer.html`
and ordinary observer configs permanently read-only, configure a dedicated
persistent controller daemon (`mode: "controller"`) with explicit positive
safe-integer workload limits (`controller.json`):

```json
{
  "mode": "controller",
  "origin": "http://127.0.0.1:8787",
  "room": "main",
  "admin": "<64-hex-ed25519-public-key>",
  "engineVersion": "<64-hex-engine-version>",
  "limits": {
    "maxRounds": 10,
    "maxRunsPerRound": 16,
    "maxTotalRuns": 160,
    "maxSimulations": 8,
    "maxConcurrentSeries": 2
  }
}
```

1. **Provision the existing admin credential offline (while the daemon is stopped):**
   For each `(origin, room, admin public key, engine version)` scope, provision
   the private key in a single controller profile. Open other dashboards as
   verification-only monitors with `/control.html?room=<room>&admin=<pubHex>&invite=<token>`
   and leave the private key out of those profiles. Local locks coordinate
   processes sharing the same profile path. A separate profile or device with
   a copy of the private key can still sign.

   Store the existing room admin backup JSON in a user-owned `0600` file
   (matching `room` and `admin`) and provision it into the controller profile's
   `localStorage` without exposing key operations over IPC:

   ```sh
   ./swarm/bin/spire swarm provision-controller --config controller.json --key-file admin-key.json --state-dir /tmp/spire-ctrl --json
   ```

   Starting a controller without a matching provisioned key fails immediately
   with `KEY_MISSING` or `KEY_MISMATCH` and never generates a replacement key.

2. **Start the controller daemon and verify readiness:**

   ```sh
   ./swarm/bin/spire swarm start --config controller.json --state-dir /tmp/spire-ctrl --json
   ./swarm/bin/spire swarm status --state-dir /tmp/spire-ctrl --json
   ```

   The controller runs `/controller.html` with `workers: 0`, reconciles any
   pending launch records from `<state-dir>/controller-state.json` and the
   browser `controller_outbox` store before enabling automatic progression,
   restricts automatic training/evaluation/next-round/reissue advancement to
   controller-authorized series only, and disables final-panel reconciliation.

3. **Preview, launch, and safely retry or recover:**
   For `resume` launches, run `experiments preview` first and pin the concrete
   64-hex checkpoint revision (`"starting": "latest"` is rejected at launch).
   Every launch requires an explicit `--request-id`:

   ```sh
   ./swarm/bin/spire experiments preview --config launch.json --state-dir /tmp/spire-ctrl --json
   ./swarm/bin/spire experiments launch --config launch.json --request-id exp-2026-01 --state-dir /tmp/spire-ctrl --json
   ./swarm/bin/spire experiments pause SERIES --request-id pause-01 --state-dir /tmp/spire-ctrl --json
   ./swarm/bin/spire experiments resume SERIES --request-id resume-01 --state-dir /tmp/spire-ctrl --json
   ./swarm/bin/spire experiments extend SERIES --rounds 1 --request-id ext-01 --state-dir /tmp/spire-ctrl --json
   ./swarm/bin/spire rounds wait SERIES 2 --timeout-ms 60000 --state-dir /tmp/spire-ctrl --json
   ```

   - **Budget enforcement:** `maxRunsPerRound` counts `runsPerRound + evalRuns`,
     `maxTotalRuns` counts `rounds * (runsPerRound + evalRuns)` (including
     cumulative rounds and per-round development evaluations on `extend`), and
     `maxConcurrentSeries` counts every authorized series until completion is
     positively proven in a fresh scoped replica observation (requiring accepted
     training chunks with no pending `reissue_chunks`, the signed training
     report, and scheduled development evaluations with no pending reissues)
     plus durable pending launch and extension reservations. Unobserved
     authorized series, stale or failed replica reads, paused incomplete series,
     and pending extensions never free capacity. Planned seed slots do not count
     actual executions repeated by lease expiration or recovery, and elapsed
     time is an estimate with no wall-clock kill promise.
   - **Scoped lifecycle controls (`pause`, `resume`, `extend`):** Mutations are
     accepted only in a ready designated controller for its already-authorized
     series; observer daemons reject all mutations with `OBSERVER_MODE`, and
     cancellation, key handling, adoption, invitations, final panels, and cache
     clearing remain off the IPC surface.
     - `experiments pause` persists a durable series hold in
       `controller-state.json` and applies ordinary signed `lifecycle` revisions
       (`status: "paused"`, preserving any `reissue_chunks`) to every incomplete
       non-canceled development `train` and `eval` manifest in the series,
       including completed-train manifests awaiting a training report,
       evaluation manifest, or next-round manifest. A controller-specific OTP
       and pre-signing progression gate blocks automatic training, evaluation,
       next-round publication, and chunk reissue while paused. Remote compute
       workers may still finish previously leased work or observe the pause only
       once connected.
     - `experiments resume` revalidates authorization and admission invariants
       and unpauses only the manifests paused by that controller series hold
       (preserving `reissue_chunks`), clearing the series hold once all intended
       revisions are durably applied.
     - `experiments extend` requires a completed, non-paused, non-canceled,
       non-reissuing authorized series, reuses the latest verified trained
       checkpoint and optimizer metadata, validates cumulative workload and seed
       disjointness (including against reserved/published final panels), and
       reserves the reactivated concurrent slot before signing.
   - **Idempotent retry, receipts & restart recovery:** Every mutation persists
     a durable `--request-id`, normalized scope/arguments, and exact intended
     targets before signing; reusing `--request-id` with different arguments or
     scope fails with `REQUEST_CONFLICT`. `controller_outbox` binds each
     transition key to its intended body as well as identity, preserves exact
     signed bytes without re-signing, and recovers applicable authorized outbox
     entries (including automatic chunk reissues, training reports, and
     lifecycle revisions, skipping already-applied or superseded revisions and
     never publishing unauthorized series or final panels) before enabling
     automatic progression on restart. `remoteReceipt.confirmedByPeer` remains
     `false` unless backed by exact-record peer evidence (a ready peer link
     alone does not confirm delivery). To recover after an interruption, restart
     the controller (`spire swarm stop` then `spire swarm start`) and re-run the
     exact mutation command with the same `--request-id`.
   - **Read-only round wait (`rounds wait`):** Available on both observer and
     controller daemons by polling the compact read-only `rounds.progress` IPC
     operation. Completion requires accepted training chunks (no pending
     reissues), the signed training report, and completed scheduled development
     evaluation (or training report alone when `eval_runs: 0`). If cached
     evidence already proves completion while offline, `rounds wait` returns
     immediately with `cachedOffline: true` (`offlineLabel: "cached_offline"`).
     Otherwise it distinguishes `paused`, `canceled`, `disconnected` (with
     `interveningDisconnect: true` and `remainingTimeoutMs` so a new wait can
     resume), `stalled`, and `timeout` (`WAIT_TIMEOUT`), reporting manifest IDs,
     observed/expected counts, reissue state, timestamps, and last reason. Stall
     detection uses an explicit bounded window (`--stall-ms`, default `30000` ms
     when less than `--timeout-ms`) measured from the last observed progress
     fingerprint change while connected. A client exit, disconnect, or timeout
     has zero lifecycle side effects.

- **Ordering & pagination:** `experiments list` groups distinct series and
  orders them by latest known activity derived strictly from persisted
  `manifest.created_at` and `training.completed_at` timestamps (with
  deterministic tie-breaking) before applying `--limit` (default `20`, max
  `100`). `experiments show` returns a bounded window of the latest observed
  rounds (default `--limit 20`, max `50`) and paginates backward with
  `--before-round NEXT_BEFORE_ROUND`, reporting `returned`,
  `totalObservedRounds`, `hasMore`, and `nextBeforeRound`.
- **Training behavior from signed rollups (`experiments behavior`):** Available
  read-only on both observer and controller daemons (online or `cached_offline`)
  without booting replay workers or publishing any signed records:

  ```sh
  ./swarm/bin/spire experiments behavior SERIES \
    --from-round 1 --to-round 20 --character all \
    [--min-offers 1] [--table-limit 25] [--timeout-ms 15000] \
    --state-dir /tmp/spire-obs --json
  ```

  - **Bounds & pagination:** Accepts `--character` in
    `all | ironclad | silent | defect | watcher`, caps each call to at most
    `50` inclusive rounds (`RANGE_TOO_LARGE` above `50`; use `range.earlierPage`
    and `range.laterPage` to step through longer histories), bounds peer rollup
    fetch concurrency to `4`, bounds total operation time via `--timeout-ms`
    (default `15000` ms, max `60000` ms, cancelling/stopping scheduling on
    timeout or observer closure), and caps each of the `cards`, `relics`, and
    `runEnders` tables via `--table-limit` (default `25`, max `100`, with
    `totalRows`, `returned`, and `truncated`). Rollup digests are resolved
    strictly from the selected series' verified training reports and fetched via
    `session.loadAnalytics` / `PeerBlobs` (with SHA-256 verification and
    IndexedDB caching); arbitrary digest fetch is never exposed on CLI or IPC.
  - **Coverage & calculation semantics:** Shares the Insights calculations in
    `ui/src/training_behavior.js` and `ui/src/trends.js`, returning per-round
    metrics, weighted early-versus-late windows (early window takes the extra
    round on odd spans; counts are summed before dividing; missing rounds stay
    in their original requested window), decision/pathing `mix`, and compact
    `cards`, `relics`, and `runEnders` tables with numerators, denominators, and
    contributing round counts. `behaviorCoverage` distinguishes
    `missingManifestRounds`, `characterExcludedRounds`,
    `missingTrainingReportRounds`, `partialResultRounds`,
    `missingRollupDigestRounds`, `unavailableRollupRounds`, and
    `invalidRollupRounds`, separates `perMetric` contributing round counts from
    `rollupFetch` blob counts, and distinguishes valid `zero_denominator` cells
    from `missing` cells. Missing rollups or training reports still leave
    result-summary metrics available when result chunks are complete. Partial
    result chunks prevent claiming a complete loss denominator (`losses: null`,
    `lossShare: null`), and `lossShare` cannot establish encounter loss rate
    without attempt counts.
  - **Troubleshooting:** When `behaviorCoverage.rollupFetch.retriable` is `true`
    (an unavailable or timed-out rollup), ensure a peer holding the rollup is
    connected (check `spire swarm status`) and retry the same command—verified
    rollups already fetched remain cached in IndexedDB and work offline
    (`state: "cached_offline"`). For slow links or large ranges, narrow
    `--from-round`/`--to-round` or raise `--timeout-ms` up to `60000`.
- **Seed recordings and paired replay analysis (`rounds replay`, `rounds analyze`):**
  Available read-only on both observer and controller daemons without booting
  rollout workers, model training, or model verification/auditing. The browser
  lazily starts the single serialized replay worker and pinned Rust WASM on
  demand, reconstructs one recording at a time, discards traces after
  extracting compact evidence, and returns bounded JSON projections:

  ```sh
  ./swarm/bin/spire rounds replay SERIES ROUND --seed SEED \
    [--phase eval|train] [--cursor 0] [--window-size 25] [--timeout-ms 15000] \
    --state-dir /tmp/spire-obs --json

  ./swarm/bin/spire rounds analyze SERIES BASELINE_ROUND COMPARISON_ROUND \
    [--limit 10] [--character all|ironclad|silent|defect|watcher] \
    [--seed SEED ...] [--example-limit 5] \
    [--finding-limit 20] [--finding-offset 0] \
    [--opportunity-limit 25] [--opportunity-offset 0] [--timeout-ms 30000] \
    --state-dir /tmp/spire-obs --json
  ```

  - **Seed replay (`rounds replay`):** Resolves an observed development result
    by series, round, `--phase` (`eval` default, or `train`), and exact
    `--seed`. Returns stable evidence references (`manifestId`, `chunkIndex`,
    `seed`, `digest`, `character`, `engineVersion`, `modelRevision`,
    `act`/`floor`/`repeatVisit`, and `cursor`) plus a bounded recorded-decision
    window (`--cursor`, default `0`; `--window-size`, default `25`, max `100`;
    `--timeout-ms`, default `15000`, max `60000`). Dense windows are also
    byte-bounded (`maxWindowBytes: 180000`) to stay within the 256 KiB IPC
    socket envelope; when `window.truncatedByByteBudget` is `true`, use
    `window.navigation.previousRequest` / `nextRequest` (`previousCursor` /
    `nextCursor`) to step deterministically through the recording. Window items carry only recorded
    public observations (routes, room decisions, floor entry/exit HP and gold,
    combat opening hands, early-turn enemy snapshots, ordered actions/targets,
    enemy-phase HP/Block, and revealed card reward offers/selections). If a
    recording is outside retention, unavailable, invalid, fails reconstruction,
    cannot load pinned playback assets, or times out, `rounds replay` still
    returns the known run summary alongside `evidenceStatus` and `evidenceReason`.
  - **Paired replay analysis (`rounds analyze`):** Requires compatible
    completed development held-out rounds in the same series (matching
    `rounds compare`) and preserves the full aggregate comparison (`overall`,
    `byCharacter`, `metrics`, `distribution`, cap counts, 95% CI, and
    `direction: "comparison_minus_baseline"`). Defaults to selecting up to
    `--limit` pairs (default `10`, max `50`) ordered by largest absolute paired
    floor change (`|delta|`) with ascending seed tie-breaking. `--character`
    and exact `--seed` filters (repeatable or comma-separated, max `50` seeds)
    apply only to replay analysis without altering aggregates or silently
    substituting another seed when a selected recording is unavailable.
  - **Coverage, opportunities & limits:** `replayCoverage` reports
    `requestedPairs`, `inWindowEligiblePairs` (a ready peer link or offered
    digest establishes retention eligibility at most, not retrievability),
    `verifiedRecordings`, `verifiedRecordingPairs`, `analyzedPairs`, and exact
    seed lists for `outsideRetention`, `unavailable`,
    `invalidOrFailedReconstruction`, `assetUnavailable`, `timedOut`, and
    `unattempted` pairs. Patterns reuse `behavior_patterns.js`, preserve
    unchanged qualifying opportunities in `opportunities` and
    `eligibleOpportunities`, and return occurrence counts, distinct affected
    seeds, and bounded examples (`--example-limit`, default `5`, max `25`;
    capping examples leaves counts and denominators intact) with `replayRefs`
    that `rounds replay` can reopen directly. Pass the reported ID as
    `--finding-id` and its `nextExampleOffset` as `--example-offset` to page
    through examples for that finding. Use the same rounds and seed selection
    and check replay coverage across requests, since each request reconstructs
    the available recordings. Displayed findings and
    opportunity groups are bounded and deterministically pageable via
    `--finding-limit` (default `20`, max `50`), `--finding-offset` (default `0`),
    `--opportunity-limit` (default `25`, max `100`), and `--opportunity-offset`
    (default `0`), with `findingsPagination`, `opportunitiesPagination`, and
    `responseBounds` reporting total/returned counts, `hasMore`, `nextOffset`,
    and byte-budget truncation (`maxReportBytes: 200000`, keeping the full
    aggregate comparison, selected seeds, and `replayCoverage` intact inside the
    256 KiB IPC socket limit). `--timeout-ms` (default `30000`,
    max `120000`) stops starting new pairs and aborts in-flight playback on
    expiry without breaking follow-up requests. Findings are descriptive
    evidence over recorded trajectories, especially after paths, observations,
    or choices diverge. Retained cached recordings are usable offline when
    pinned playback assets are available; if a required playback asset is
    unavailable offline, `assetUnavailable` / `offlinePlayback` reports the
    specific reason while preserving result summaries and aggregate comparisons.
- **Finding a regression using only CLI evidence:**
  1. Run `spire experiments list --limit 3 --json` to inspect the three most
     recently active series, their planned vs. observed progress, and their
     latest completed development held-out evaluation.
  2. Run `spire experiments show <SERIES> --json` on each series to inspect
     training summaries/losses separately from held-out evaluations, identify
     missing rounds, missing training reports, in-progress evaluations,
     `eval_runs: 0` (not scheduled) configs, checkpoint provenance, any
     separately reserved `finalPanel`, and the `eligibleBaseline` pair.
  3. Run `spire rounds compare <SERIES> <BASELINE_ROUND> <COMPARISON_ROUND> --json`
     to compare compatible completed development evaluations (direction is
     comparison minus baseline), checking overall and per-character mean floor
     deltas, 95% Student-*t* confidence intervals, and right-censored cap
     counts. Add `--seed <SEED>` to inspect an individual matched seed row
     without altering the aggregate population.

#### Local Research History & Evidence Archive (`spire research`)

Preserve structured investigation records and selected immutable evidence in a
local, user-owned archive directory separate from `--state-dir`, the Chrome
profile, and `controller-state.json` (`--archive-dir PATH` or
`SPIRE_ARCHIVE_DIR`, defaulting to `$XDG_DATA_HOME/spire-swarm/research` or
`~/.local/share/spire-swarm/research`). Archive reads and offline comparison
reproduction never require a running daemon, local socket, browser profile, or
simulator, and never enter live browser replica storage or signing paths.

```sh
./swarm/bin/spire research create --input investigation.json [--archive-dir PATH] [--json]
./swarm/bin/spire research update <ID> [--input patch.json] [--status completed] [--observation "..."] [--conclusion "..."] [--next-question "..."] [--archive-dir PATH] [--json]
./swarm/bin/spire research list [--limit 50] [--status planned|active|completed|archived] [--archive-dir PATH] [--json]
./swarm/bin/spire research show <ID> [--evidence-id EID] [--archive-dir PATH] [--json]
./swarm/bin/spire research capture <ID> compare <SERIES> <BASELINE_ROUND> <COMPARISON_ROUND> [--seed SEED] [--label TEXT] [--expected-engine-version HEX] [--state-dir PATH] [--archive-dir PATH] [--json]
./swarm/bin/spire research capture <ID> behavior <SERIES> [--from-round FIRST] [--to-round LAST] [--character CHAR] [--min-offers N] [--table-limit N] [--timeout-ms MS] [--label TEXT] [--state-dir PATH] [--archive-dir PATH] [--json]
./swarm/bin/spire research capture <ID> replay <SERIES> <ROUND> --seed SEED [--phase eval|train] [--cursor N] [--window-size N] [--timeout-ms MS] [--label TEXT] [--state-dir PATH] [--archive-dir PATH] [--json]
./swarm/bin/spire research capture <ID> analyze <SERIES> <BASELINE_ROUND> <COMPARISON_ROUND> [--limit N] [--character CHAR] [--seed SEED ...] [--example-limit N] [--finding-limit N] [--finding-offset N] [--opportunity-limit N] [--opportunity-offset N] [--timeout-ms MS] [--label TEXT] [--state-dir PATH] [--archive-dir PATH] [--json]
./swarm/bin/spire research reproduce <ID> [--evidence-id EID] [--archive-dir PATH] [--json]
```

- **JSON input & record schema (`version: 1`):** `create` and `update` accept
  either CLI flags or `--input PATH` containing a JSON object with optional
  `id`, `title`, `status`, `hypothesis`, `controls`, `primaryMetric`,
  `workloadBudget`, `linkedSeries` (`[{ seriesId, rounds?, modelRevisions?, label? }]`),
  `configuration`, `codeRevision`, `engineVersion`, `expectedScope`
  (`{ origin?, room?, admin?, engineVersion? }`), `observations`, `conclusion`,
  and `nextQuestion`. Records permit incremental updates before and after runs.
  When `codeRevision` is omitted on `create`, the CLI records local `git rev-parse HEAD`
  explicitly labeled `source: "cli_checkout"`. `provenance` tracks
  `resolvedSeriesIds`, `resolvedModelRevisions`, `resolvedEngineVersions`, and
  any `missing` provenance fields.
- **Storage, atomicity & immutability:** Each investigation lives at
  `<archive-dir>/investigations/<id>/record.json` with write-once immutable
  evidence files at `evidence/<evidenceId>.json` (atomic temp-file + `fsync` +
  hard-link, SHA-256 recorded in `record.json` and verified on read). Updates
  and evidence attachments serialize through a per-investigation lock
  (`.record.lock` with stale-PID recovery) and write evidence before updating
  `record.json` so interrupted or concurrent writes never lose an attachment or
  leave a dangling reference. Credentials (`privateKey`, `invite`, `inviteFile`)
  and controller state fields are rejected (`FORBIDDEN_ARCHIVE_FIELD`).
- **Evidence capture & offline reproduction:** `capture` uses only the named
  daemon read paths (`rounds.compare`, `rounds.compare_inputs`,
  `experiments.behavior`, `rounds.replay`, `rounds.analyze`), validates
  observed scope (rejecting mismatches with `SCOPE_MISMATCH`), and records
  separate `capturedAt` and `observedAt` timestamps.
  - `capture compare` pages bounded chunk result summaries via
    `rounds.compare_inputs`, binds all pages to one `observationFingerprint`
    (rejecting mid-capture changes with `MIXED_OBSERVATION`), and stores both
    signed evaluation manifests and chunk summaries alongside the report.
  - `research reproduce <ID>` runs completely offline, verifies SHA-256
    integrity, re-runs `completedEvaluation`, `compatibleEvaluations`, and
    `pairedEvaluationReport` (`ui/src/evaluation_pairs.js`), and asserts exact
    equality to the saved aggregate (matched population, direction, method,
    95% Student-*t* intervals, and right-censored cap counts), failing with
    `REPRODUCTION_MISMATCH`, `ARCHIVE_CORRUPT`, or `ARCHIVE_INCOMPLETE` on
    tampering or missing files.
- **Preservation & source limitations:** Each evidence reference includes
  `preservation` (`status: "preserved" | "partial" | "unavailable"`,
  `preservedArtifacts`, `unavailableRecordings`, `liveReplayDependencies`).
  Archived replay decision windows and bounded analysis findings remain readable
  after live caches are pruned or replaced, while unavailable recordings are
  explicitly labeled with their capture-time reason. A preserved decision window
  does not archive full model/engine binaries or guarantee full replay
  reconstruction after an engine change (the separate `web/checkpoint_archive.mjs`
  format covers bundled checkpoint bytes). Reading prior-engine archives never
  hydrates a current browser replica or supplies a launch/extension checkpoint.

#### Durable Round Watches & Follow-Up Decisions (`spire watches`, `spire events`)

Create daemon-owned watches in `<state-dir>/watches-state.json` (scoped to
`origin`, `room`, `admin`, and `engineVersion`) so round monitoring survives
client disconnects and daemon restarts without changing swarm lifecycle state:

```sh
./swarm/bin/spire watches create SERIES ROUND [--watch-id ID] [--poll-interval-ms 1000] [--timeout-ms 300000] [--stall-ms 30000] [--state-dir /tmp/spire-obs] [--json]
./swarm/bin/spire watches list [--status active|completed|stalled|paused|canceled|timed_out|watch_canceled] [--series-id SERIES] [--limit 50] [--state-dir /tmp/spire-obs] [--json]
./swarm/bin/spire watches show WATCH_ID [--state-dir /tmp/spire-obs] [--json]
./swarm/bin/spire watches cancel WATCH_ID [--reason "..."] [--state-dir /tmp/spire-obs] [--json]
./swarm/bin/spire events list [--watch-id ID] [--status pending|decided|executed|uncertain] [--kind KIND] [--actionable-only] [--pending-only] [--limit 50] [--state-dir /tmp/spire-obs] [--json]
./swarm/bin/spire events decide EVENT_ID --action recommend|acknowledge|dismiss [--watch-id ID] [--summary "..."] [--input recommendation.json] [--consumer-id ID] [--state-dir /tmp/spire-obs] [--json]
```

- **Restart, reconnect & disconnect semantics:** Active watches reload with
  their original scope and `deadlineAt` after `spire swarm reconnect` or a
  daemon restart. Each poll honors `deadlineAt` before starting or accepting a
  response and bounds the query to the remaining time; once expired, the watch
  emits `watch_timeout` with its last timely progress rather than accepting a
  late completion. Disconnected or daemon-stopped periods never establish a
  stall or completed work: daemon recovery and reconnect reset the connected
  stall clock while retaining `deadlineAt` and last timely evidence, so stall
  detection resumes from fresh connected progress observations only.
- **Deduplicated events & budget rejections:** Watches persist one event per
  terminal transition (`round_completed`, `round_stalled`, `round_paused`,
  `round_canceled`, `watch_timeout`), and controller `BUDGET_EXCEEDED`
  rejections persist one `budget_rejected` event keyed by `requestId` without
  retrying in a loop. `events decide` allows at most one decision per
  actionable event (replaying an identical decision is idempotent; a
  conflicting second decision fails with `DECISION_EXISTS`).
- **Explicit unattended follow-up launch & recovery:** Interactive mode is the
  default and publishes nothing to the swarm. To allow a bounded follow-up
  launch on a controller daemon after a `round_completed` event, opt in
  explicitly on the watch with a bounded `followUpBudget` JSON file
  (`{ "maxRounds", "maxRunsPerRound", "maxTotalRuns", "maxSimulations" }`
  within controller limits):

  ```sh
  ./swarm/bin/spire watches create SERIES ROUND --mode unattended --unattended-opt-in --budget-file followup-budget.json --state-dir /tmp/spire-ctrl --json
  ./swarm/bin/spire events decide EVENT_ID --watch-id WATCH_ID --action launch --config followup.json --summary "..." --state-dir /tmp/spire-ctrl --json
  ```

  The daemon persists the decision and deterministic `launchRequestId`
  (`followup-<hash>`) before invoking the existing controller launch path (no
  new signing path). If a launch receipt is lost or uncertain, the event and
  decision are exposed with `uncertain` state (`DECISION_EXECUTION_UNCERTAIN`).
  To recover without risking a duplicate launch, inspect `spire events list`
  and re-run the exact same `spire events decide` command (which reconciles
  through the same `launchRequestId`).

#### Local MCP Server (`spire mcp serve`)

Expose the same daemon IPC operations, report envelopes, bounds, and offline
archive services over local stdio JSON-RPC 2.0 without booting a second browser
or spawning per-call CLI subprocesses:

```sh
./swarm/bin/spire mcp serve --state-dir /tmp/spire-obs --archive-dir /tmp/spire-archive
```

- **Read-only by default:** Exposes `swarm_status`, `experiments_list`,
  `experiments_show`, `experiments_behavior`, `experiments_preview`,
  `rounds_compare`, `rounds_replay`, `rounds_analyze`, `rounds_progress`,
  `rounds_wait`, `watches_create`, `watches_list`, `watches_show`,
  `watches_cancel`, `events_list`, `events_decide` (interactive only), and
  offline `research_list`, `research_show`, and `research_reproduce`.
- **Optional controller tools:** Pass `--enable-controller` when pointing at a
  designated controller daemon to additionally expose `experiments_launch`,
  `experiments_extend`, `experiments_pause`, `experiments_resume`, and
  unattended follow-up execution. All mutations still enforce daemon
  authorization, observer-mode rejection (`OBSERVER_MODE`), workload budgets,
  request IDs, and reconciliation. Key provisioning, daemon start/stop, raw
  browser evaluation, invitations, cache clearing, cancellation, and final
  panels remain off MCP.
- **Example MCP client configuration:**

  ```json
  {
    "mcpServers": {
      "spire-swarm": {
        "command": "/path/to/sts-optimizer/swarm/bin/spire",
        "args": [
          "mcp",
          "serve",
          "--state-dir",
          "/tmp/spire-obs",
          "--archive-dir",
          "/tmp/spire-archive"
        ]
      }
    }
  }
  ```

#### Repeatable offline research review fixture

To generate a self-contained offline archive (paired comparison with capped and
uncapped outcomes, training behavior rollups, one preserved replay window, and
one known missing recording) and remove the live daemon state/profile so only
the archive remains:

```sh
cd swarm
node web/research_review_fixture.mjs --skip-build --dir /tmp/spire-research-review
```

Then evaluate a fresh agent conversation with:

> Inspect the offline research archive at `/tmp/spire-research-review/archive` using only `./swarm/bin/spire research` commands (no live daemon or browser cache exists). Recover the investigation's hypothesis, controls, provenance, and code/engine revisions; identify which archived evidence supports or limits the conclusion (including capped outcomes, preserved replay windows, and unavailable recordings); and reproduce the captured paired comparison offline to confirm it matches the saved aggregate.

#### Repeatable three-series review fixture

To expose the local signed three-series fixture (`series-alpha-regression` with
a Round 2 → Round 3 held-out regression and reserved final panel,
`series-beta-sparse` with a round gap, missing training report, partial eval,
and incompatible eval, `series-gamma-noeval` with `eval_runs: 0` and resume
provenance, plus older `series-delta-older`) to an independent reviewer:

```sh
cd swarm
node web/report_fixture_server.mjs --skip-build --dir /tmp/spire-review-fixture
```

The command prints ready-to-run `spire swarm start` and report commands pointing
at `/tmp/spire-review-fixture/observer.json` and `/tmp/spire-review-fixture/state`.
Once the observer daemon is started and synced (`spire swarm status --state-dir /tmp/spire-review-fixture/state --json`),
a separate fresh agent conversation can be evaluated with:

> Review the last three observed experiments, investigate any regressions, and recommend the next run. Use only the spire CLI. Cite the series IDs and rounds you rely on, keep training and held-out evidence distinct, and explain what missing or capped evidence lets you conclude.

## Verification

Run from `swarm/` (headless suites require local Chrome or Chromium; set
`CHROME_BIN` or pass `--chrome PATH` if not in the default macOS/PATH location):

```sh
node web/build_deploy.mjs
MIX_OS_CONCURRENCY_LOCK=0 mix test
MIX_OS_CONCURRENCY_LOCK=0 mix format --check-formatted
node --test signaling/*.test.mjs web/*.test.mjs ui/src/*.test.js cli/*.test.mjs
node web/observer_test.mjs --headless --skip-build
node web/observer_daemon_test.mjs --headless --skip-build
node web/paired_report_test.mjs --headless --skip-build
node web/report_cli_test.mjs --headless --skip-build
node web/behavior_cli_test.mjs --headless --skip-build
node web/replay_cli_test.mjs --headless --skip-build
node web/research_cli_test.mjs --headless --skip-build
node web/preview_cli_test.mjs --headless --skip-build
node web/ownership_fixture_test.mjs --headless --skip-build
node web/controller_launch_test.mjs --headless --skip-build
node web/controller_lifecycle_test.mjs --headless --skip-build
node web/learner_recovery_test.mjs --headless --skip-build
node web/distributed_gradient_test.mjs --headless --skip-build
node web/mcp_cli_parity_test.mjs --headless --skip-build
node web/watch_decision_test.mjs --headless --skip-build
node web/control_test.mjs --headless --skip-build
node web/swarm_workspace_test.mjs --headless --skip-build
node web/resilience_test.mjs --headless --skip-build
node web/mesh_endurance_test.mjs --headless
node web/compute_endurance_test.mjs --headless --skip-build
node web/campaign_learn_test.mjs --headless --skip-build
node web/train_worker_webgpu_test.mjs --headless --skip-build
```

The Tactical WebGPU integration test requires a hardware WebGPU adapter.
Set `SWARM_WORKSPACE_ARTIFACTS` to capture desktop, tablet, and phone
views of a live campaign with independent contributors.

### Tactical WebGPU benchmark

Save a workload with `web/training_memory_bench.mjs --workload-output PATH`.
Run the Tactical-only comparison in Chrome with a hardware WebGPU adapter
and localhost access. Pass each saved workload as a positional argument.

```sh
node web/tactical_webgpu_bench.mjs --output /tmp/tactical-webgpu.json \
  /path/to/width-16-workload.json /path/to/width-64-workload.json
```

The three backends use the same starting Tactical weights, Adam state,
minibatch order, and loss passes. The report times updates, diagnostics,
and total fit. It also records WebGPU packing, CPU-side submission, and
checkpoint readback. `--check` runs the first-minibatch loss, gradient, and
Adam comparison without fitting the complete workload.

For a fixed-data comparison at matched wall time, pass one saved workload
with `--budget-ms` and `--checkpoint-dir`. Both arms spend that budget on
Tactical updates. The fit leaves loss diagnostics outside the budget and
saves the original Strategic checkpoint alongside each Tactical result.
Use `--updates COUNT` in place of `--budget-ms` to match the number and
order of minibatches. `--backend fourWorkers` or `--backend webgpu` runs
only the selected arm when the other checkpoint is already available.
Score the two checkpoints and the original model on the same held-out seeds
with `web/tactical_heldout_bench.mjs WORKLOAD CPU_CHECKPOINT GPU_CHECKPOINT`.
The evaluator requires a local simulator WASM build and rejects seeds that
overlap the workload.

Use `web/tactical_self_play_bench.mjs --output DIR WORKLOAD CHECKPOINT` to
include fresh rollouts in the budget. Each completed cohort uses the same
number of campaign seeds and three Tactical passes, then supplies the model
for the next cohort. Strategic stays fixed. The benchmark retains the last
checkpoint each backend completed within `--budget-ms`. Evaluate those
checkpoints with the generated `evaluation-source.json` and a disjoint
seed range. `--matched-webgpu` or `--matched-cpu` adds an earlier checkpoint
from a faster arm to the same evaluation panel.

For a WebGPU schedule sweep, pass `--schedules FILE` to the self-play
benchmark. The JSON file specifies `rounds`, `updatesPerRound`, and an array
of `schedules` with `name`, `learningRate`, and `replayRounds`. Each arm
collects fresh cohorts and takes the same number of updates per cohort.
To evaluate named checkpoints, pass one workload and repeat
`--checkpoint NAME=PATH` to the held-out benchmark. Set `--reference NAME`
to compute paired differences against a named arm instead of the start.

### Replay snapshots

Floor records contain the chosen route, room decisions, and before/after HP
and gold. Combat traces provide opening hands, early-turn enemy snapshots
(including applicable die-lock updates), ordered actions with explicit card
targets where present, and HP and Block across enemy phases where recorded.
The inspector labels each snapshot by its timing. The replay does not carry
per-action board state, changing hands, historical inventories, or alternate
map branches. Card type and printed cost come from the structured catalog.
Only the run summary includes the complete final deck and relics.

### Training behavior

Completed rounds use the signed result summaries and compact
`analytics_revision` rollups. Both remain useful after individual recordings
leave the replay window. The chart names the included rounds and shows the
numerator, denominator, and loaded-round coverage. The early window gets the
extra round when the selected range has an odd number of rounds. Windows sum
counts before dividing. A missing round stays in its original window, and
the chart leaves gaps for missing or zero-denominator observations. Trends
follow one series at a time. Detailed records aggregate the loaded rounds
under the Ascension, series, and character filters.

| Measure | Definition |
| --- | --- |
| Mean floors and win rate | Floors cleared or run wins divided by runs. |
| Act II and III reach | Runs reaching the act divided by runs with complete result summaries. |
| Combat survival, exit HP, and deck size | Wins, exit HP, or starting deck size summed over completed combats and divided by completed combats. |
| Reward acceptance and skipping | Recorded card claims or skips divided by the sum of the summary's recorded claims and skips, including supported card packs. |
| Card selection and upgrades | Selections divided by individual card offers. Offers include reward and other packs and merchant stock. Upgrade totals are observed counts, also available per run. |
| Campfire decisions | Upgrades or rests divided by recorded rests plus upgrades. Other campfire actions are outside this denominator. |
| Elites | Entries per run and wins per elite entry. |
| Merchant | Purchases or removals divided by runs. |
| Relics | Recorded acquisitions excluding starting relics. |
| Run-ending encounters and events | Attributed losses divided by all losses in the loaded rollups with complete result coverage. Capped runs are outside this denominator. |

A card can contribute more than one pick per run. Its associated outcomes are
weighted by picks. Discovery uses a minimum of three offers and applies the
researcher's higher minimum when set. Selection-change discovery requires
that minimum in each window. The rollups do not retain general room visits or
attempt counts for individual encounters, so the share of losses attributed
to an encounter provides no estimate of its loss rate.

### Paired evaluation

Comparison opens on the latest compatible completed rounds. Pick any two
eligible rounds or swap baseline and comparison. The aggregates use the same
seed and character pairs on both sides. Rate changes are in percentage points.
The distribution and seed filters use the difference in floors cleared.

Floor uncertainty reports the mean paired floor difference (comparison minus
baseline), the number of matched pairs, and a deterministic two-sided 95%
paired Student-*t* confidence interval
($\bar{\Delta} \pm t_{0.975,\,n-1} \cdot s_\Delta / \sqrt{n}$) overall and by
character. The interval assumes matched seeds are independent draws from the
held-out population and that the mean difference is approximately normal
(approximate for discrete or skewed floor counts, especially at small $n$).
No interval is reported when fewer than two matched pairs are available
($n < 2$, $\mathrm{df} < 1$); identical outcomes across $n \ge 2$ pairs yield a
zero-width interval. Capped runs are counted separately for baseline,
comparison, and affected pairs and remain included in the floor mean and
confidence interval at their recorded truncation floors (right-censored lower
bound). Both the Compare Rounds view and its JSON/Markdown exports use the same
calculation over persisted evaluation results, including both evaluation
manifests, matched seed/character rows with per-side floors and cap status, and
the interval method metadata, so the report remains available after individual
replays leave the replay window.

Comparative playback groups records by act and floor and preserves repeated
visits in order. It uses recorded room and encounter identity where available.
Within corresponding rooms, it aligns recorded turn numbers and anchors
actions on structured card, choice, and target information. Each timeline
position points back to the individual Run Inspector cursors. Different rooms
can be inspected independently and playback holds a side when its recorded
actions end. The first, previous, and next difference controls navigate
changes in recorded observations, choices, resources, and outcomes.

Use Left and Right to step through the comparison, Shift with either arrow
for turn or room boundaries, Page Up and Page Down for floors, Home to
restart, and Space to play or pause. On narrower screens, switch the detailed
scene between rounds while both outcomes stay visible. The replay only loads
the selected seed pair. Compact results remain available after detailed
experience leaves the replay window.

Select **Analyze replay differences** to reconstruct the recordings within the
current character and round scope. Analysis requests one recording at a time
through the existing serialized playback worker. It retains compact findings
and discards the traces after processing each pair. Cancel, open an individual
recording, or change the scope to stop the current pass. Retry preserves
previously analyzed seeds. Coverage distinguishes recordings outside the
window, unavailable records, and reconstruction failures.

Patterns count eligible aligned opportunities, including unchanged ones,
and report the number of distinct affected seeds. Each occurrence names the
seed, character, floor, and repeat visit where applicable. Opening it jumps
to that beat in comparative playback. Example controls step between matching
occurrences. Close playback to return to the finding and round scope.

Recorded patterns include room destinations and types, combat outcomes and
turn counts, floor entry and exit HP, net floor HP, enemy-phase HP changes,
opening hands, opening cards and unambiguous targets, campfire decisions,
and revealed card offers and responses. Net floor HP can include room
effects after combat. Card reward decisions require matching visible offers.
Combat opening decisions require matching recorded snapshots, which cover
only part of the agent's observations. Campfire patterns count the recorded
rest or upgrade decisions without asserting identical legal options. Target
comparisons require unique recorded enemy identities within the snapshots.
The recordings do not establish alternate paths, full action availability,
or causal effects after trajectories diverge.

The campaign Chrome suite generates three training rounds and held-out
evaluations with 16 matched seeds. It checks explicit analysis, cancellation,
partial coverage and retry, evidence navigation, and comparative playback.
Set `SWARM_COMPARISON_ARTIFACTS` to capture both themes at desktop, tablet,
and phone sizes. Unit tests cover weighted training windows, repeated rooms,
ambiguous or incomplete observations, and directional reversal.

## Alternatives set aside

- Keep result metadata in ETS and stream bounded catch-up batches. Copying
  whole result maps between OTP processes and sending catch-up in a single
  batch exhausted Popcorn linear memory. A higher ceiling alone still failed
  during sustained runs with repeated catch-up.
- Keep replay frames packed and expand mechanics tensors one frame at a time.
  Eager tensor expansion duplicated the same tokens across frames, and keeping
  decoded JavaScript frames still carried substantial heap overhead.
- Keep forced-action Tactical rows for value learning. Filtering shortened
  fixed-epoch fitting, but the trained-checkpoint trials gave no clear value
  benefit and had too little later-act coverage to justify changing production.
- Keep serial Tactical updates in production. Local gradient sharding reduced
  fit time, but the four-shard result at batch size 16 cleared fewer floors on
  the small paired panel. Compare closed-loop play at equal wall time before
  adopting it.

## Future Roadmap

- **Cooperative Multiplayer (2–4 Players):** Extend the simulator, unified
  parameter-shared models, and swarm self-play/inspector to cooperative 2–4
  player board-game runs.
- **Cross-browser determinism:** Compare canonical experience and transport
  hashes for repeated self-play across browser engines.
