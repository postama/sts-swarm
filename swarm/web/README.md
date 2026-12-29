# Swarm Browser Runtime, Protocol & Trainers (`swarm/web/`)

Browser Web Workers, `spire_wasm` rollout/inference execution, Transformer
trainers (Tactical WebGPU/CPU and Strategic CPU), WebRTC mesh/blob adapters,
IndexedDB persistence, build/dev scripts, and Chrome integration tests and
benchmarks.

## Training Execution & Distributed Gradient Offload

Full-Run Self-Play trains Tactical (combat MCTS) and Strategic (full-run
PPO-Clip + GAE) models in Web Workers. Tactical uses hardware WebGPU when
available and deterministic CPU training otherwise. Strategic uses CPU
training. Both Tactical backends use the same `SWC2` format for weights and
Adam state. Training can produce different floating-point values across
backends. Peers store training artifacts locally in IndexedDB.

OTP `Session` schedules training once the replay window is complete and the
input checkpoint is ready. A failed trainer worker retries with backoff. The
browser stores the signed report under the parent manifest ID in its durable
outbox before applying it. After reload, a pending report can be applied with
the original signature. A report already present in the replica skips training.

When a compute peer is ready, the Tactical CPU trainer can send one minibatch
at a time through the same scheduler slots and leases as self-play. A signed,
short-lived batch pins the parent lifecycle revision and the input blob. The
remote worker returns the accumulated gradient; the learner applies Adam
locally in minibatch order. Training continues locally if offload expires or
returns unusable data. Gradient batches and their data are transient.

## Protocol, Persistence & Browser Model

- **Strict `engine_version` isolation:** A compile-time SHA-256 fingerprint
  ([engine_version.ex](../lib/spire_swarm/engine_version.ex)) covers `sim/`
  (`spire_core`, `spire_wasm`, `board_game_catalog.json`), OTP control modules
  (`swarm/lib/spire_swarm/*.ex`), and all browser model/schema/trainer/experience
  `.mjs`/`.wasm`/`.wgsl` files—excluding Svelte UI and signaling. Peers reject
  mismatched `engine_version` handshakes before sync, and IndexedDB `v5`
  (`spire-swarm`) scopes records by `[room, publicHex, engine_version]` and
  prunes superseded engines on load. Changes to rollouts, search, or manifest
  validation start a new scope for browser peers and cached experiments.
- **`spire_wasm` campaign rollouts:** One Rust WASM call runs the full Acts I–III
  campaign with in-WASM Float32 inference. JavaScript gzips the returned episode
  JSON, and the Run Inspector verifies playback against the exact uncompressed
  record through `playback_campaign` / `run_campaign`.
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
- **Encode-Board-Once Float32 campaign model (`SWC2`):** Recorded campaign
  episode frames are compact JSON (`[board, actor_slots, candidates]`) with a
  shared per-episode mechanics-token dictionary. `experience_inputs.mjs`
  materializes them as in-memory tensors; sparse action joins are also in-memory
  model data. Feature/tensor widths, `PAD=0`/`UNK=1`, and vocabulary generation
  stay aligned with Rust. `SWC2` bundles Strategic and Tactical `STW2` weights
  and Adam state. Both models use pre-RMSNorm board attention and
  catalog-generated 4-character vocabularies, and share the experiment's
  configured `(width, heads, layers)` architecture (default width `16`, `2`
  heads, `1` layer, learning rate `0.003`). The checked-in `strategic_exla/`
  reference fixture remains width `12`. Tactical uses pure AlphaZero MCTS;
  Strategic uses PPO-Clip
  (`ε = 0.2`, importance ratio capped at `10`), undiscounted GAE
  (`γ = 1.0, λ = 0.95`), and global L2 gradient clipping (`maxNorm = 5.0`) with
  atomic Float32 Adam updates.
- **Round-rollup analytics (`analytics_revision`):** Each campaign training
  report pins the SHA-256 of a canonical sorted-key JSON rollup (`O(catalog)`
  size per round, independent of run count) served over WebRTC via `PeerBlobs`.

## Tactical WebGPU Benchmark

Save a workload with `web/training_memory_bench.mjs --workload-output PATH`.
Run the Tactical-only comparison in Chrome with a hardware WebGPU adapter and
localhost access. Pass each saved workload as a positional argument (from
`swarm/`):

```sh
node web/tactical_webgpu_bench.mjs --output /tmp/tactical-webgpu.json \
  /path/to/width-16-workload.json /path/to/width-64-workload.json
```

The benchmark decodes saved chunks through the live trainer's
`assembleCampaignExamples` and runs every backend through
`fitTacticalSchedule`, so replay-window and target validation, minibatch order,
and update scheduling match live training. The default matched-work report
shows complete three-epoch fits (initial and per-epoch diagnostics) separately
from update-only fits for `serial`, `fourWorkers`, and `webgpu`, with each pair
starting from identical model and Adam state. Both timings include setup,
updates, diagnostics where enabled, checkpoint readback, and total time; the
report checks step and checkpoint parity within each pair and initial-loss
agreement across backends. `--check` was removed; GPU gradient and Adam parity
checks live in `web/train_worker_webgpu_test.mjs`.

Use `--checkpoint-dir DIR` with exactly one workload in the default matched-work
run to save all three checkpoints for `web/tactical_heldout_bench.mjs`. For a fixed-data budget, pass
one workload with `--budget-ms` or `--updates COUNT`; both run update-only fits
and save checkpoints. `--backend fourWorkers` or `--backend webgpu` selects one
limited-fit arm, while omitting it runs both. Score saved checkpoints on paired
held-out seeds with `web/tactical_heldout_bench.mjs`; the evaluator requires a
local simulator WASM build and rejects seeds that overlap the workload.

Use `web/tactical_self_play_bench.mjs --output DIR WORKLOAD CHECKPOINT` to
include fresh rollouts in the budget. Each completed cohort uses the same
number of campaign seeds and three Tactical passes, then supplies the model for
the next cohort. Strategic stays fixed. The benchmark retains the last
checkpoint each backend completed within `--budget-ms`. Evaluate those
checkpoints with the generated `evaluation-source.json` and a disjoint seed
range. `--matched-webgpu` or `--matched-cpu` adds an earlier checkpoint from a
faster arm to the same evaluation panel.

For a WebGPU schedule sweep, pass `--schedules FILE` to the self-play
benchmark. The JSON file specifies `rounds`, `updatesPerRound`, and an array of
`schedules` with `name`, `learningRate`, and `replayRounds`. Each arm collects
fresh cohorts and takes the same number of updates per cohort. To evaluate
named checkpoints, pass one workload and repeat `--checkpoint NAME=PATH` to the
held-out benchmark. Set `--reference NAME` to compute paired differences
against a named arm instead of the start.

## Alternatives Set Aside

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
