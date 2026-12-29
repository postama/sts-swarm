# `spire` CLI, Headless Observer/Controller Daemons & MCP (`swarm/cli/`)

Repo-local CLI (`swarm/bin/spire`) managing a detached Node daemon over a
persistent headless Chrome profile (`/observer.html` or `/controller.html`),
plus offline research archives, durable round watches, and a local stdio MCP
server.

## Headless Read-Only Observer

`/observer.html` is a dedicated browser entry point for a local research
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

## Persistent Observer Daemon & `spire` CLI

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
  caches `/observer.html`, observer assets, `/engine-version.json`, and the
  pinned `/engine/<engine_version>/control_vm.mjs` plus Popcorn assets under
  `/engine/<engine_version>/out/`), stopping and restarting against the same
  origin and engine pin restores cached IndexedDB coverage
  (`state: "cached_offline"`) even when both the app host and relay are
  unreachable. The control VM verifies its booted `status.engine_version`
  before pruning IndexedDB records or joining the mesh.
- **Crash recovery:** Profile ownership is enforced on the canonical resolved
  profile path (including symlinks). If a daemon crashes and leaves a stale lock
  or dead socket, `start`, recovery, and `stop` share one exclusive state-lock
  ownership path: the process probes the socket and verifies the recorded PID,
  reclaims the stale lock inode, and removes a stale socket only after holding
  exclusive ownership of the state lock—never deleting a live socket or
  terminating a foreign process. A normal `stop` closes the observer, waits for
  Chrome to exit, removes `run/d.sock` and locks, and preserves the profile for
  future starts.

## Read-Only Experiment Reports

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

### Read-Only Launch Preview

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
  "evalStartSeed": 1000000
}
```

Fresh launches default to width `16`, layers `1`, heads `2`, learning rate
`0.003`, `4` simulations, character `"all"`, ascension `0`, `3` rounds,
`8` training runs per round, and `8` held-out eval runs per round. Protocol v3
fixes the workload to campaign self-play, chunk size `1`, and replay windows of
`1` Strategic and `3` Tactical rounds.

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

### Ordering, Behavior Rollups, Replay & Regression Triage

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

## Designated Controller Daemon & Bounded Launch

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

## Local Research History & Evidence Archive (`spire research`)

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
  reconstruction after an engine change. Reading prior-engine archives never
  hydrates a current browser replica or supplies a launch/extension checkpoint.

## Durable Round Watches & Follow-Up Decisions (`spire watches`, `spire events`)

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

## Local MCP Server (`spire mcp serve`)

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

## Repeatable Review Fixtures

### Offline Research Review Fixture

Generate a self-contained offline archive (paired comparison with capped and
uncapped outcomes, training behavior rollups, one preserved replay window, and
one known missing recording) and remove the live daemon state/profile so only
the archive remains (from `swarm/`):

```sh
node web/research_review_fixture.mjs --skip-build --dir /tmp/spire-research-review
```

Then evaluate a fresh agent conversation with:

> Inspect the offline research archive at `/tmp/spire-research-review/archive` using only `./swarm/bin/spire research` commands (no live daemon or browser cache exists). Recover the investigation's hypothesis, controls, provenance, and code/engine revisions; identify which archived evidence supports or limits the conclusion (including capped outcomes, preserved replay windows, and unavailable recordings); and reproduce the captured paired comparison offline to confirm it matches the saved aggregate.

### Three-Series Review Fixture

Expose the local signed three-series fixture (`series-alpha-regression` with
a Round 2 → Round 3 held-out regression and reserved final panel,
`series-beta-sparse` with a round gap, missing training report, partial eval,
and incompatible eval, `series-gamma-noeval` with `eval_runs: 0` and resume
provenance, plus older `series-delta-older`) to an independent reviewer (from
`swarm/`):

```sh
node web/report_fixture_server.mjs --skip-build --dir /tmp/spire-review-fixture
```

The command prints ready-to-run `spire swarm start` and report commands pointing
at `/tmp/spire-review-fixture/observer.json` and `/tmp/spire-review-fixture/state`.
Once the observer daemon is started and synced (`spire swarm status --state-dir /tmp/spire-review-fixture/state --json`),
a separate fresh agent conversation can be evaluated with:

> Review the last three observed experiments, investigate any regressions, and recommend the next run. Use only the spire CLI. Cite the series IDs and rounds you rely on, keep training and held-out evidence distinct, and explain what missing or capped evidence lets you conclude.
