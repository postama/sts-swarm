# Swarm Controller Ownership Decision Record (02A → 02B)

**Status:** Decided for Milestone 2B implementation.  
**Scope:** One designated admin controller per `(origin, room, adminPublicKey, engineVersion)` scope.

## Decision

Use **one designated persistent admin controller profile** per `(origin, room, adminPublicKey, engineVersion)` scope, owned by a dedicated local controller daemon (enabled explicitly in 02B). Keep the default observer daemon, observer config, and `/observer.html` permanently verification-only.

All other interactive dashboards in that scope operate as **verification-only monitors** (without the admin private key in `localStorage`) or **compute contributors**. Do not run a second unrestricted admin session in the same scope.

## Traced Existing Signing and Advancement Paths (Verified)

All write authority in the browser swarm flows from `credentials` (the room's Ed25519 private key) loaded by `ui/src/authority.js` (`roomCredentials`, stored in `localStorage` under `spire-admin:${origin}/${room}`):

1. **Session flags (`ui/src/session.js`):** `can_sign = !observer && Boolean(credentials)`. Non-observer sessions boot `SpireSwarm.Session` with `auto_tick: true`. Automatic progression runs even with **zero rollout workers** (`workers === 0`).
2. **Training, eval, and next-round manifests (`lib/spire_swarm/session.ex` → `ui/src/session.js`):** On each 1-second tick, `maybe_advance_or_prepare` emits `session_advance` when `can_sign` is true and a non-canceled, non-superseded training manifest has all chunks complete. `advance(run)` trains in a pinned worker, signs and broadcasts the `training` report, then signs and broadcasts the round's `eval` manifest (if `eval_runs > 0`) and next-round `train` manifest (if `round < rounds`).
3. **Chunk reissue (`lib/spire_swarm/session.ex` → `ui/src/session.js`):** When `can_sign` is true and an experience blob is missing past the deadline/prefetch failure, `maybe_reissue_missing` emits `session_reissue`. `handleReissueChunk` signs and broadcasts a `lifecycle` update (`revision + 1`, `reissue_chunks`).
4. **Final-panel reconciliation (`ui/src/session.js`):** On connect, `reconcileFinalComparisons()` inspects `localStore.loadFinalPanels()` and, if `!observer && credentials`, signs and publishes missing `final:baseline` / `final:candidate` evaluation manifests.
5. **Interactive admin actions (`ui/src/session.js`):** `launch`, `extendSeries`, `lifecycle` (pause/resume/cancel), `reserveFinalPanel`, `startFinalComparison`, and `invite` all require `!observer && credentials`.

## Why an Unrestricted Second Admin Is Unsafe (Verified)

`signAdmin` in `web/protocol.mjs` stamps `created_at: Date.now()` on manifests and `completed_at: Date.now()` on training reports before signing. If two independent browser profiles or two devices hold the same Ed25519 private key for the same scope:

- Both have `can_sign: true` and independently run 1-second `SpireSwarm.Session` ticks.
- Under concurrency or temporary partition, both sign the same transition (`eval` manifest, next-round `train` manifest, `training` report, or `lifecycle` revision) with distinct timestamps and signatures.
- `ManifestState.acceptTraining` rejects a second training report with a different signature (`Conflicting training report`), and peers observe divergent signed manifests or colliding lifecycle revisions.

## Operator Topology and Coexistence

| Role | Entry Point / Config | Key Material | `canSign` | `workers` | Behavior |
| --- | --- | --- | --- | --- | --- |
| **Designated controller** (02B) | Dedicated persistent Chrome `profileDir` owned by controller daemon | Holds the room's Ed25519 private key in profile `localStorage` | `true` | `0` (default) | Sole signer for launches, training reports, eval/next-round advancement, chunk reissue, and lifecycle updates |
| **Coexisting monitor** | `/control.html?room=<room>&admin=<pubHex>&invite=<token>` | Public key pin + invite only (no private key in `localStorage`) | `false` | `0` | Read-only live dashboard: observes series, comparisons, insights, and replays without competing |
| **Compute contributor** | `/control.html?mode=worker&room=<room>&admin=<pubHex>&invite=<token>` | Public key pin + invite only | `false` | `>= 1` | Runs Web Worker self-play/eval rollouts without signing authority |
| **CLI observer** (02A) | `/observer.html` via `spire swarm start` | Public key pin + `inviteFile` only; ignores `localStorage` backups | `false` | `0` | Verification-only headless replica for status, reports, comparisons, and launch previews |

## Guarantees vs. Key-Provisioning Boundaries

**Guaranteed by code (verified in 02A):**
- Exclusive single-process local ownership of `(stateDir, canonical profileDir)` via `daemon.lock` and `<profileDir>/.spire-observer.lock` (`cli/daemon.test.mjs`).
- `/observer.html` and observer daemon configs are permanently verification-only (`web/observer_test.mjs`, `web/preview_cli_test.mjs`).
- Verification-only monitors on `/control.html` never sign or advance completed rounds (`web/ownership_fixture_test.mjs`).
- A designated zero-rollout admin advances completed training rounds to missing evaluation manifests, coexisting monitors observe the signed record, and restarting the same persistent controller profile restores IndexedDB state without duplicating the signed transition (`web/ownership_fixture_test.mjs`).

**Relies on operational key provisioning (not enforceable by local locks):**
- Chrome profile locks and local daemon locks only coordinate processes sharing the same local profile path. They **cannot** fence another browser profile on the same host or an independent device that possesses a copy of the same Ed25519 private key.
- Operators must provision the admin private key **only** in the single designated controller profile, keep exported backups offline, and configure any additional dashboards in that scope as verification-only monitors (`?room=...&admin=<pubHex>&invite=<token>` without importing the private key).

## Proposed 02B Enforcement and Recovery

The following controls are **proposed for 02B** (not yet active in 02A, which adds no write IPC commands):

1. **Launch-time authorization & durable intent:**
   - The controller daemon requires an explicit controller config/mode (separate from observer configs) and enforces configured workload budgets (rounds, runs, simulations, concurrent active series).
   - Before signing, the controller revalidates the launch proposal against the live replica (re-checking seed disjointness, ancestor overlaps, and verifying checkpoint bytes are locally available or retrievable).
   - Before invoking browser signing, the controller persists `{ requestId, seriesId, configHash, status: "pending" }` to its local state journal so retries reconcile against the replica instead of duplicating launches.
2. **Automatic follow-on authorization (`authorizedSeries`):**
   - The controller persists an `authorizedSeries` set in local controller state (populated on controller-initiated launches or explicit operator adoption) and configures the session / `SpireSwarm.Session` with that set before enabling automatic progression.
   - Automatic `session_advance` (training reports, eval manifests, next-round manifests), `session_reissue`, and `reconcileFinalComparisons` only execute for series in `authorizedSeries`.
   - **Existing signed series outside `authorizedSeries`** remain visible for observation, reporting, and comparison, but are never auto-trained, auto-advanced, or reissued by the controller unless explicitly authorized.
3. **Controller recovery:**
   - On restart, the controller acquires its exclusive state and profile locks, loads persisted `authorizedSeries` and any pending launch request records, restores the IndexedDB replica, and reconnects to the relay.
   - Any `pending` launch request is reconciled against the restored/synced replica (matching `seriesId`) before deciding whether to mark it completed or safe to retry.
   - Automatic progression (`auto_tick` for `authorizedSeries`) is enabled only after `authorizedSeries` and the replica are loaded, preventing duplicate signed transitions or unauthorized advancement of pre-existing series.
