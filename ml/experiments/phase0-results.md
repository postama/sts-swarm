# Phase 0 reference results

## Mechanics transfer

The reference run trained on 642 transitions from 360 scenario seeds, including
138 defeats. Both learned models ran for five epochs on EXLA 1.0.0's CPU
compiler, using seeds 53, 127 and 991. Training took 1.2–2.1 seconds per model
after batch preparation, including first compilation for that training run.
Evaluation loaded all six saved checkpoints.

Delta MAE averages the errors for player HP, player Block, enemy HP and enemy
Block in game units. Brier score measures the squared error in enemy defeat
probability. Lower is better for both. The learned columns show the mean and
sample standard deviation across three training seeds.

| Slice | Used / attempted | Constant delta MAE | Pooled delta MAE | Attention delta MAE | Constant Brier | Pooled Brier | Attention Brier |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Validation | 129 / 129 | 0.865 | 0.985 ± 0.188 | 0.917 ± 0.100 | 0.179 | 0.131 ± 0.010 | 0.131 ± 0.020 |
| Held-out cards | 97 / 140 | 1.000 | 1.506 ± 0.398 | 1.492 ± 0.656 | 0.287 | 0.203 ± 0.008 | 0.220 ± 0.014 |
| Held-out relic | 96 / 96 | 0.730 | 0.973 ± 0.116 | 0.787 ± 0.151 | 0.153 | 0.147 ± 0.006 | 0.129 ± 0.008 |
| Held-out enemy | 172 / 172 | 0.871 | 1.026 ± 0.211 | 0.886 ± 0.031 | 0.169 | 0.114 ± 0.010 | 0.110 ± 0.022 |
| Held-out amounts | 145 / 145 | 1.600 | 1.720 ± 0.279 | 1.613 ± 0.100 | 0.231 | 0.167 ± 0.013 | 0.181 ± 0.030 |
| Held-out combinations | 165 / 165 | 1.038 | 1.769 ± 0.570 | 1.859 ± 0.578 | 0.267 | 0.201 ± 0.015 | 0.204 ± 0.023 |

Both learned models improved defeat Brier score relative to the constant
predictor on every held-out slice. The constant predictor had the lowest
average delta MAE on every slice. Attention beat pooled on four of five
held-out slices for average delta MAE and two of five for defeat. The results
leave structured delta transfer and a consistent attention advantage unvalidated.
Policy/value and MCTS remain gated.

These are single-enemy, controlled card-play probes. The card cohort
excluded 43 attempts at unresolved choices. Each of the relic and enemy
cohorts exercises one new entity, and the relic cohort measures prediction
with Wrist Blade equipped. The evaluation supplies no paired estimate of
the relic's causal effect. Rename invariance, hidden-state isolation, effect
order sensitivity and checkpoint round-trips are correctness checks.

## Native BEAM throughput

Apple Silicon arm64 macOS (Darwin 25.6.0), 12 logical processors, 12 online
BEAM schedulers, OTP 29 and Elixir 1.20.5. Rates are medians of three runs.
Each timing trial used the same 256 complete Jaw Worm combats and 128 distinct
public combat frames. Each rollout trial finished all 256 fights in 2,840
total decisions. Observation projection and single-frame tensorization were
timed independently.

| Workers | Complete combats/s | Engine decisions/s | Observations/s | Tensor encodings/s |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 2,713 | 30,096 | 7,443 | 329 |
| 4 | 3,311 | 36,734 | 8,740 | 2,187 |

## Artifact identifiers

| Artifact | SHA-256 |
| --- | --- |
| Dataset | `02013e4a91d2786421f2f3491201533d1bcf64f0607ed98979b97c62556f1482` |
| Training index | `d2527ee3f4d3be2b6b1063b3440e76601a228bae244e8715fdf4c9a826423b5c` |
| Evaluation | `a18c6c0d92c09142fcee19e4dfa7710424c2109a24ce528382f6f19212e62cdd` |
| Native benchmark | `416c527ee3e48b9fec8176efed946aa4aa88be50d25835beb0341fe28baa7a58` |

Simulator revision `5ac6b0859be1047fcb131de8a0620b0624098dac`.
The local artifacts contain per-target and per-seed metrics, coverage counts,
individual throughput trials, and checkpoint references. See [reproduction
commands](../README.md#reproduce-phase-0).
