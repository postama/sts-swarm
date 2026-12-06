# Decentralized BEAM Compute Swarm — Architecture & Planning Brief

> **Status:** Future architecture brief and planning guide.
> **Sequencing decision:** Build local Elixir representation learning and training first (per [PROJECT_SPEC.md](../PROJECT_SPEC.md)), while designing clean boundaries now so decentralized browser/BEAM compute can plug in cleanly later.

---

## 1. Overview & Strategic Sequencing

This document defines the architecture brief for a decentralized, peer-to-peer computation platform using **Elixir, the BEAM, and Popcorn (BEAM/OTP compiled to WebAssembly)**.

The target workload is the existing Elixir rules engine (`:spire`) for **Slay the Spire: The Board Game**, used for deterministic simulation, search, and eventually reinforcement-learning experiments.

### Ultimate user experience

> I open a website on my computer, and my browser joins a compute swarm contributing meaningful CPU resources. Other people can open the same URL and join. I can observe the network and launch experiments from my phone. If I shut down the machine that originally started an experiment, the remaining workers continue.

### Local-first, distributed-ready sequencing

Per [PROJECT_SPEC.md](../PROJECT_SPEC.md), simulator correctness and representation quality come before large-scale distributed RL:

1. **Build local training first (Phase 0):** Implement the shared structured mechanics encoder and an initial local tactical (combat) policy/value + MCTS pipeline in Elixir on native BEAM. Establish real local baselines and throughput numbers before investing in distributed infrastructure.
2. **Design for distributed execution from the start:** Keep `:spire` pure and zero-dependency, define deterministic seed-to-scenario entrypoints, separate private simulator checkpoints from public model observations, and treat model weights and experiment specs as immutable, versioned artifacts.
3. **Plan distributed execution in stages:** When moving to distributed work, design **Milestones A–C** in concrete detail and treat **Milestones D–G** as lightweight interface guardrails until Milestone A's browser benchmarks exist.

---

## 2. Repository Context & Boundaries

The existing `:spire` simulator (`elixir/`) already provides a strong foundation:

- **Zero-dependency pure Elixir:** `elixir/mix.exs` has `deps: []` and only `:logger` in `extra_applications` (Elixir `~> 1.18`, OTP 27+). No C NIFs, raw sockets, or OS process spawning—making it well suited for Popcorn WASM compilation.
- **Keep `:spire` isolated:** Do not add Popcorn, WebRTC, or networking dependencies to `elixir/`. Place the distributed swarm and browser runtime in a separate sibling Mix app (e.g., `swarm/` or `web/`) that depends on `:spire` via a path dependency.
- **Private checkpoints vs. public observations:**
  - `Spire.Codec` ([worker-checkpoints.md](worker-checkpoints.md), `schema_version: 1`) encodes **private** full state (concealed draw/reward order, 64-bit RNG, continuations) for trusted workers and replay harnesses.
  - `Spire.ModelObservation.observe/1` and `Spire.Consequence.preview/2` define the **public**, player-visible model boundary. Policy inference and training trajectories must consume only public observations, even though rollout workers hold full state to simulate games.
- **Deterministic scenario wrapper needed:** `Spire.Run.board_game/4` currently expects supplied Acts I–III `Spire.RunMap` graphs. Supporting compact manifest ranges (e.g., `seed_range: 0..999_999`) requires a small, deterministic seed-to-scenario/run generator wrapper in `:spire` or the worker layer.
- **Catalog scope caveat:** Treat the Elixir rules engine as a ready simulation workload, while noting that [catalog.md](catalog.md) tracks solo-only scope and remaining printed-card numerical checks / open rulings.

---

## 3. Foundational Design Principles

### Browser-first, benchmark-validated
- **Primary browser runtime:** Popcorn 1.0 (upstream BEAM/OTP compiled to WebAssembly, running off the main thread in Web Workers).
- **Zero-install participation:** Contributors join by opening a URL; native BEAM workers are supported by the same wire protocol later (and may serve as high-throughput workers or learners).
- **Unreliable by default:** Browser tabs are throttled in the background, suspended on sleep, or closed without notice. The protocol must treat worker disappearance as normal.
- **Validate before scaling:** Pure-Elixir WASM execution is slower than native BEAM, and browsers throttle background tabs. Benchmark real throughput before committing to browser-only compute for heavy workloads.

### Peer-to-peer by default, minimal cloud
- Workers communicate directly over **WebRTC DataChannels** where possible.
- Cloud infrastructure is restricted to:
  - Static web asset hosting (with `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp` required for `SharedArrayBuffer` / multicore WASM).
  - Lightweight peer discovery and WebRTC signaling (e.g., Cloudflare Workers + SQLite Durable Objects with hibernatable WebSockets).
  - STUN/TURN where required for restrictive NATs/firewalls.
  - Optional dumb, content-addressed object storage (e.g., Cloudflare R2) for durable result/checkpoint blobs so data survives when all browser tabs close, plus an optional offline command mailbox.
- The cloud never executes computations, owns the authoritative job queue, or acts as a permanent scheduler.

### Leaderless execution without unnecessary consensus
- **Ephemeral ownership of work, replicated knowledge of work, and autonomous scheduling.**
- Shutting down the originating machine must not halt in-flight experiments.
- No blockchain or cryptocurrency. Avoid distributed consensus unless a specific invariant genuinely requires it—prefer idempotent, deduplicated work over preventing every duplicate execution.

### Elixir-first where it shines
- Use BEAM processes, supervision trees, message passing, and deterministic state machines inside Popcorn for simulation and protocol orchestration.
- Offload heavy numerical tensor operations (neural inference / training) to appropriate runtimes (WebGPU / ONNX Runtime Web in the browser; `Nx` / `EXLA` on native BEAM).

---

## 4. Workload & Computation Model

Design around **small, independently executable, deterministic work units** derived from an immutable manifest:

```elixir
%{
  id: "experiment-123",
  computation: :slay_the_spire_rollout,
  engine_version: "...",
  scenario_spec: "...",
  model_revision: nil,
  seed_range: 0..999_999,
  chunk_size: 64,
  configuration: %{
    search_budget: 0
  }
}
```

Key properties:
- Work units (seed chunks) are derived deterministically from the manifest—no need to persist millions of queued-job records.
- Workers autonomously discover and claim chunks they are capable of executing, sized to measured throughput rather than advertised core counts.
- **At-least-once execution, idempotent acceptance:** Duplicate work is tolerated without compromising correctness; results are content-addressed and deduplicated.
- **Durability vs. completion:** Never mark a work unit as durably completed merely because an ephemeral worker claims it finished. Distinguish *reported progress* from *durably stored / replicated results*.

---

## 5. Distributed State & Networking

### State classification
Not all distributed state should be a CRDT. Partition state by semantics:
1. **Immutable artifacts:** Computation manifests, model revisions, and content-addressed result/trajectory chunks.
2. **Replicated metadata (CRDT-friendly):** Known manifests, experiment lifecycle state (active/paused/canceled via signed updates), and compact completion records (e.g., compressed bitmaps or range sets of durably stored chunks).
3. **Ephemeral state (gossip / leases, not durable):** Worker presence, measured throughput, and active chunk claims with short TTLs.
4. **Derived summaries:** Compact progress and health views materialized for the mobile control plane.

### Popcorn & transport constraints
- **No Erlang distribution or raw sockets:** Popcorn disables distributed Erlang and `:gen_tcp`/`:gen_udp`. Do not assume `Horde` or standard distribution-backed clusters work in the browser.
- **Custom lightweight CRDTs over WebRTC:** For Milestones B–C, favor a small, explicit state- or delta-based CRDT over a versioned WebRTC wire protocol rather than heavy clustering libraries.
- **OTP version alignment:** Popcorn 1.0 bundles a specific major OTP version and requires matching the local compilation toolchain. Verify toolchain compatibility with `:spire` in Milestone A.
- **Explicit wire protocol:** Define a versioned, transport-agnostic message protocol (usable over WebRTC DataChannels for browsers and WebSockets/TCP for future native BEAM workers), with explicit capability/version negotiation.
- **Restrictive networks:** Document behavior when direct WebRTC fails (symmetric NAT / blocked UDP) and when TURN relay capacity is unavailable. Cloudflare Workers/Durable Objects free tier is suitable for signaling, not bulk data relay.

---

## 6. Security & Trust Boundaries

Intended for personal experimentation and invited volunteer compute:
- **Low-trust workers:** Joining via an invite URL or scoped token should be frictionless. Compromised or dishonest workers submitting bad simulation results are an acceptable initial risk (with optional future mitigation via probabilistic spot-check re-execution).
- **High-trust control plane:** Worker participation must never grant administrative authority. Separate capabilities for:
  1. Joining as a compute worker.
  2. Submitting work results.
  3. Publishing, pausing, resuming, or canceling experiments (cryptographically signed manifests/commands verified by peers, independent of whichever peer acts as gateway).
  4. Executing code: workers only run approved, versioned computation implementations bundled in the application—never arbitrary remote code.

---

## 7. Reinforcement-Learning & Model Guardrails (Future)

Align future distributed RL (Milestones E–G) with [PROJECT_SPEC.md](../PROJECT_SPEC.md):

- **Model architecture reality:** [PROJECT_SPEC.md](../PROJECT_SPEC.md) targets a small shared Transformer / attention-based mechanics encoder over **variable-sized collections** of cards, relics, enemies, and structured mechanics, feeding specialized tactical (combat) and strategic (run-level) decision models/heads (with legal-action masking, value heads, and optional auxiliary targets). Dynamic-shape backprop in browser WebGPU runtimes is substantially harder and less mature than browser inference.
- **Recommended baseline topology (Hybrid):**
  - **Browser workers:** Execute `:spire` rollouts, MCTS, and policy/value **inference** (e.g., ONNX Runtime Web / WebGPU) over `Spire.ModelObservation`, producing experience batches.
  - **Native BEAM learner(s):** Run training in Elixir (`Nx`/`EXLA`) on one or more personal/GPU machines, consuming replicated experience batches and publishing immutable, quantized/compressed model revisions back to the swarm.
  - Treat fully browser-side decentralized training (e.g., gossip SGD or Evolution Strategies) as an explicit **experiment compared against the hybrid and centralized baselines**, not a hard assumption.
- **Online-only training constraint:** Workers must be connected to participate in training; disconnected workers pause and resynchronize on return rather than merging hours-old divergent weights.
- **Multi-experiment readiness:** Tag manifests, model revisions, and experience batches with experiment/schema IDs so independent models (e.g., 100K vs. 1M parameters) can share physical workers and optionally reuse trajectories/evaluation data later.
- **Durability:** Periodic checkpoints of immutable model revisions and optimizer state (replicated across peers and/or persisted to dumb object storage) allow training to survive worker churn without dictating update cadence.

---

## 8. Phased Roadmap

### Phase 0 (Current Priority): Local ML & Distributed-Ready Interfaces
Build locally in Elixir before introducing Popcorn or WebRTC:
- Shared structured mechanics encoder and initial local tactical (combat) policy/value + MCTS baseline on native BEAM per [PROJECT_SPEC.md](../PROJECT_SPEC.md).
- Deterministic seed-to-scenario/run wrapper in `:spire` and native BEAM rollout throughput benchmarks.
- Clean separation between private `Spire.Codec` checkpoints and public `Spire.ModelObservation` trajectories.

### Track 1 (Detailed Planning Scope): Milestones A–C

#### Milestone A: Popcorn 1.0 Compute PoC & Go/No-Go Gate
- Create a sibling Mix app depending on `:spire` (keeping `elixir/` zero-dep) and compile `:spire` to Popcorn 1.0.
- Run deterministic rollouts in the browser across multiple Web Workers (`SharedArrayBuffer` with COOP/COEP headers) and verify exact parity against native BEAM replays.
- **Go/No-Go Benchmark Gate:** Measure and compare:
  - Simulations/sec per core: Popcorn (foreground & background tab) vs. native BEAM.
  - Multicore scaling efficiency across Web Workers.
  - Bundle size, boot time, and OTP version friction.
  - Decide based on real numbers whether browser workers are primary compute or primarily supplementary to native BEAM workers.

#### Milestone B: Two-Browser Compute Network
- Connect two browser tabs on different machines via minimal Cloudflare Workers + SQLite Durable Objects signaling and direct WebRTC DataChannels.
- Execute a finite deterministic rollout manifest collaboratively using a versioned wire protocol.
- Demonstrate measurable aggregate throughput gain and exact, deduplicated result collection.

#### Milestone C: Leaderless Execution & Durability
- Introduce replicated manifests, ephemeral chunk claims/leases, completion bitmap/range gossip (lightweight custom CRDT), and optional content-addressed blob persistence (e.g., R2) for durability across all-tab closure.
- Shut down the originating peer mid-experiment and verify remaining peers finish the workload.
- Test network partitions, duplicate execution, worker churn, and reconnection.

### Track 2 (Interface Guardrails Only Until Track 1 Completes): Milestones D–G

- **Milestone D — Mobile Control Plane:** Thin static/PWA client connecting to any reachable peer for compact materialized views (active workers, throughput, experiment progress, exact vs. stale indicators) and publishing signed admin commands.
  - *Control Plane UX Polish (recorded follow-up from live dogfooding):*
    - Separate **Experiments** and **Workers** tabs/views (workers contribute to shared experiments rather than experiments looking per-worker).
    - Allow configuring/launching/queuing experiments before any worker has connected (do not gate Launch on an online worker's engine-version dropdown).
    - Auto-generate and persist the Ed25519 admin keypair automatically when creating a room (no manual "Generate key" step or room-rename lockout).
    - Tuck low-level settings (signaling URL, ICE/STUN JSON, raw 64-char public key hex, engine version hash, key backup/import) into a collapsible **Debug / Advanced** panel.
- **Milestone E — Model-Guided Browser Simulations:** Load exported policy/value models into browser workers (ONNX Runtime Web / WebGPU), benchmark rules-engine vs. inference vs. MCTS overhead and batching.
- **Milestone F — Continuous Distributed Learning:** Connect browser rollout workers to continuous learning (starting with the hybrid native BEAM learner baseline, publishing immutable model revisions, then optionally comparing decentralized gossip/ES approaches).
- **Milestone G — Multiple Simultaneous Experiments:** Schedule independent model experiments (e.g., 100K vs. 1M parameters) across shared workers with dynamic resource allocation and optional trajectory sharing.
  - *Empirical Comparison Lab Requirements:*
    - Tag explicit model hyperparameters (`width`, `depth`, `heads`, `learning_rate`) in each experiment manifest so concurrent configs are directly comparable.
    - Support paired held-out evaluation seeds (disjoint from training seeds) for apples-to-apples comparisons across concurrent experiment series.
    - Overlay multiple experiment series on **Progress Across Runs** with an X-axis toggle between **Cumulative Runs** (sample efficiency) and **Elapsed Compute Time** (compute efficiency).
    - Provide an exportable **Experiment Comparison Table** summarizing runs, hyperparameters, wall-clock time, and held-out results side-by-side.
    - Support selecting **Ascension (`0..13`)** in experiment manifests/UI, and filter/group all progress charts and comparison tables by Ascension so runs at different difficulty levels are never mixed on the same curve.
- **Milestone H — Multi-Character Campaigns & Round-Rollup Trends:**
  - Support selectable `character` (`all`, `ironclad`, `silent`, `defect`, `watcher`) on Full-Run Self-Play manifests.
  - Record compact per-episode analytics inside campaign experience blobs and fold them into a content-addressed per-round rollup (`analytics_revision`, `O(catalog)` size) pinned on each signed training report.
  - Provide a **Trends** dashboard filtered by Ascension, Series, and Character (card pick rates `picked / offered`, upgrades, floor/win lift, early→late round deltas, relics, campfire/elite/shop mix, and top run-enders).
- **Milestone I — Cooperative Multiplayer (2–4 Players, Future):**
  - Extend simulator, unified parameter-shared Tactical/Strategic models, and swarm self-play/inspector workloads to cooperative 2–4 player board-game runs (where one unified model controls any seat and coordinates across teammates' mechanics).

---

## 9. Deliverables (When Ready to Plan Track 1)

When initiating the Track 1 design pass, produce a technical plan focused concretely on **Milestones A–C** (with interface hooks for D–G):

1. **Repository & interface assessment:** Exact `:spire` entrypoints, seed-to-scenario wrapper, and sibling app layout.
2. **Popcorn 1.0 & runtime evaluation:** OTP version alignment, COOP/COEP hosting, Web Worker scaling, and JS↔BEAM bridge design.
3. **Architecture & transport:** WebRTC DataChannel topology, Cloudflare signaling design, NAT/TURN fallback strategy, and failure modes.
4. **Wire protocol:** Explicit versioned message types for discovery, manifest sync, work claims, heartbeats, and result transfer (supporting both Popcorn and future native BEAM workers).
5. **State & durability model:** What is immutable, CRDT-replicated, ephemeral, or persisted to object storage.
6. **Security model:** Worker invite tokens vs. signed admin manifests/commands.
7. **Phased tasks & acceptance criteria:** Concrete modules and falsifiable tests for Milestones A–C (determinism, originator loss, partitions, throughput).
8. **Risks & open experiments:** Assumptions requiring empirical validation in Milestone A before expanding scope.

---

## 10. Success Criteria

- **Phase 0 success:** Validated local Elixir mechanics representation and policy/value baseline on native BEAM, with clean deterministic rollout interfaces and benchmarked native sim/sec.
- **Immediate distributed success (Milestones A–C):** Two browser-based Popcorn workers execute parts of the same deterministic `:spire` workload over WebRTC, exchange/deduplicate results, survive the loss of the initiating peer, and demonstrate measurable aggregate throughput.
- **Ultimate success:** Launch independent Slay the Spire model-training experiments from a phone; browser and native workers join seamlessly, contribute meaningful compute, and churn unpredictably without halting progress or depending on a permanent central scheduler.

---

## 11. Pre-Publish / GitHub Release Checklist (Future)

- **Polish root `README.md`:** Showcase all three pillars (`elixir/` zero-dep simulator, `ml/` unified 4-character Transformer + MCTS/PPO, and `swarm/` Popcorn WASM + WebRTC + ONNX P2P compute swarm) with a concise architecture overview and UI screenshots.
- **Retire completed planning docs:** Delete or archive implemented plan documents once fully implemented so repo docs reflect current reality rather than stale plans.
- **Prune unexercised code paths:** Clean up dead or superseded code paths (e.g., native-only local runner paths if superseded by browser-side learning, or retired prototype harnesses).
- **Public repo hygiene:** Verify no local secrets, Wrangler tokens, or private/copyrighted reference assets (`assets/`) are committed before pushing publicly to GitHub.
- **Visual Run Playthrough (UI Enhancement):** Upgrade the instant Run Inspector with visual playthrough rendering using original vectorized/simplified SVG art assets (map graph and chosen route highlight, character/enemy/intent visuals, card/relic/potion/status icons, and HP/Block bars) so users can visually watch a run unfold and step through turns.

### Future Scaling & Ops Notes

- **`train_worker.mjs` peak RAM at Act II–III + large rounds:** Once policies consistently reach Acts II–III at 32+ campaigns/round, holding all 3 Tactical replay rounds in memory can peak at ~750 MB–1.2 GB (the worker terminates cleanly after each round today). If scaling to 64–128+ campaigns/round, stream or chunk Tactical replay decoding by round.
- **Optional R2 `PUT /blobs/:hash` auth:** Keep `SWARM_BLOBS` unbound when unused; if enabling optional Cloudflare R2 publicly, gate `PUT /blobs/:hash` with Cloudflare WAF/Access or signed upload tokens to prevent arbitrary 16 MiB writes.
- **Cross-runtime float/libm & gzip:** Browser-only runs are identical across devices; keep native↔WASM parity expectations scoped to heuristic benchmarks (`swarm-reference.json`) and EXLA parity fixtures.
