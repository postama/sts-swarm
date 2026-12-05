# Tactical combat experiment

## AlphaZero cold start

Both runs use CPU EXLA, seed 41, a 16-wide model with two heads and one board
layer, zero-initialized policy logits, and five epochs per round. Self-play
mixes 25% Dirichlet noise (α = 1) into root priors and samples root visits at
every decision. Evaluation uses the highest-visit action with noise disabled.
Tactical training weights the mean squared error of the win and HP-fraction
targets by 4.0. The replay window covers three rounds.

Each round has 84 Act I combats across three seeds. Paired evaluation uses
seeds 101–104, with 28 combats per character and eight cases each for
tradeoff and lethal. Mean HP fraction includes losses. Both runs use the
simulator at `cfe4091c`, which includes four Act I catalog corrections since
the previous comparison. The paired random and greedy baselines reproduced
the earlier 56/112 and 80/112 results.

Run from `ml/`. The historical logs and artifacts remain in
`artifacts/pure-mcts/`, and the new runs are in its `cold-start/` subdirectory.

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.tactical --manifest experiments/tactical.v4.json --root artifacts/pure-mcts/cold-start
MIX_OS_CONCURRENCY_LOCK=0 mix spire.tactical --manifest artifacts/pure-mcts/cold-start/tactical-scaled.json --root artifacts/pure-mcts/cold-start
```

The scaled manifest copies v4, sets simulations to 16, and appends seed
intervals 91–93, 121–123, and 151–153.

### Run A · three rounds, eight simulations

Round one won **48/84** (Ironclad 12/21, Silent 9/21, Defect 17/21, Watcher
10/21). Training had no truncated combats. The paired evaluation took two
trained-policy Act I combats to the decision cap. Trained MCTS improved on
both Act I baselines for all four characters and increased the tradeoff and
lethal scores over initialized MCTS.

| Round | Wins / 84 | Epoch 1 | Epoch 2 | Epoch 3 | Epoch 4 | Epoch 5 | Replay decisions |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 48 | 1.39006 | 1.18881 | 1.16080 | 1.14614 | 1.13604 | 3,540 |
| 2 | 46 | 1.21185 | 1.18953 | 1.17942 | 1.17051 | 1.16327 | 6,892 |
| 3 | 49 | 1.16647 | 1.14998 | 1.14237 | 1.13495 | 1.13043 | 10,091 |

| Policy | Act I | Ironclad | Silent | Defect | Watcher | Mean HP fraction | Tradeoff | Lethal |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Random | 56/112 | 13/28 | 12/28 | 20/28 | 11/28 | 0.303472 | 0/8 | 0/8 |
| Greedy | 80/112 | 24/28 | 14/28 | 23/28 | 19/28 | 0.480853 | 4/8 | 8/8 |
| Initialized policy | 41/112 | 8/28 | 7/28 | 19/28 | 7/28 | 0.219147 | 2/8 | 0/8 |
| Initialized MCTS | 33/112 | 5/28 | 3/28 | 21/28 | 4/28 | 0.213095 | 1/8 | 2/8 |
| Trained policy | 85/112 | 24/28 | 19/28 | 22/28 | 20/28 | 0.536806 | 8/8 | 4/8 |
| Trained MCTS | **92/112** | 24/28 | 19/28 | 28/28 | 21/28 | 0.610020 | 4/8 | 5/8 |

Elapsed time was 300.92 s, including compilation, training, and the six
evaluations. Verification jobs overlapped the run.

- Paired evaluation `6df1505849af84c2201b57b0f945f6669a242368e982012d2b990f6dc049b59e`
- Final checkpoint `d20cbeaf89054f5fa1db9f36067bd25e85e133c625761792aa8f1edd8d709e42`

### Run B · six rounds, 16 simulations

Round one won **38/84** (Ironclad 9/21, Silent 8/21, Defect 16/21, Watcher
5/21). Training reached 62/84 wins in each of the final two rounds. No
training combat reached the decision cap.

| Round | Wins / 84 | Epoch 1 | Epoch 2 | Epoch 3 | Epoch 4 | Epoch 5 | Replay decisions |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 38 | 1.38121 | 1.17072 | 1.15024 | 1.11303 | 1.10788 | 3,347 |
| 2 | 46 | 1.17159 | 1.15695 | 1.14564 | 1.13593 | 1.12870 | 6,432 |
| 3 | 54 | 1.14102 | 1.13358 | 1.12536 | 1.12065 | 1.11578 | 9,589 |
| 4 | 55 | 1.11388 | 1.09440 | 1.08578 | 1.08078 | 1.07558 | 9,404 |
| 5 | 62 | 1.09732 | 1.07219 | 1.06236 | 1.05365 | 1.04635 | 9,581 |
| 6 | 62 | 1.05146 | 1.03860 | 1.03287 | 1.02714 | 1.02462 | 9,626 |

| Policy | Act I | Ironclad | Silent | Defect | Watcher | Mean HP fraction | Tradeoff | Lethal |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Random | 56/112 | 13/28 | 12/28 | 20/28 | 11/28 | 0.303472 | 0/8 | 0/8 |
| Greedy | 80/112 | 24/28 | 14/28 | 23/28 | 19/28 | 0.480853 | 4/8 | 8/8 |
| Initialized policy | 41/112 | 8/28 | 7/28 | 19/28 | 7/28 | 0.219147 | 2/8 | 0/8 |
| Initialized MCTS | 36/112 | 7/28 | 4/28 | 21/28 | 4/28 | 0.219444 | 0/8 | 4/8 |
| Trained policy | 95/112 | 27/28 | 20/28 | 28/28 | 20/28 | 0.637798 | 4/8 | 8/8 |
| Trained MCTS | **94/112** | 24/28 | 20/28 | 28/28 | 22/28 | 0.636706 | 4/8 | 8/8 |

Trained MCTS beat the initialized and random baselines for each character
and gained four successes on each tactical probe over initialized MCTS.
The direct trained policy won one more Act I combat. Two of its combats
reached the decision cap. Elapsed time was 683.49 s, including training and
the six evaluations. Verification jobs overlapped the run.

- Paired evaluation `d51598b3457e1316d649da30d08b2c4839a462444eb39bbe644089be9c876757`
- Final checkpoint `db3fc59bc296f2d28ad57935c36a07a93650915ba725bc024f9531631750fe21`

### Native and browser verification

The Tactical parity fixture uses the final Run A checkpoint and the matching
347-entry vocabulary. The refreshed Strategic PPO fixture uses 447 entries.
Browser model files bind their vocabulary dimensions, so these schemas require
a fresh browser revision or weights exported for the new schema.

| Maximum absolute error | Tactical | Strategic |
| --- | ---: | ---: |
| Forward predictions | 1.19e-7 | 5.96e-8 |
| Loss | 5.15e-8 | 2.77e-8 |
| Gradient | 3.43e-7 | 5.64e-7 |
| Adam weights with the same reference gradient | 2.98e-8 | 1.49e-8 |
| Predictions after independently computed steps | 1.37e-6 | 1.04e-6 |
| Loss after independently computed steps | 1.35e-6 | 5.98e-8 |
| Central finite differences | 1.22e-4 | 4.03e-5 |

For independently computed steps, raw weights differed by up to 3.96e-3
(Tactical) and 5.17e-3 (Strategic) in the reference batches. Gradients near
Adam's epsilon make these weights sensitive to Float32 rounding.

The ML and Swarm Mix suites passed with 75 and 24 tests, respectively, and
both format checks passed. The Node suites passed all 20 tests. The rebuilt
Popcorn deployment passed the Tactical learning, campaign learning, and
control suites in headless Chrome.

## Neural-only PUCT from fresh parameters

Both CPU EXLA runs use width 16, two heads, one board layer, three epochs per
round, three training seeds per round, and a three-round replay window.
The training suite contains 84 Act I combats per round. The paired evaluation
uses seeds 101–104, with 28 Act I combats per character and eight cases each
for tradeoff and lethal. Mean HP fraction includes losses. The initial model
uses a vocabulary built from the opening frames of the first training round.
Both the initial and trained models use the same simulator consequence inputs.

### Run A

The v4 manifest uses three rounds and eight simulations per decision. The
command took **238.74 s**, including compilation and all six evaluations.
Training self-play won 5, 6, and 5 of 84 combats in its three rounds.
No training or evaluation combat reached the decision cap.

| Policy | Act I | Ironclad | Silent | Defect | Watcher | Mean HP fraction | Tradeoff | Lethal | Evaluation (s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Random | 56/112 | 13/28 | 12/28 | 20/28 | 11/28 | 0.303472 | 0/8 | 0/8 | 0.64 |
| Greedy | 80/112 | 24/28 | 14/28 | 23/28 | 19/28 | 0.480853 | 4/8 | 8/8 | 0.61 |
| Initialized policy | 4/112 | 0/28 | 0/28 | 4/28 | 0/28 | 0.009921 | 0/8 | 0/8 | 6.12 |
| Initialized MCTS | 5/112 | 0/28 | 0/28 | 5/28 | 0/28 | 0.018849 | 0/8 | 0/8 | 37.53 |
| Trained policy | 4/112 | 0/28 | 0/28 | 4/28 | 0/28 | 0.007937 | 0/8 | 0/8 | 5.56 |
| Trained MCTS | 6/112 | 0/28 | 0/28 | 6/28 | 0/28 | 0.012897 | 0/8 | 0/8 | 35.56 |

| Round | Epoch 1 | Epoch 2 | Epoch 3 | Training decisions including replay |
| --- | ---: | ---: | ---: | ---: |
| 1 | 0.982271 | 0.967571 | 0.949678 | 3,261 |
| 2 | 0.920004 | 0.917901 | 0.917881 | 6,289 |
| 3 | 0.914009 | 0.911934 | 0.910557 | 9,439 |

Trained MCTS gained one Defect win, lost mean terminal HP, and remained below
random Act I play. Both tactical probes stayed at 0/8 despite the falling
training loss.

Evaluation artifact `25da119bb5f2293eccdd817476d891b1ee0b62b6cacbda9e56610f58aa0b7f98`.
Final checkpoint `e85829706f2e5bc0aa7a43d79c0686e36bacd4bbb6a9aab914ce007adc885aa1`.
The full timed log and checkpoint are in `ml/artifacts/pure-mcts/`.

### Run B

Run B started from fresh parameters with 16 simulations per decision and six
rounds. It kept Run A's first three seed intervals and added 91–93, 121–123, and
151–153. Its manifest and timed log are
`ml/artifacts/pure-mcts/tactical-scaled.json` and
`ml/artifacts/pure-mcts/run-b.log`. The command took **614.71 s**, including all
six evaluations. The verification suites overlapped part of the training
commands. Training self-play won 5, 8, 11, 12, 10, and 17 of 84 combats. No
training or evaluation combat reached the decision cap.

| Policy | Act I | Ironclad | Silent | Defect | Watcher | Mean HP fraction | Tradeoff | Lethal | Evaluation (s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Random | 56/112 | 13/28 | 12/28 | 20/28 | 11/28 | 0.303472 | 0/8 | 0/8 | 0.65 |
| Greedy | 80/112 | 24/28 | 14/28 | 23/28 | 19/28 | 0.480853 | 4/8 | 8/8 | 0.60 |
| Initialized policy | 4/112 | 0/28 | 0/28 | 4/28 | 0/28 | 0.009921 | 0/8 | 0/8 | 6.27 |
| Initialized MCTS | 4/112 | 0/28 | 0/28 | 4/28 | 0/28 | 0.013889 | 0/8 | 0/8 | 69.76 |
| Trained policy | 7/112 | 0/28 | 0/28 | 7/28 | 0/28 | 0.027778 | 0/8 | 0/8 | 5.62 |
| Trained MCTS | 19/112 | 0/28 | 0/28 | 16/28 | 3/28 | 0.073413 | 0/8 | 0/8 | 67.35 |

| Round | Epoch 1 | Epoch 2 | Epoch 3 | Training decisions including replay |
| --- | ---: | ---: | ---: | ---: |
| 1 | 0.980101 | 0.970274 | 0.968694 | 3,192 |
| 2 | 0.958309 | 0.950973 | 0.948763 | 6,172 |
| 3 | 0.955959 | 0.953090 | 0.951385 | 9,315 |
| 4 | 0.947924 | 0.946013 | 0.944688 | 9,129 |
| 5 | 0.942438 | 0.939115 | 0.937449 | 9,482 |
| 6 | 0.941500 | 0.939894 | 0.938684 | 9,562 |

Trained MCTS gained 15 Act I wins over its initialization, concentrated in
Defect and Watcher. Random still won 37 more combats. Tradeoff and lethal
remained at 0/8. Neither budget met the learning target.

Evaluation artifact `1e6666925def89da04dba96b1fceaa3fcedbd568d11fd9d30f439112fb2f7b81`.
Final checkpoint `bafc0a749d3dd18539a846eabcb089173592e5084ff94082b9f2d86f7352891b`.

## Stage 1 Encode-Board-Once

The sections below record historical experiments. Reproduce their search
settings using the source revision and manifest pinned in each artifact.

The native v3 feature pipeline encodes each public board once per decision.
A dedicated value head reads the board, and the policy head combines board
features, action mechanics, normalized joins, and per-actor simulator deltas.
Tactical search reuses the caller's root previews.

All Stage 1 runs used EXLA on the CPU. Tactical evaluation paired seeds
101–104 across 112 Act I combats. Mean HP fraction includes losses. The eight
tradeoff cases split evenly between attack and idle intent. The eight lethal
cases include four Bash → Strike cases. Policy evaluation time covers the
listed policy and all evaluated suites. Command time includes training where
applicable, compilation, and evaluation.

Experiment A held width 16, two heads, one board layer, and rollout weight 0.3
fixed. Variant 3a disabled action cross-attention and variant 3b enabled it.
The 3a MCTS matched the v4 reference at 97 wins and led 3b by four wins, so
3a advanced to Strategic v4 and Experiment B. The Strategic comparison used
v4's five campaign training rounds and Ironclad evaluation seeds 101–108.
It started Tactical from the final 3a checkpoint and trained a width-12,
two-head Strategic model with cross-attention disabled. The reported campaign
uses the final reward and campfire scalar encoding.

Experiment B used 3a at width 32, four heads, and two board layers. Each of
the three width-32 checkpoints has 27,308 parameters, including 3,032 tag
embedding parameters. The 0.3 reference kept v4's uniform-prior, random
rollout cold start. The zero-rollout run used uniform priors and the existing
leaf estimate in Round 1, then the trained value head in Rounds 2–3. Its
Round 1 checkpoint scored 90/112 with MCTS, triggering the bootstrap run.
That run blended 30% random rollouts with the estimate in Round 1, then used
rollout weight 0.0 for Rounds 2–3 and evaluation.

The frozen width-32 checkpoint went from 96 to 94 Act I wins when rollout
weight fell from 0.3 to 0.0. Trained MCTS evaluation took 47.70 s, down from
52.24 s (8.7% less time). The full evaluation command took 81.08 s, down from
85.55 s (5.2% less time). Training from scratch at 0.0 took 272.90 s, down
from 285.51 s for the 0.3 reference (4.4% less time), and finished at 94 wins.
The Round 1 bootstrap recovered one win, finishing at 95. All final trained
MCTS variants completed both Tactical probes at 8/8.

### Tactical

| Run | Policy | Act I | Ironclad | Silent | Defect | Watcher | Mean HP fraction | Tradeoff | Lethal | Policy eval (s) | Command (s) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| v4 baseline | trained_policy | 95/112 | 26/28 | 19/28 | 28/28 | 22/28 | 0.6653 | 8/8 | 5/8 | 29.58 | 539.31 |
| v4 baseline | trained_mcts | 97/112 | 26/28 | 19/28 | 28/28 | 24/28 | 0.6633 | 8/8 | 8/8 | 66.22 | 539.31 |
| 3a | trained_policy | 94/112 | 26/28 | 19/28 | 27/28 | 22/28 | 0.6728 | 8/8 | 1/8 | 16.04 | 271.74 |
| 3a | trained_mcts | 97/112 | 26/28 | 21/28 | 27/28 | 23/28 | 0.6851 | 8/8 | 8/8 | 43.58 | 271.74 |
| 3b | trained_policy | 89/112 | 27/28 | 19/28 | 23/28 | 20/28 | 0.5676 | 8/8 | 2/8 | 18.27 | 289.07 |
| 3b | trained_mcts | 93/112 | 26/28 | 20/28 | 24/28 | 23/28 | 0.6522 | 8/8 | 8/8 | 45.57 | 289.07 |
| W32 train 0.3 | trained_policy | 87/112 | 23/28 | 20/28 | 25/28 | 19/28 | 0.6080 | 4/8 | 5/8 | 18.71 | 285.51 |
| W32 train 0.3 | trained_mcts | 96/112 | 26/28 | 21/28 | 27/28 | 22/28 | 0.6808 | 8/8 | 8/8 | 42.12 | 285.51 |
| W32 frozen 0.3 | trained_policy | 87/112 | 23/28 | 20/28 | 25/28 | 19/28 | 0.6080 | 4/8 | 5/8 | 19.78 | 85.55 |
| W32 frozen 0.3 | trained_mcts | 96/112 | 26/28 | 21/28 | 27/28 | 22/28 | 0.6808 | 8/8 | 8/8 | 52.24 | 85.55 |
| W32 frozen 0.0 | trained_policy | 87/112 | 23/28 | 20/28 | 25/28 | 19/28 | 0.6080 | 4/8 | 5/8 | 20.91 | 81.08 |
| W32 frozen 0.0 | trained_mcts | 94/112 | 26/28 | 21/28 | 25/28 | 22/28 | 0.6594 | 8/8 | 8/8 | 47.70 | 81.08 |
| W32 train 0.0 | trained_policy | 90/112 | 24/28 | 20/28 | 26/28 | 20/28 | 0.5955 | 0/8 | 8/8 | 17.65 | 272.90 |
| W32 train 0.0 | trained_mcts | 94/112 | 25/28 | 20/28 | 28/28 | 21/28 | 0.6634 | 8/8 | 8/8 | 39.61 | 272.90 |
| W32 round 1 at 0.0 | trained_policy | 88/112 | 22/28 | 21/28 | 26/28 | 19/28 | 0.5567 | — | — | 21.17 | 81.31 |
| W32 round 1 at 0.0 | trained_mcts | 90/112 | 26/28 | 19/28 | 25/28 | 20/28 | 0.6522 | — | — | 48.02 | 81.31 |
| W32 bootstrap 0.3 → 0.0 | trained_policy | 89/112 | 22/28 | 21/28 | 26/28 | 20/28 | 0.5951 | 4/8 | 4/8 | 18.28 | 274.70 |
| W32 bootstrap 0.3 → 0.0 | trained_mcts | 95/112 | 26/28 | 20/28 | 26/28 | 23/28 | 0.6712 | 8/8 | 8/8 | 40.02 | 274.70 |

One bootstrap direct-policy Act I combat reached the decision limit. It remains
in the 112-combat denominator.

### Tactical training loss by epoch

| Training run | Round 1 | Round 2 | Round 3 |
| --- | --- | --- | --- |
| v4 baseline | 1.05297 → 0.96965 → 0.90965 | 0.84355 → 0.78344 → 0.77184 | 0.74846 → 0.74010 → 0.73587 |
| 3a | 0.98604 → 0.88966 → 0.85981 | 0.81078 → 0.78948 → 0.77314 | 0.74446 → 0.73052 → 0.72054 |
| 3b | 1.00740 → 0.89525 → 0.86162 | 0.82208 → 0.78199 → 0.75980 | 0.73943 → 0.73135 → 0.72622 |
| W32 train 0.3 | 1.02292 → 0.94621 → 0.92904 | 0.91570 → 0.90028 → 0.87047 | 0.83831 → 0.81922 → 0.80328 |
| W32 train 0.0 | 1.02004 → 0.90939 → 0.89048 | 0.87150 → 0.83612 → 0.82318 | 0.80227 → 0.78631 → 0.77372 |
| W32 bootstrap 0.3 → 0.0 | 1.04626 → 0.95507 → 0.91286 | 0.91030 → 0.89791 → 0.88470 | 0.83712 → 0.83125 → 0.81086 |

### Strategic

| Campaign | Strategy | Mean floors cleared | Act I / II / III boss clears | Combat win rate | Command (s) |
| --- | --- | ---: | ---: | ---: | ---: |
| v4 baseline | random | 6.625 | 0 / 0 / 0 | 74.19% (23/31) | 685.05 |
| v4 baseline | heuristic | 11.125 | 1 / 0 / 0 | 83.72% (36/43) | 685.05 |
| v4 baseline | trained | 7.625 | 0 / 0 / 0 | 78.95% (30/38) | 685.05 |
| 3a | random | 6.625 | 0 / 0 / 0 | 76.67% (23/30) | 546.62 |
| 3a | heuristic | 9.625 | 0 / 0 / 0 | 81.58% (31/38) | 546.62 |
| 3a | trained | 9.000 | 0 / 0 / 0 | 75.76% (25/33) | 546.62 |

Trained Strategic cleared 9.000 floors on average, up from 7.625 in v4. Its
combat win rate fell from 78.95% to 75.76%, and all eight campaigns ended in
losses. Random and Heuristic each reached the combat decision limit in one
campaign.

### Evaluation artifacts

| Run | Evaluation | Final or evaluated Tactical checkpoint |
| --- | --- | --- |
| Tactical v4 baseline | `44c091a95f780b7e4bef3cb207e3d7354f1f6e485a0557e6c6928e2573406bbe` | `1e4aa395334a59245cd79e8def280999f6359a6144a6446faa8fbce7d6a15d6e` |
| 3a | `5eef970a5910ef31d90c4449bd56733d5e1b8714c20ec013c408af135c5f1e67` | `fa1c8587ea9c702b27106f4297f045c4eacf07eba648505ab3bab04afced3d3e` |
| 3b | `ff6f6626510c374ae0bbff79a04f7159fc5aa220d3faba21edaa9ab35b5463a2` | `1aed8a0ecfdcf1e6dfebb50baa1fcd5fde38161fb2618302fca248b98becf5d5` |
| W32 train 0.3 | `e37b5f10f360335adf543a6963a6541dbe06626ce7b25b0135851e96f7d55e47` | `0a0ab567af49d318e77f2ed8fbab21666de1479df087721205c064e3a2c0e2c3` |
| W32 frozen 0.3 | `b9e5388d030d742474dd84e0d39e530ab67b22d87a086cb75a9a28408361f50b` | `0a0ab567af49d318e77f2ed8fbab21666de1479df087721205c064e3a2c0e2c3` |
| W32 frozen 0.0 | `c4587ed5ef121fb73577ed84ea2d597e2c3a1188a3f92f8e05202e436b92e526` | `0a0ab567af49d318e77f2ed8fbab21666de1479df087721205c064e3a2c0e2c3` |
| W32 train 0.0 | `299e128506aa273124a43a9d6a956d6342de60e5d87e7e8e751dc8e24ae5c58f` | `692abebff2aeb27edd85c3993b30fbddf8ca38362bcd252193ae02472855f207` |
| W32 round 1 at 0.0 | `05807bcd36f242603b5c99632a9bbe72ea0d2fc13f1328d3766934f105964aa7` | `68d786b9883d88381e319ff0cf1864ab743bb3898f192cf81c87cb589eed0425` |
| W32 bootstrap 0.3 → 0.0 | `1825a27c4b0df0eadd407d0090753dfbd2ac3850016941368a3a9328ffac07e0` | `2bcf1a19d8bf95bc4115c8046e894123e8ee00c840e24af0d30b5b1c4bfaba89` |
| Strategic v4 baseline | `5e4777be3f95652f6687ed0644fe45f002ddda88ed64ff2202758cd7b76b2945` | `66cc8ac65151c565b051e925dc9e867ffca8d1868cab55dbf28dfff183a1c63b` |
| Strategic 3a | `5608336ee1d63c7510e034cd2e575b2f32631105399b7df4046561114ad32793` | `d47ce7c4528d92a7b0f475745bbefbcfbfb008c6269bb4d0b3bf3bbccf39faa5` |

The Stage 1 manifests, timed logs, checkpoints, and evaluations are in
`ml/artifacts/board-once/`. Use `--manifest` and `--root` from `ml/` with
`MIX_OS_CONCURRENCY_LOCK=0 mix spire.tactical` or
`MIX_OS_CONCURRENCY_LOCK=0 mix spire.strategic`. The frozen tests additionally
pass `--checkpoint`. The campaign passes `--tactical-checkpoint` with 3a's
final Tactical checkpoint.

Formatting and all 72 native ML tests passed. Stage 2 covers the legacy wire
and export tests in `test/export_test.exs` and `test/swarm_learner_test.exs`.

## v4 public-choice preview rerun

The unified four-character [v4 manifest](tactical.v4.json) was retrained at
`7082cd16` with bounded public-choice resolution in enemy-turn HP previews.
Evaluation paired policies on seeds 101–104. Act I cells show wins and mean
terminal HP, including losses. No evaluation cases truncated.

| Policy | Sims | Act I overall | Ironclad | Silent | Defect | Watcher | First-turn lethal | Attack intent | Idle intent |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Trained policy | 0 | 95/112 (6.18) | 26/28 (7.64) | 19/28 (5.04) | 28/28 (7.00) | 22/28 (5.04) | 5/8 | 4/4 | 4/4 |
| Rollout MCTS | 8 | 95/112 (6.14) | 26/28 (7.57) | 21/28 (5.46) | 28/28 (6.75) | 20/28 (4.79) | 8/8 | 4/4 | 4/4 |
| Trained MCTS | 8 | 97/112 (6.17) | 26/28 (8.00) | 19/28 (4.68) | 28/28 (6.71) | 24/28 (5.29) | 8/8 | 4/4 | 4/4 |

| Artifact | SHA-256 |
| --- | --- |
| Experiment | `84ea357866013c2617631c6a3e2a8e04e41b513627706b2535ad4987623702a6` |
| Paired evaluation | `44c091a95f780b7e4bef3cb207e3d7354f1f6e485a0557e6c6928e2573406bbe` |
| Round 1 trajectories | `079fbec76034f4ca200d7a266d92f323fbe76f73f8bbd2616bb349de13b93f3d` |
| Round 1 checkpoint | `3721806fd10acd9762120ab4baa23ed67078e29c7de4f5a95c645bc258ac3678` |
| Round 2 trajectories | `235129ee08d48606bed33a0d3703a6fb62123de0543b6d593371c820166cff10` |
| Round 2 checkpoint | `5311acdd6586857e6b2130f181e6d41b24238642bf9d99281d03f4a4b0adc9fa` |
| Round 3 trajectories | `5d25489f762a5eab2b508f70702e4eecb96b8d5c92dc08b2a6d77ff394c8d760` |
| Round 3 checkpoint | `1e4aa395334a59245cd79e8def280999f6359a6144a6446faa8fbce7d6a15d6e` |

## v4 unified four-character training

The [v4 manifest](tactical.v4.json) trained one checkpoint for Ironclad, Silent,
Defect, and Watcher at revision `e6559962`. Evaluation paired policies on seeds
101–104. Act I cells show wins out of cases and mean terminal HP in parentheses,
including losses. The lethal and trade-off probes use their fixed templates and
are reported across seeds. No evaluation cases truncated.

| Policy | Sims | Act I overall | Ironclad | Silent | Defect | Watcher | First-turn lethal | Attack intent | Idle intent |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Random legal | 0 | 56/112 (2.80) | 13/28 (2.89) | 12/28 (2.11) | 20/28 (4.43) | 11/28 (1.79) | 0/8 | 0/4 | 0/4 |
| Greedy preview | 0 | 80/112 (4.48) | 24/28 (6.18) | 14/28 (2.79) | 23/28 (5.07) | 19/28 (3.89) | 8/8 | 0/4 | 4/4 |
| Initialized policy | 0 | 9/112 (0.29) | 0/28 (0.00) | 0/28 (0.00) | 9/28 (1.14) | 0/28 (0.00) | 0/8 | 0/4 | 0/4 |
| Trained policy | 0 | 91/112 (6.09) | 26/28 (7.61) | 18/28 (4.75) | 27/28 (6.89) | 20/28 (5.11) | 5/8 | 4/4 | 4/4 |
| Rollout MCTS | 4 | 92/112 (5.76) | 25/28 (7.32) | 19/28 (4.36) | 28/28 (6.25) | 20/28 (5.11) | 8/8 | 4/4 | 4/4 |
| Trained MCTS | 4 | 92/112 (5.96) | 27/28 (7.86) | 19/28 (4.68) | 26/28 (6.25) | 20/28 (5.07) | 8/8 | 4/4 | 4/4 |
| Initialized MCTS | 8 | 85/112 (5.37) | 24/28 (7.04) | 14/28 (3.93) | 27/28 (6.39) | 20/28 (4.11) | 8/8 | 4/4 | 4/4 |
| Rollout MCTS | 8 | 94/112 (6.09) | 26/28 (7.57) | 20/28 (5.25) | 28/28 (6.75) | 20/28 (4.79) | 8/8 | 4/4 | 4/4 |
| Trained MCTS | 8 | 95/112 (6.28) | 27/28 (8.04) | 18/28 (4.96) | 28/28 (6.89) | 22/28 (5.21) | 8/8 | 4/4 | 4/4 |

Training and the initial eight-simulation evaluation took 510.78 s. Checkpoint
re-evaluation took 79.30 s at four simulations and 112.27 s at eight.

| Artifact | SHA-256 |
| --- | --- |
| Experiment | `7023c78479a950d20c5ff45db178e905ba93c19618038c2e39019d9d8ce06faa` |
| Initial paired evaluation, 8 simulations | `2e39f9cbc51855a94065325efabaa285186f65a902d8210db94e58a49463ec90` |
| Checkpoint paired evaluation, 4 simulations | `4d2848cb3c515964a1c25b8f9b6d45da45391d275c8602da01c31dc9dc7043a3` |
| Checkpoint paired evaluation, 8 simulations | `05d21ec8088e8e4020bb15e5399dd04a1fcfe2a908e63881883f7b0db4612938` |
| Round 1 trajectories | `ea4bdf6f4e3ac08da402eee247a03de2cbdcaa8504f4deddc9034222486c7a03` |
| Round 1 checkpoint | `fecde3ba06b5935e7fe44d0a7a487743714a74f0c12b7aeda140f8071f7bedb5` |
| Round 2 trajectories | `015dc9614f872f5f480be2998960161e64639c770e3026474665dcaac715439f` |
| Round 2 checkpoint | `abdcea041471f603bf083a822bd5013511644c647dda41914152a385c255817f` |
| Round 3 trajectories | `96c7d7b0e98326a3a8ea99ed7e3037d280c90b42887d1a4b661e05faa4af8764` |
| Round 3 checkpoint | `dc4f92a718bb393cff845294b725ee3c530ebd8bcea8a44182e9a86744ad4dde` |

## v3 preview-guided training

The [v3 manifest](tactical.v3.json) trained on preview-guided search targets
at revision `f9a1c5d5`. Evaluation paired all policies on seeds 101–108.
Search rows use the indicated simulation budget. Direct policies use zero
simulations. Mean HP includes losses, and no evaluation case truncated.

| Policy | Sims | Act I wins | Act I mean HP | First-turn lethal | Attack intent | Idle intent |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Random legal | 0 | 21/56 | 1.91 | 2/16 | 0/8 | 1/8 |
| Greedy preview | 0 | 47/56 | 6.32 | 16/16 | 0/8 | 8/8 |
| Initialized policy | 0 | 42/56 | 5.57 | 16/16 | 0/8 | 8/8 |
| Trained policy | 0 | 54/56 | 7.91 | 14/16 | 8/8 | 8/8 |
| Initialized MCTS | 32 | 52/56 | 7.84 | 16/16 | 8/8 | 8/8 |
| Unguided MCTS | 32 | 54/56 | 8.09 | 16/16 | 8/8 | 8/8 |
| Trained MCTS | 32 | 53/56 | 7.98 | 16/16 | 8/8 | 8/8 |
| Rollout MCTS | 4 | 52/56 | 7.77 | 16/16 | 8/8 | 8/8 |
| Trained MCTS | 4 | 55/56 | 8.21 | 16/16 | 8/8 | 8/8 |

At zero simulations the trained policy improved from v2's **0/8** to
**8/8** on attack intent, with two damage dealt and zero HP lost per case.
Four-simulation trained MCTS recovered both missed lethal cases and won
23/24 drafted elite combats. These comparisons use one trained checkpoint.
Training plus the 32-simulation evaluation took 509.90 s. Re-evaluation
with four simulations at the same depth of 32 took 35.85 s.

| Artifact | SHA-256 |
| --- | --- |
| Experiment | `1bf58f356666a6cee44debcb1be17b73cbcca27ca4fb046c03a4ca035300c998` |
| Paired evaluation, 32 simulations | `02b0d659fba122e5ae441b4ade7274c716c81b0782c2de21af24690d5593f212` |
| Paired evaluation, 4 simulations | `d91d0b6fe7dfb1104ddc1bd6750d60ef806684183e639f5ad0f2108c4922c6fd` |
| Round 1 trajectories | `972ccc77128e0bf2c9b550bc725162add52335b044fcc5cb4af9483083c10095` |
| Round 1 checkpoint | `bad7e3993b342002236bab4717ba46a9d65c182fa16f4399acbae626cb83d335` |
| Round 2 trajectories | `4b8517b56c13b5d128e82614bfcc20548c2f11ca16a551d8463de6df9434cd3b` |
| Round 2 checkpoint | `60724888a2bb51a87639c4e357bcffba90104c649c9319bc9afac5155b4941b4` |
| Round 3 trajectories | `e91e642fb6fca1b8f578ad60754af03a1e0edb04ce03a497fe4f337c97fa2dae` |
| Round 3 checkpoint | `7a7a9f1d3bb6d5821f3a31d4ca120badb21764050c856b35800e1c1dadcba669` |

## v2 final search configuration

The final trained MCTS met all three exit criteria on the paired evaluation
seeds 101–108. It won **52/56 Act I combats** with **7.68 mean HP**, versus
Greedy's **47/56** and **6.32**. It scored **16/16** on both first-turn
lethal and Damage-vs-Block. No evaluation combat truncated.

| Policy | Act I wins | Act I mean HP | First-turn lethal | Attack intent | Idle intent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Greedy preview | 47/56 | 6.32 | 16/16 | 0/8 | 8/8 |
| Trained policy | 53/56 | 7.45 | 16/16 | 0/8 | 8/8 |
| Rollout MCTS with the same previews and lethal proof | 53/56 | 7.84 | 16/16 | 8/8 | 8/8 |
| Trained policy/value MCTS with previews and lethal proof | 52/56 | 7.68 | 16/16 | 8/8 | 8/8 |

On the original four-encounter subset, the final trained MCTS won 31/32
with 9.16 mean HP versus Greedy's 30/32 and 7.88. On the drafted elite
subset it won 21/24 versus Greedy's 17/24. It dealt two damage into the
attack intent and three into the idle intent while losing zero HP in
both variants.

The [preview manifest](tactical.preview.v1.json) reuses the final v2
checkpoint. Before running MCTS it checks for a deterministic same-turn
win, exploring at most four actions and 32 additional previews. Otherwise
it mixes a public consequence prior into the root. Block credit comes from
the difference between two simulator previews of the enemy turn, one after
playing the candidate and one after passing immediately. This preserves the
distinction between damage absorbed by Block and HP loss that bypasses it.
Search falls back to its regular estimates when the preview needs hidden
chance or an unresolved choice.

Both 0.75 and 0.90 preview weights scored 16/16 on development seeds 201–208.
The 0.75 weight was selected for the final run. Without a preview prior, the
trained search scored 8/16 on those development cases. On evaluation seeds
101–108, the 0.75 prior by itself raised trade-off to 16/16, but spent
energy on Block in some solvable lethal positions and fell to 4/16 lethal.
The bounded proof restores priority for a verifiable turn kill.

The direct trained policy continued to miss attack-intent cases. The
model-free search using the same previews and proof also solved both tactical
objectives and had a small Act I edge over the final trained search. The
comparison establishes that the final agent beats Greedy on these seeds, and
that the solver and previews explain the tactical gains. Generalization
beyond the two turn templates, seven encounter recipes, and one training
initialization remains unmeasured. The final trained search took 104.10 s
across all 88 cases at 32 simulations, including its deterministic search.

The final evaluation artifact is
`6438295264d0559d74d6b2f0da221c6f2fafb64716229f635cf6c0acb69f4169`
from source revision `cd0616b1`.

Run from `ml/` using the local checkpoint listed below. Running the v2
manifest first produces a checkpoint under the current source and dependency
provenance.

```sh
mix spire.tactical --manifest experiments/tactical.v2.json
mix spire.tactical --manifest experiments/tactical.preview.v1.json --checkpoint CHECKPOINT_SHA256
```

## Expanded Act I and replay training

The [v2 manifest](tactical.v2.json) uses the four original starter-deck
encounters plus Gremlin Nob, Lagavulin, and three Sentries with a drafted
Ironclad deck. Evaluation pairs policies on all 56 combats from seeds 101–108.
The two turn suites use 16 cases each. Mean HP includes losses.

| Policy | Act I wins | Act I mean HP | First-turn lethal | Damage and Block |
| --- | ---: | ---: | ---: | ---: |
| Random legal | 21/56 | 1.91 | 2/16 | 1/16 |
| Greedy preview | 47/56 | 6.32 | 16/16 | 8/16 |
| Unguided MCTS | 40/56 | 6.36 | 13/16 | 9/16 |
| Initialized policy | 43/56 | 5.80 | 16/16 | 8/16 |
| Initialized MCTS | 45/56 | 6.84 | 16/16 | 8/16 |
| Trained policy | 53/56 | 7.45 | 16/16 | 8/16 |
| Trained MCTS | 56/56 | 7.39 | 16/16 | 7/16 |

Search used 32 simulations and a 32-action rollout horizon. Guided leaves
blended the model's win and HP estimates with rollout estimates using 70%
rollout weight. The v2 trained MCTS missed all eight attack-intent trade-off
cases and passed seven of the eight idle cases.

| Round | Completed | Wins | New decisions | Replay decisions | First → last loss |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 66 | 52 | 1,530 | 1,530 | 1.11747 → 1.05526 |
| 2 | 66 | 54 | 1,404 | 2,934 | 1.04344 → 1.01709 |
| 3 | 66 | 62 | 1,283 | 4,217 | 1.00418 → 0.99927 |

No training episodes truncated. The first two turns sample the visit
distribution. Later turns choose the highest-visit action. All nontruncated
decisions retain their visit distributions and terminal labels. Training
continued the same initialization and Adam state across rounds.

| Artifact | SHA-256 |
| --- | --- |
| v2 experiment | `7701f6a07852bf7fbc0040eca596fa1a4a6faea1828f78a462850af8fec058b3` |
| v2 evaluation | `53c7b9c100c2ac52edb47adc74e7ec70b31eea827896f3efd0c0a1c15d69b0f8` |
| v2 final checkpoint | `f21aab8dc16c3bd78bb48fec0c0569ed78f46fe6eaa97c5c67c0c95d9b8f5a0c` |

## Diagnosis of the original experiment

- The old cutoff awarded zero win credit to ongoing fights and credited their
  current HP. At 12 simulations, extending depth from 16 to 48 raised unguided
  MCTS from 9/32 to 18/32 wins on the original Act I cases, with one truncated
  fight. Raising simulations from 12 to 48 at depth 16 also reached 18/32.
  Mandatory discard choices used part of the action horizon. With a live
  cutoff estimate based on enemy HP progress and player HP, a prior floor,
  seeded tie-breaking and rollout traversal through engine actions,
  unguided search on those cases reached 28/32 at 12 simulations and depth 16
  and 31/32 at 48 simulations and depth 32.
- The original initialized checkpoint had exact top-logit ties on 240 of
  603 Act I decisions. Reversing the tie preference and choosing ties with a
  seeded draw each reproduced 30/32 and 7.53 mean HP. In the trade-off probe,
  both attacks scored approximately 0.28 probability against approximately
  0.22 for Block under both intents. The favorable initialized action ranking
  is specific to this initialization and suite.
- The selected attack appears in the enemy move body and the player HP and
  Block quantities are present in the entity inputs. Ordinary
  `end_turn` previews stop at the discard decision, leaving exact HP loss
  unset. Following the deterministic public discard sequence gives 1 HP
  loss against the attack and 0 against idle. Playing Block before passing
  drops the attack loss to 0. The preview stops if hidden chance or another
  choice occurs before the enemy turn finishes.
- Profiling 603 direct initialized-policy calls over the original 32 Act I
  combats took 5.88 s. Model preparation used 0.52 s, tensor packing 1.57 s,
  and EXLA execution plus output readback 3.43 s, including compilation.
  The other 0.36 s covered preview generation, stepping the simulator, and
  benchmark overhead. The original 58–60 s guided search totals covered
  all 64 cases, including both turn suites.
- Combat workers prepare leaf frames in parallel and share an EXLA inference
  call. The encoder prepares shared cards and powers once per target and
  pools identical mechanics tokens once per batch. With the v2 checkpoint on
  the original 32 Act I cases at 12 simulations and depth 16, trained MCTS
  took 17.95 s with one worker and 14.15 s with four. All paired aggregate
  and per-encounter metrics matched, including 31/32 wins and 8.31 mean HP
  for trained MCTS. Each search run followed a direct-policy pass using the
  same predictor. The first batching implementation, which packed and prepared
  requests on one server, had taken 51.13 s with eight workers versus 44.88 s
  with one on an initialized checkpoint.

Search still samples the hidden draw order and gameplay RNG independently
for each simulation. Model inference consumes public frames and deterministic
previews. The timings are local arm64 measurements.

## Original experiment

Two rounds of EXLA CPU self-play training improved guided MCTS from **13/32 to
20/32 Act I wins** and from **2.78 to 3.78 mean HP**. The trained policy used
directly fell from **30/32 to 24/32 wins**, and its mean HP fell from **7.53 to
6.19**. The greedy baseline led the Act I comparison with **30/32 wins** and
**7.88 mean HP**. Training left both guided MCTS tactical scores unchanged.

### Paired evaluation

Every policy played the same starting scenarios with evaluation seeds 101–108.
HP is measured on the simulator's 12-point Ironclad scale, averaging wins
and losses. No evaluation combat reached the 80-decision cap.

| Policy | First-turn lethal | Damage and Block objective | Act I wins | Act I mean HP |
| --- | ---: | ---: | ---: | ---: |
| Random legal | 2/16 | 1/16 | 14/32 (43.8%) | 2.41 |
| Greedy preview | 16/16 | 8/16 | 30/32 (93.8%) | 7.88 |
| Unguided MCTS | 12/16 | 5/16 | 9/32 (28.1%) | 1.94 |
| Initialized policy | 16/16 | 8/16 | 30/32 (93.8%) | 7.53 |
| Trained policy | 16/16 | 8/16 | 24/32 (75.0%) | 6.19 |
| Initialized policy/value MCTS | 16/16 | 8/16 | 13/32 (40.6%) | 2.78 |
| Trained policy/value MCTS | 16/16 | 8/16 | 20/32 (62.5%) | 3.78 |

- Lethal requires spending the available energy on attacks. One hand needs
  three Strikes, and the other needs Bash before Strike to exploit Vulnerable.
- The trade-off objective requires zero HP loss through the enemy turn and
  at least two damage against an attack intent or three damage against an
  idle intent. Both versions start with the same hand. Mean damage and mean
  HP lost were 3.00 and 0.50 for greedy and for all four model configurations,
  1.56 and 0.38 for unguided MCTS, and 0.63 and 0.25 for random legal play.
- The Act I suite consists of easy Jaw Worm, Cultist, two Louse, and medium
  Jaw Worm with an Ironclad starter deck and Burning Blood.

All search policies used 12 simulations per decision and a depth cap of 16
actions. Unguided leaves used uniform random rollouts and treated ongoing
combat at the cap as zero wins with current HP. Guided leaves used the model's
win and HP predictions. Evaluation time was 28.47 seconds for unguided MCTS,
58.36 seconds for initialized MCTS, and 60.17 seconds for trained MCTS on the
local arm64 host.

### Training and reproduction

Run from `ml/` with the [pinned manifest](tactical.v1.json).

```sh
MIX_ENV=accelerated mix spire.tactical
```

The 12-wide, two-head attention model used one initialization seed (41),
eight Adam epochs per round, and a learning rate of 0.003. Training continued
the optimizer state from the first round. Policy targets were root visit
fractions, and value targets were terminal win and terminal HP fraction. The
rounds used separate seed ranges and collected every completed episode.

| Round | Rollout guide | Seeds | Wins | Labeled decisions | First → last epoch loss |
| --- | --- | --- | ---: | ---: | ---: |
| 1 | Uniform priors, random rollouts | 1–3 | 17/24 | 598 | 1.1015 → 1.0009 |
| 2 | Round 1 model | 31–33 | 15/24 | 558 | 1.0040 → 0.9630 |

Local artifacts record the source digests and runtime provenance. The
pipeline source is available in commit `b9801df8`.

| Artifact | SHA-256 |
| --- | --- |
| Experiment | `8c4adab617eeaad1d535b787a949a0e0b06a258ce39e86ea392f4bd9ffdc3e4e` |
| Round 1 trajectories | `d1067dddc13e7b7d52d7b93041d93e53fe6f71f0acc1e85f5ef0e8ccd4240fab` |
| Round 1 checkpoint | `df8eb0bd06811def57e00cec5789406f20d4c44bb48cfcc18a58620f4be61bf3` |
| Round 2 trajectories | `029b4ed092f28f8a965172766b460495dd9403a200b8bcb78c7d723871694b0f` |
| Round 2 checkpoint | `837ee8d86e7f89eec74f497e8d029c21fe5874d1ad08f4e52ff7c3da4d5669a9` |
| Evaluation | `26dd707d5ba0b13aa2d917721f7c70d9ed53ff9f5b9c3c575a93ee9e8b19a1b0` |

The evaluation holds out seeds within the same four tactical templates and
four encounters used in training. The observed gains apply to this small
paired suite at one search budget and one initialization. Search uses a
public starting deck and covers solo positions where visible zones account
for draw membership, with no concealed potion deck.
