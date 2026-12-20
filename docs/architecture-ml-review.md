# Architecture and ML review

Reviewed commit `b7e5fb7b87ab1841209882ec35641d1342332516` on `main`.
Migration notes were checked against `307c7f45`. Measurements and source line
numbers refer to the reviewed commit unless dated by a later commit.
Use `git show b7e5fb7b:path/to/file` to
inspect historical code. Bare Rust filenames are under `rust/crates/spire_core/src/`.

The most important question is **how much playing strength each hour of
computation buys**. The simulator, deterministic replays, structured mechanics
and cross-runtime tests make that question unusually tractable. The evidence
for policy improvement is much thinner. Four simulations often produce ties,
the network lacks some information available to search, Strategic receives
few independent outcomes, and the single learner already takes longer than
generating a small round locally.

Keep the deterministic engine, public information boundary, typed quantities,
exact consequence previews, one board encoding per decision, sparse action
joins and specialized Tactical and Strategic models. Preserve browser-only
operation. See the [project specification](../PROJECT_SPEC.md) for durable
decisions. The changes below are review recommendations and experiments.

## Ranked work

| Rank | Work | Expected payoff | Effort |
| --- | --- | --- | --- |
| 1 | [Repair decision semantics and establish evaluation](#1-decision-semantics-and-evaluation) | Reliable labels, reproducible comparisons and fewer wasted campaigns | Small to medium |
| 2 | [Improve tactical search and representation](#2-tactical-search-and-representation) | Stronger decisions and more useful supervision per rollout | Medium |
| 3 | [Isolate Strategic learning](#3-strategic-credit-and-cross-play) | Better drafting, pathing and resource valuation | Medium to large |
| 4 | [Reduce learner and engine costs](#4-training-and-rust-performance) | More updates per hour and bounded memory | Medium to large |
| 5 | [Harden swarm coordination and runtime ownership](#5-swarm-and-runtime-ownership) | Recoverable rounds and repeatable deployments | Medium |

Work on **S1–S3** before committing to long distributed runs, even if the
learning experiments are still underway. Check off a fix with its regression
test and commit. Close an experiment with a link to its manifest, results and
decision, including negative results. The [historical measurements](#historical-measurements)
give a starting point for comparisons.

**Suggested milestone before scaling training**

- [ ] A trained Tactical policy consistently beats the existing greedy baseline
  on held-out encounters, including drafted decks.
- [ ] Search improves that policy at a measured, affordable compute budget.
- [ ] A trained Strategic policy improves campaign results with Tactical held
  fixed. Report the effect separately for each character.

### Experiment index

| Run | Question | Where to start |
| --- | --- | --- |
| 1 | Does search beat the raw policy at a practical cost? | [T2](#t2-measure-whether-puct-improves-the-policy) |
| 2 | Which mechanics and previews improve play? | [T4](#t4-test-the-information-lost-in-mechanics-pooling) |
| 3 | Which search targets help at low simulation counts? | [T2](#t2-measure-whether-puct-improves-the-policy) |
| 4 | Which model accounts for a campaign gain? | [C1](#c1-isolate-which-policy-improved) |
| 5 | How far does Strategic credit travel? | [C2](#c2-test-credit-assignment-across-floors) |
| 6 | Where does extra capacity pay for itself? | [P2](#p2-reduce-strategic-map-cost-before-widening-the-models) |
| 7 | Can a round finish safely through peer churn? | [S4](#s4-bound-mesh-sync-and-straggler-costs) |

## 1. Decision semantics and evaluation

### D1. Prevent reversible die choices from consuming an entire combat

At round 1, evaluation seeds `1000002` and `1000003` hit the 150-decision cap
on turn one. Replaying the final decisions showed identical public observations
every other step. Tentative selections alternated between 1 and 5, and between
1 and 4, respectively. Round 2 repeated the problem on `1000003` with 1 and 2
on turn two. The rules deliberately permit revisions until the die is locked.
The agent can keep revising indefinitely.

- [ ] Turn the observed cases into deterministic small regression fixtures.
  Verify that tentative adjustments stay reversible, only the committed
  provider pays, and rerolls spend immediately and reveal new information.
- [ ] Expose equivalent committed outcomes as single policy choices where safe.
  Preserve distinct costs, providers, reactions and any choice after chance.
  Keep the simulator's legal primitive actions and deterministic replay.
- [ ] Detect repeated public states along a search path and during execution.
  Distinguish no-progress cycles from loops that consume resources or reveal
  information. Require the regression cases to advance beyond die selection.

Evidence in `combat.rs:499–506`, `powers.rs:2029–2135`, `search.rs:410–435`,
`runner.rs:613–615,871–883` and historical `sim/test/die_control_test.exs:173–200`.
The event-die commitment in the runner is a useful precedent.

### D2. Distinguish a suspended combat from a terminal outcome

The Courier can suspend combat for a purchase. Its closed combat window has
no combat actions. Search treats that as an outcome, backing up zero win
credit plus the current HP component. The run engine opens the item request
and resumes combat. The historical Elixir oracle shared this search behavior.

- [ ] Represent terminal, suspended, forced, chance and decision boundaries
  explicitly in search. Evaluate a suspension through a consistent continuation
  or a public continuation value. Preserve hidden information.
- [ ] Test Courier activation, a full potion belt, purchase, potion use and
  resumption. Verify that a live suspension never receives a terminal loss
  solely because the combat action list is empty.

Evidence in `combat.rs:460–461,566`, `run.rs:611–628`, `runner.rs:708–712`,
`search.rs:371–383`, `position.rs:105–111` and historical
`sim/test/run_items_test.exs:418–455`.

### D3. Make incomplete and scripted trajectories visible

The runner retains completed combats from truncated runs, drops the unfinished
combat's learning rows and omits Strategic targets. A loop can therefore
remove precisely the decisions that produced it. Unaccounted deck membership
can also generate a one-hot greedy target. The runner counts fallbacks and
scripted handoffs internally, but the campaign summary omits those counts.

- [ ] Export the termination reason, last phase, repeated-state count,
  belief fallbacks and scripted handoffs. Separate search, forced and greedy
  rows in reports. Verify aggregate counts against replay.
- [ ] Measure the impact of forced rows on value fitting and training cost.
  Retain useful value supervision while evaluating policy loss on real choices.
  Investigate censoring before adding a blanket truncation penalty.

Evidence in `runner.rs:47–73,635–712,803–833`,
`campaign_self_play.rs:134–179,268–325` and `swarm/web/train_worker.mjs:18–60`.

### D4. Establish reproducible strength comparisons

- [ ] Record parent checkpoint, restored optimizer state, independent
  initialization and training seeds, character, Ascension, search settings,
  schema hashes and training revision in experiment exports. Make fresh and
  resumed launches explicit. Check evaluation overlap across ancestors.
- [ ] Maintain a paired development panel and a separate untouched final
  panel. Report per-seed differences and confidence intervals, stratified by
  character, encounter, act and deck maturity. Count truncations separately.
- [ ] Add sampled Run Inspector diagnostics and compact signed round metrics
  from the table below. Preserve summary playback and full model audit.

At the reviewed revision, opening the launch form can select the latest
checkpoint and its Adam state while resetting the training seed to 101.
Disjointness is checked within one series. See
`swarm/ui/src/Experiments.svelte:57–70,139–179,543–584`,
`swarm/ui/src/session.js:552–584`, `swarm/web/protocol.mjs:107–124` and
`swarm/ui/src/metrics.js:244–275`.

| Area | Record |
| --- | --- |
| Tactical policy | Entropy, prior-to-visit KL, selected rank, equivalent-action mass |
| Search | Actual depth with and without forced moves, ties, root coverage, terminal leaves, cycles, disagreement with policy |
| Tactical value | Win calibration and Brier score, HP error by encounter and turn |
| Strategic PPO | KL, clip fraction, advantage variance, entropy by decision type |
| Strategic value | Explained variance, progress and boss-survival calibration |
| Representation | Unknown tags, equivalent encodings, entity and token counts |
| Training | Examples and optimizer steps per second, gradient norms, replay age, peak memory |
| Swarm | Unique verified decisions per second, duplicate work, missing blobs, transfer latency and round tail time |

Trends currently aggregate picks with final floors and wins. Survivors get
more chances to acquire late cards and relics. Use these associations to
choose investigations, then test causal effects through paired continuations.
See `analytics.rs` and `swarm/web/campaign_experience.mjs:90–107`.

## 2. Tactical search and representation

### T1. Give the network the public deck composition used by search

The runner knows the physical deck. Belief sampling subtracts visible copies
to reconstruct unseen membership. Opening setup fills and shuffles `draw`,
while the network reads its count and the explicitly populated `known_top`
and `known_draw` zones. All four original Tactical parity examples have five
to seven undrawn cards and no entities in those two known zones. A drafted
finisher and a curse still unseen in otherwise identical positions can
therefore produce the same board input despite different future values.

- [ ] Share a public membership calculation across belief, inference and
  recording. Encode remaining mechanics with multiplicities, known ordered
  prefixes, visible generated cards and incomplete-accounting status. Avoid
  double-counting the singleton promoted into both known zones.
- [ ] Verify invariance to concealed permutations and RNG changes. Verify
  sensitivity to public membership swaps and known-prefix order. Compare
  direct, recorded and native/browser representations on the same cases.
- [ ] Compare gameplay on paired positions where defending to draw a finisher
  competes with immediate damage. Track value calibration before the first
  reshuffle and on drafted decks.

Evidence in `run_items.rs:816–827`, `combat.rs:1387–1401`,
`runner.rs:789,885–905`, `belief.rs:189–212`,
`features.rs:2438–2446,3496–3600,3839–3847` and `state.rs:105–107`.

### T2. Measure whether PUCT improves the policy

The public tree shares decisions across sampled hidden worlds. This limits
strategy fusion. At four simulations, competing actions can still see very
different draws. A depth cap of 32 says little about how many meaningful
choices search actually explores. Expansion usually stops at the first new node.

With equal priors and no root noise, the first visited edge and unvisited
edges share the same exploitation estimate after one simulation. Exploration
favors a different edge next. Two simulations can give a 50/50 target even
when one action wins and the other loses. Evaluation breaks visit ties with
total utility. Policy supervision retains only normalized counts.

- [ ] **Experiment 1.** Compare random, greedy previews, fresh and trained
  policy-only play, then trained PUCT at 4, 8, 16, 32 and 64 simulations.
  Start with 128 paired encounters per character as a pilot. Include fixed
  roots and full encounters. Report wins, HP, lethal accuracy, ranking
  stability, search depth, coverage and elapsed time.
- [ ] Compare equal-time training budgets. Start with four campaigns at
  four simulations per decision for each campaign at sixteen, then adjust
  for measured elapsed time.
  Select on held-out strength per hour. Investigate calibration and branching
  if more search fails to improve the policy.
- [ ] **Experiment 3.** Compare raw visits, forced-transition compression,
  grouped interchangeable actions, value-informed ties, adaptive budgets and
  sequential halving. Isolate one change at a time. Check agreement with
  stronger search and exact tactical cases, then measure downstream play.
- [ ] Pair comparable hidden-world samples across competing root actions.
  Test draw effects, potion use and blocking until next turn. Compare ranking
  variance at fixed compute against independent sampling.
- [ ] Audit public key equivalence across histories and physical copy labels.
  Check the typed key against canonical public observations on trained,
  late-game trajectories. Structural equality handles ordinary hash collisions.
  The important risks are merging distinct beliefs and splitting equivalent ones.

Evidence in `search.rs:234–353,371–495`, `belief.rs:89–179` and
`model_observation.rs:90–178`.

### T3. Allocate exploration to distinct choices

The opening Ironclad fixture has three equivalent Strikes among six legal
actions. They receive half of the fresh policy mass and split visits. One
City shop fixture has 18 removal actions among 28 options, giving removal
about 64% of an initially uniform policy.

- [ ] Measure equivalent-action mass and effective branching by decision type.
  Group only choices with established interchangeability, retaining deterministic
  inverse mappings for replay. Test discounts, retention, attachments,
  upgrades, bottled cards and history-dependent effects.
- [ ] Compare flat Strategic selection with choosing a category and then an
  item. Check shop exits, removals, skips and held-out outcomes.

Evidence in `position.rs:213–230`, `features.rs:3496–3528`,
`search.rs:474–495` and `swarm/test/fixtures/`.

### T4. Test the information lost in mechanics pooling

Each token carries three categories and 21 numerical fields. Independent
token scoring and a normalized weighted average compress an entire entity
into half the board width, just eight learned values at width 16. Order and
scope fields help, but binding triggers to effects, conditions to branches,
costs to payoffs and repeat counts to effects is difficult after pooling.
The board Transformer cannot reconstruct erased distinctions. Exact previews
help combat more than they help evaluate a future deck.

- [ ] **Experiment 2.** Compare the full encoder, basic resources plus previews,
  mechanics without previews, public remaining composition and expanded
  pooling. Keep reduced variants local to the experiment.
- [ ] Compare independent mechanics width and multiple learned pooling queries
  before investing in separate cost, trigger, condition and effect pools or
  a hierarchical AST encoder.
- [ ] Test a small action-conditioned attention pass over relevant encoded
  entities. Examine multi-target effects, selected card sets, powers and Orbs.
  Power and Orb entities participate in board attention but lack direct joins.
- [ ] Evaluate two- and three-card lethal, damage versus Block, delayed powers,
  poison, Orb setup, stances, potion conservation and paired deck swaps.
  Record cases where maximizing immediate consequences hurts future outcomes.

Evidence in `features.rs:768–1092,1208–1272,3863–3877`,
`swarm/web/tactical_schema.mjs:96–124` and
`swarm/web/tactical_trainer.mjs:245–285,376–459`.

## 3. Strategic credit and cross-play

### C1. Isolate which policy improved

Tactical and Strategic share architectural ideas and mechanics concepts.
Their weights and optimizers are independent. A card can appear weak because
Tactical has little experience using it. Strategic can then stop drafting it,
further reducing Tactical exposure. Current-round PPO still faces a changing
combat policy across rounds.

- [ ] **Experiment 4.** Evaluate all nine checkpoint pairings below on identical
  campaign seeds. Record campaign wins, boss clears, floors and truncations.
  Measure Strategic gains within a fixed column and Tactical gains within a
  fixed row. Check whether gains survive a change of partner checkpoint.

| Strategic policy | Fresh Tactical | Frozen trained Tactical | Latest Tactical |
| --- | --- | --- | --- |
| Random | Evaluate | Evaluate | Evaluate |
| Early checkpoint | Evaluate | Evaluate | Evaluate |
| Latest checkpoint | Evaluate | Evaluate | Evaluate |

- [ ] Compare Tactical pretraining followed by frozen Tactical play,
  alternating update blocks and simultaneous co-training. Track card exposure
  and performance on evolving decks. Use these as controlled experiments
  alongside the project's closed-loop co-training direction.

Evidence in `swarm/web/campaign_model.mjs:37–41` and
`swarm/web/train_worker.mjs:18–94`.

### C2. Test credit assignment across floors

Progress uses cleared floors plus two units per boss, normalized by course
length plus boss credit. Strategic combines progress and win advantages with
weights 0.75 and 0.25. With gamma 1 and lambda 0.95, the direct weight of a
future TD residual is about 60% after 10 decisions, 13% after 40, 4.6% after
60 and 0.6% after 100. Bootstrapping can propagate information further if
the critic is accurate. Menu choices consume trace length even on one floor.

- [ ] **Experiment 5.** Hold Tactical fixed. Compare decision-level lambda
  0.95 and 0.99, Monte Carlo reward-to-go, and decay at floor settlement.
  Test related menu choices with no intervening gameplay progress.
- [ ] Compare the native and browser cold starts explicitly. At the reviewed
  commit native used a random first Strategic policy and Monte Carlo targets
  without a prior checkpoint. Browser GAE used a freshly initialized critic.
- [ ] Fork reward, upgrade, route and shop decisions. Compare every candidate,
  including skip, under fixed continuations. Couple comparable random events
  deliberately as branches diverge. Measure choice-ranking agreement before
  experimenting with branch-derived advantages.
- [ ] Revisit progress versus win weights when boss clears become common.
  Track deck quality, boss survival and full wins alongside mean floors.

Evidence in `runner.rs:304–343,908–973`, `swarm/web/strategic_trainer.mjs:3–96`,
`swarm/web/train_worker.mjs:46–57` and historical
`ml/lib/spire_ml/strategic.ex:45,306–324`.

### C3. Price persistent resources in combat

Tactical utility is `0.8 × combat win probability + 0.2 × expected final HP fraction`.
A guaranteed win with 20% final HP scores 0.84. A 90% win chance with 90%
expected final HP scores 0.90. Their campaign ordering depends on the next
fight, healing opportunities and resources spent. Combat labels also give
little direct incentive to conserve a rare potion.

- [ ] Test compact public campaign context such as act, boss, distance to
  rest and persistent resources. Compare potion use, HP and subsequent survival.
- [ ] Once Strategic values are calibrated, compare current utility with
  zero continuation on death and a frozen or slowly updated post-combat
  Strategic value on survival. Keep separate combat win and HP diagnostics.

Evidence in `search.rs:90–94`, `position.rs:104–116` and `runner.rs:592–609`.

## 4. Training and Rust performance

### P1. Reduce the work on the single learner

A synchronous round waits for the last rollout, outstanding transfers,
training and publication. Faster or more numerous peers only shorten part
of that time. In the small local probe, round 3 already spent 11 seconds
training against 1.82 seconds generating eight campaigns serially in native
Rust. This comparison illustrates the cost split on that setup. Browser
measurements are needed to size a real deployment.

At three epochs, the trainer makes three forward/backward passes and four
full diagnostic loss passes, including one before training. Strategic also
needs critic predictions for GAE. Batches of 16 accumulate per-frame work
in scalar JS. Expansion costs 100 bytes per token for three Int32 categories,
21 Float32 fields and one Int32 owner index, before other arrays. Frame-local
deduplication lost much of the sharing in the episode dictionary. The first
short round expanded to about 56 MB.

**Learner baseline at `27d6e4d0`.** The [training memory study](../swarm/TRAINING_MEMORY.md)
found that duplicated mechanics tokens accounted for 95.7% of expanded
Tactical input bytes. With 192 Act I episodes (12,548 Tactical frames),
sampled peak post-GC Node ArrayBuffers fell from 1,142 to 79 MiB. Training
took 91.4 and 87.7 seconds respectively. At 384 episodes the optimized
trainer used 142 MiB by the same measure. Packed frames and distinct token
sequences still grow with experience. These figures exclude other memory
and do not predict the cost of deeper campaigns.

Treat the current layout as a comparison point for the next architecture.
Measure memory and time by frame count, token count and campaign depth,
including Act II–III and physical devices. For storage-only changes, compare
identical inputs, global shuffle order, minibatches, pre-update GAE targets,
losses, Adam state, checkpoint and analytics digests. For changes to learning
semantics, document the intended differences and use [D4](#d4-establish-reproducible-strength-comparisons)
to assess held-out strength per hour.

- [ ] Time decode, GAE, forward, backward, optimizer, diagnostics and publish
  separately. Record peak live bytes and pauses on desktop and mobile.
- [ ] Accumulate training statistics during updates and evaluate a fixed
  diagnostic sample. Check against full losses on benchmark checkpoints.
- [x] Bound expanded input residency. The trainers shuffle indices over packed
  frames with a shared dictionary and expand one frame at a time
  (`8d6cc12d`, `017ef563`, [parity tests](../swarm/web/train_worker.test.mjs)).
  Revisit buffer reuse only if allocation profiles justify it.
- [ ] Bucket by shape and vectorize batched work. Share learned token
  representations only within an optimizer step and accumulate all gradient
  contributions. Invalidate caches when parameters change.
- [ ] Compare a batched accelerator backend or optional native learner against
  JS on identical data. Check losses, gradients, Adam state, restored runs,
  elapsed time and memory. Retain JS as a numerical reference and a working
  browser path. Keep one authoritative learner while this is measured.

Evidence in `swarm/web/train_worker.mjs:18–74`, `tactical_trainer.mjs:625–644`,
`strategic_trainer.mjs:62–96` and `experience_inputs.mjs:37–63,100–103`
under `swarm/web/`.

### P2. Reduce Strategic map cost before widening the models

The sampled Strategic frame averaged 111.9 entities, 96.3 of them map
entities. Edges repeat endpoint information. Normalized joins summarize
the reachable subgraph, which can blur the difference between mutually
exclusive routes and rewards along one route. Dense board attention spends
most of its pairwise work on this graph.

- [ ] Compare the current map with distance-binned route summaries and a
  reverse traversal of the map DAG. In the latter, combine each room's
  features with a pool of its successors' representations. Keep the available
  forks, legal jumps, boss, deck and resources explicit. Test routes with
  similar room counts but different ordering and access to rest.
- [ ] **Experiment 6.** Compare width/heads/layers of 16/2/1, 32/2/1, 32/4/2
  and 64/4/2 on current and compressed maps. Compare equal examples, equal
  compute and equal elapsed time separately. Report held-out decisions,
  campaign strength, learner peak memory, rollout speed and transfer size.
  Test width 32 with two heads and improved mechanics pooling as a hypothesis.

Evidence in `run_features.rs:309–371,554–668` and `nn.rs:382–442,1074–1101`.
For E entities and width w, the major dense operations per block scale
roughly as `5 E w² + 2 E² w`, excluding token processing and action scoring.

### P3. Measure the production path end to end

Preserve the shared copy-on-write state, static observation cache, prewalked
tokens, prepared frames, scratch buffers and one-call campaign boundary.
The reviewed Rust campaign timer emitted zero internally. The JS wrapper
timed the outer call, and the benchmark combined legacy Popcorn combat
measurements with Rust campaigns. None identifies the next dominant cost.
Even a 4× improvement to one stage requires that stage to consume about
89% of wall time to reach 3× overall.

- [ ] Add sampled timings and allocation counters for startup, catalog and
  model decode, belief, transitions, observation/key construction, previews,
  token preparation, inference, recording, serialization and transfer.
- [ ] Benchmark warm and cold workers separately with trained checkpoints,
  late acts, long decks, multiple search budgets and representative phones.
  Report medians, tail latency, peak bytes per worker, unique decisions per
  second and complete round time. Check replay hashes across implementations.

Evidence in `campaign_self_play.rs:230–233`, `swarm/web/rust_engine.mjs:44–49`
and historical `swarm/web/model_bench.mjs:29–84`.

### P4. Remove repeated simulation work where profiles justify it

- [ ] Precompute the normalized potion pool and sample compact handles.
  The reviewed path rebuilt JSON-derived definitions for 29 copies of 21
  potions per simulation, up to 928 potion clones at 32 simulations. Preserve
  draw order, RNG consumption and public accounting.
- [ ] Construct a typed public decision once per visit and reuse legal action
  mappings for search, inference and recording. Generate previews lazily.
  Verify root reuse against fresh expansion and regular versus recorded inputs.
- [ ] Measure the repeated incoming-damage pass, candidate transitions,
  follow-up end-turn passes and bounded public-choice lookahead. Reuse exact
  transitions or traces where valid. Test lethal, chance and pending choices.
- [ ] Profile edge cloning on transposition hits. If material, use indexed
  nodes and explicit per-path backup accounting. Preserve the current handling
  of repeated positions and verify visit totals for cycles and shared children.
- [ ] Replace hot string-keyed maps selectively with interned handles, small
  arrays or bitsets. Keep storage IDs independent of neural features. Preserve
  meaningful numerical inputs and the shared structured mechanics definition.
- [ ] Consolidate repeated Elixir term ordering in `runner.rs`, `run_features.rs`
  and `trace.rs` behind one versioned canonical ordering contract. Verify
  snapshots, typed keys and replay on late-game trajectories before removing
  parity scaffolding.

Evidence in `runner.rs:638–641`, `belief.rs:379–415`, `search.rs:375–448`,
`model_observation.rs:163–178,427–460,545–567,2408–2425`,
`position.rs:215–275,363–412` and `campaign_self_play.rs:383–407`.

### P5. Reduce worker startup, inference and transfer costs

- [ ] Cache the decoded model per WASM instance by verified revision. The JS
  worker caches bytes but each campaign passes the model through the boundary
  again. Verify cold load, checkpoint switch, rollback and memory release.
- [ ] Publish signed inference weights linked to the full SWC2 checkpoint.
  Keep weights and both Adam moments for resumption. Test identical inference
  and deterministic restart. Measure actual compressed transfer separately.
- [ ] Avoid nested JSON and training tensor collection on evaluation runs.
  Keep action indices, outcomes, replay digest and sampled full audits.
  Confirm that the Run Inspector can reproduce a sampled run.
- [ ] If dense inference dominates, test SIMD128 over contiguous output
  columns with the same reduction order. Compare logits, values, actions and
  replay hashes on native and WASM. Batch independent roots before changing
  search semantics with virtual loss.
- [ ] Measure catalog parse time and per-instance heap before introducing a
  binary format. The 2,944,836-byte embedded JSON compressed to roughly 92 KB
  alone with gzip. Wire size alone is a weak reason to add another format.

Evidence in `rust/crates/spire_wasm/src/lib.rs:18–31,131–169`,
`swarm/web/tactical_experience_worker.mjs:21–28`,
`campaign_self_play.rs:197–228` and `nn.rs:382–442,1074–1101`.

Combined Tactical and Strategic sizes in bytes before transport compression.
The last column counts Float32 parameters alone, excluding headers.

| Width / layers | Parameters | Full checkpoint | Weights only |
| --- | ---: | ---: | ---: |
| 16 / 1 | 28,088 | 337,120 | 112,352 |
| 32 / 1 | 54,696 | 656,416 | 218,784 |
| 64 / 2 | 195,848 | 2,350,240 | 783,392 |
| 128 / 4 | 1,033,800 | 12,405,664 | 4,135,200 |

## 5. Swarm and runtime ownership

The reviewed design has several useful properties. Signed manifests and
lifecycle messages establish authority. Immutable rollout engines, leases,
local storage and deterministic replay support recovery. Preferred assignments
and relative lease durations accommodate heterogeneous peers. A signed
announcement still leaves two separate questions. Can the learner retrieve
the bytes? Did the producer actually compute the right result?

### S1. Ensure blob discovery reaches the holder

In a historical mock with 12 peers in stable order, only the last held
the blob. The first 11 stayed silent. With two seconds per stall and a
15-second deadline to start, three consecutive attempts each reached only
peers 1–8. The final waiter timing out discarded the tried set. Retrying
from the beginning can starve a healthy producer indefinitely.

- [ ] Port this test to the OTP coordinator and exercise the UI retry path.
  Cover concurrent waiters, silent peers, explicit misses and a changing
  holder. Require eventual retrieval with a stable reachable holder.
- [ ] Prefer known producers and advertised holders. Reply promptly to
  misses, probe a bounded number of peers in parallel and preserve a cursor
  across retries. Bound abandoned state and cancel redundant transfers.

Historical evidence in `swarm/web/peer_blobs.mjs:18–84,140–143` and
`swarm/ui/src/session.js:15–17,684–713,767–783`. At `307c7f45` check
`swarm/lib/spire_swarm/blob_coordinator.ex:16,100–129,249–306` and
`swarm/ui/src/session.js:17,739`. Rotation and final-waiter cleanup still
warrant testing. The mock result applies to the historical JS implementation.

### S2. Recover results lost between announcement and collection

The reviewed scheduler could exclude a chunk from reassignment on receipt
of its result announcement. If the only holder then vanished, the learner
could wait indefinitely for the experience needed to train.

- [ ] Track announcement, verified bytes, learner-local storage and replica
  availability separately. Arrange a second verified copy where possible.
  Reissue a missing chunk deterministically after a bounded availability
  deadline. Deduplicate late arrivals and count each accepted chunk once.
- [ ] Test producer exit immediately after announcing, quota exhaustion,
  learner refresh and recovery with just one remaining peer. Require either
  round completion or an explicit recoverable failure with a reason.
- [ ] Define a canonical digest over uncompressed content separately from
  transport integrity. Test different gzip encoders. Sample deterministic
  recomputations to detect validly hashed but incorrect experience.

Historical evidence in `swarm/web/protocol.mjs:274–299`. Exercise the current
Replica, Scheduler and BlobCoordinator together when testing recovery.

### S3. Pin the learner and preserve experiment provenance

Rollouts and replay use versioned engines. The reviewed admin opened
`/train_worker.mjs` from the deployment root. An open session spanning a
deploy could sign a checkpoint produced by a different trainer graph.
The same worker URL remained at `307c7f45`.

- [ ] Bind the trainer and its dependency graph to the signed experiment.
  Record simulator, feature schema and trainer versions separately. Keep
  active engine isolation and reject incompatible resumes.
- [ ] Deploy a changed trainer during an open round. Verify that the old
  round completes on the pinned graph or explicitly stops before signing.
  Race two admin tabs and require one authoritative child per parent/round.
- [ ] Export manifests, model and optimizer, schema, metrics and selected
  replays before automatic pruning across engine versions. Verify an offline
  audit from the archive. Keep automatic pruning for the active room.

Evidence in historical `swarm/ui/src/session.js:733` and
`swarm/web/local_store.mjs:143–147`, plus `swarm/ui/src/session.js:776`
at `307c7f45`.

### S4. Bound mesh, sync and straggler costs

**Control-plane follow-up at `27d6e4d0`.** Track Popcorn memory separately
from learner tensors. The [extended trial](../swarm/TRAINING_MEMORY.md#8-extended-endurance-regression-milestone-8-follow-up)
reached 52 training rounds and 52 held-out evaluations without a training
error. A 64 MiB observer repeatedly reloaded after allocation failures.
During catch-up the 256 MiB administrator exhausted memory at 54.2 minutes
and 3,936 accepted results. Its last healthy sample showed 252 MiB of WASM
linear memory and 26.4 MiB of live BEAM data. That gap alone cannot
distinguish fragmentation from transient allocation peaks.

- [ ] If the revised architecture retains this sync path, compare stable and
  repeatedly reconnecting observers at matched history sizes. Profile outbound
  sync and pruning separately using the [control-plane measurements](../swarm/MEMORY.md).
  Check whether all roles can pass 4,000 results and 60 minutes without
  allocation failures or recovery reloads at the existing limits.

A full mesh has 45 links for 10 peers, 190 for 20, 435 for 30 and 1,225
for 50. At 50 peers, broadcasting to 49 peers and having each forward to
48 others would cost 2,401 sends for one result. This estimate assumes
every recipient forwards once. A history with 64 rounds of 1,024 results and 128
manifests and reports totals 65,664 messages. A single sync of that size
would exceed a 65,536-message limit before applying the history.

- [ ] Page inventories and missing ranges. Compact verified history into
  summaries with a path to audit originals. Test late joins beyond the limit,
  interruptions between pages and repeated delivery.
- [ ] Compare full mesh with bounded-degree dissemination and direct routes
  to learner, producers and replica holders. Measure relay traffic, sockets,
  duplicate sends and reconnect time. Keep optional durable replication
  compatible with browser-only participation.
- [ ] Tune chunk sizes and leases to measured peer speed. Test speculative
  reissue of the slow tail. Compare unique verified decisions per second
  and completion latency, excluding work counted locally before acceptance.
- [ ] **Experiment 7.** Exercise 2, 5, 10, 20 and 50 peers. Include the sole
  holder last, exit after announcement, suspended phones, one slow worker,
  competing admin tabs, learner refresh during collection and training,
  mixed-browser compression, exhausted quota, deploys and long histories.
  Require bounded memory, eventual recovery once capacity returns, no mixed
  engines, no conflicting checkpoints and no duplicate optimizer updates.

Historical evidence in `swarm/web/mesh_room.mjs:10,205–213,307–348`,
`swarm/web/protocol.mjs:302–328`, `swarm/web/rtc_room.mjs:116–119` and
`swarm/ui/src/compute.js:146–157`. At `307c7f45` check the sync bound in
`swarm/lib/spire_swarm/peer.ex:176,304,472`.

### Migration notes

At the review baseline, Rust handled production rollouts and replays while
the deployment still carried Popcorn gameplay artifacts, a legacy worker
pool and version inputs from the Elixir simulator and portable encoder.
See historical `swarm/web/build_deploy.mjs:12–51`, `swarm/web/hosting.mjs:61–69`
and `swarm/lib/spire_swarm/engine_version.ex:5–31`. The following work
landed between the review and `307c7f45`.

- [x] Move native ML execution onto Rust via the Rustler bridge
  (`5d726a70`, `1a4b44ce`).
- [x] Decouple the swarm from the Elixir simulator, retire `sim/` and
  `ml/portable/`, and retain golden Rust fixtures (`b378dabb`, `24c59260`).
- [x] Retire legacy worker stubs and use Popcorn for browser OTP coordination
  (`c92bcc4b`, `d2bf6391`). Scheduling, blob coordination and mesh control
  moved to OTP in `1066aa57`, `c3cff5c2` and `307c7f45`.
- [ ] Verify deployment contents and version changes with a build-level
  test. Keep one simulator and encoder in Rust, control in OTP, and browser
  APIs behind adapters. Test native, WASM and recorded inputs against golden
  cases and add behavioral tests for new mechanics.

Defer production width 128, lower-precision inference, decentralized gradient
updates, asynchronous policy changes, a wholesale state rewrite and broader
Act IV or co-op training until the strength and throughput experiments
identify a concrete need.

## Historical measurements

These exploratory probes used a scratch checkout of `b7e5fb7b`. The raw
probe artifacts were temporary. Use the observations to design reproducible
experiments. They cannot establish a learning curve or a production speedup.

### Short training and evaluation probe

Release native Rust `play_campaign` generated experience for the JS
`train_worker.mjs` learner on Node v25.8.1. Both models started with
`freshCampaignModel(101)`, width 16, two heads, one layer, learning rate
0.003 and three epochs per round. Tactical replay covered three rounds and
Strategic used the current round. Eight Ascension 0 campaigns per round
rotated through all four characters on seeds 101–124. Search used four
simulations, depth 32 and exploration 1.4. Training used root noise and
visit sampling. Evaluation used greedy selection without noise and repeated
the same eight seeds, 1,000,000–1,000,007.

| Checkpoint | Mean floors | Combat wins | Truncated runs | Reached Act II |
| --- | ---: | ---: | ---: | ---: |
| Fresh | 3.000 | 9/17 | 0/8 | 0/8 |
| Round 1 | 1.625 | 6/12 | 2/8 | 0/8 |
| Round 2 | 2.625 | 8/14 | 2/8 | 0/8 |
| Round 3 | 4.000 | 12/20 | 0/8 | 0/8 |

| Round 3 simulations | Mean floors | Combat wins |
| ---: | ---: | ---: |
| 1 | 2.375 | 7/15 |
| 4 | 4.000 | 12/20 |
| 16 | 2.125 | 6/14 |

One simulation still invokes search. Changing the budget changes subsequent
trajectories and which fights enter the denominator. The small repeated
panel cannot identify the strongest budget. D1 describes observed truncations.

Of 1,534 distinct Tactical training rows before replay, 531 were forced and
1,003 had multiple legal actions. Among those multi-action rows, 471 had
more than four choices, 760 had tied maximum visit targets and 349 were
exactly uniform. Strategic had 192 rows across 24 campaigns. Tactical loss
fell from about 1.97 to 0.98 on changing replay data. The Strategic policy
moved very little on its own round inputs. No selected-action probability
ratio was outside [0.8, 1.2] at the end of its respective round. This
endpoint check does not measure clipping during individual updates.

| Round | Tactical replay rows | Strategic rows | Serial native generation, s | JS training, s | Mean Strategic categorical KL before vs after |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 491 | 70 | 1.82 | 4.76 | 0.0000179 |
| 2 | 1,017 | 59 | 1.99 | 7.49 | 0.0000151 |
| 3 | 1,534 | 63 | 1.82 | 11.00 | 0.0003846 |

### Frame size and learner scaling

Round 1 averages use decimal KB. No unknown tags were observed in this sample.
Encoding coverage alone says nothing about learned interactions.

| Model | Entities | Tokens | Legal actions | Expanded KB per frame |
| --- | ---: | ---: | ---: | ---: |
| Tactical | 18.2 | 702 | 3.3 | 73.6 |
| Strategic | 111.9 | 2,666 | 5.1 | 281.5 |

A separate warmed-up Node microbenchmark used 48 repeated fixture
observations with synthetic targets. Median epoch timings include loss
evaluation. The final column times a separate Strategic loss pass.

| Width / layers | Tactical epoch, ms | Strategic epoch, ms | Strategic loss, ms |
| --- | ---: | ---: | ---: |
| 16 / 1 | 47 | 403 | 136 |
| 32 / 1 | 86 | 706 | 221 |
| 64 / 2 | 221 | 2,201 | 667 |

The review ran 29 selected JS tests covering parity, gradients, Adam, GAE,
training, protocol, mesh and experience transfer. All passed. It did not
run the full Rust or Elixir suites, exercise a real multi-peer swarm or
independently reproduce the reported 11.1–12.8× Chrome speedup.
