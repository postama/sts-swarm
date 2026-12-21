# Tactical combat experiments

Clean baseline log for pure-AlphaZero combat self-play runs (`experiments/tactical.v4.json`). Pre-fix historical runs were retired when turning the corner to full pure-AlphaZero self-play and simulator rule fixes.

Run from `ml/`:

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.tactical --manifest experiments/tactical.v4.json
```

*No post-reset AlphaZero self-play runs recorded yet.*

## M7 · Forced Tactical training rows (value fitting & learner cost)

- **Baseline / handoff revision:** `5423f8b0` / `e364e176` (production learner, trainer, and simulator untouched).
- **Harness:** `swarm/web/forced_rows_experiment.mjs` (standalone Float32 `TacticalTrainer` comparison using `spire_wasm` `run_campaign`).
- **Environment:** macOS (`darwin` `arm64`), Apple M4 Pro (12 logical CPUs), 24 GiB RAM, Node `v25.8.1`.
- **Settings & checkpoint:** `freshCampaignModel(101)` (`model_revision`: `86087129eb56cb445299b1f1afbfe11322075058cbd247a945827df1d2fa5962`, `14,052` Tactical parameters, initial Adam `step = 0` with zeroed moments, cloned independently per arm); `width = 16`, `heads = 2`, `layers = 1`, `ascension = 0`, `character = "all"`, `simulations = 4`, `evaluation = false`, `learning_rate = 0.003`, `batch_size = 16`, `epochs = 3`, `train_shuffle_seed = 1001`, `repetitions = 3`.
- **Splits (disjoint by campaign seed):** Training seeds `1001–1048` (48 campaigns), held-out seeds `2001–2048` (48 campaigns).

### Reproduction command

```sh
node swarm/web/forced_rows_experiment.mjs --train-runs 48 --eval-runs 48 --train-seed 1001 --eval-seed 2001 --model-seed 101 --train-shuffle-seed 1001 --simulations 4 --repetitions 3
```

### Dataset and diagnostic reconciliation

Both splits reconciled exactly on every episode (`legalActions === 1` matched `trained_forced`; `legalActions > 1` matched `trained_search + trained_belief_fallback`).

| Split | Campaigns (W/L/T) | Completed combats (wins) | Forced rows (`= trained_forced`) | Multi-action rows (`= trained_search + fallback`) | Total rows | Forced share | Unfinished (`forced / search / fallback`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Train (`1001–1048`) | 48 (0/48/0) | 94 (46) | 1,054 | 2,074 (2,074 + 0) | 3,128 | 33.70% | 0 / 0 / 0 |
| Held-out (`2001–2048`) | 48 (0/48/0) | 88 (43) | 983 | 1,969 (1,969 + 0) | 2,952 | 33.30% | 0 / 0 / 0 |

All 94 training combats and all 88 held-out combats contributed both forced and multi-action rows.

### Held-out value prediction (2,952 rows / 88 combats: 983 forced, 1,969 multi-action)

| Arm & endpoint | Steps | Rows processed (batches; partial sizes) | Forced Win Brier | Forced HP MAE | Multi Win Brier | Multi HP MAE | All Win Brier | All HP MAE |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Init (both arms) | 0 | 0 | 0.254815 | 0.470032 | 0.254242 | 0.479564 | 0.254433 | 0.476390 |
| `all_rows` @ 390 steps (1.992 ep) | 390 | 6,232 (389 full + 1 partial: `[8]`) | 0.144927 | 0.189224 | 0.155764 | 0.193259 | 0.152156 | 0.191915 |
| `multi_action_only` @ 3 epochs / 390 steps | 390 | 6,222 (387 full + 3 partial: `[10, 10, 10]`) | **0.126630** | **0.181689** | **0.126701** | **0.183533** | **0.126677** | **0.182919** |
| `all_rows` @ 3 epochs / 588 steps | 588 | 9,384 (585 full + 3 partial: `[8, 8, 8]`) | 0.138586 | 0.183994 | 0.152156 | 0.190617 | 0.147637 | 0.188411 |
| `multi_action_only` @ 588 steps (4.525 ep) | 588 | 9,384 (584 full + 4 partial: `[10, 10, 10, 10]`) | **0.122560** | **0.168762** | **0.131150** | **0.169535** | **0.128290** | **0.169277** |

### Learner timing (3 repetitions, rollout generation & held-out scoring excluded)

Training-loss diagnostics (`meanLoss`: 1 initial + 3 post-epoch passes, matching `train_worker.mjs`) are timed separately from pure forward/backward/Adam updates. All timing repetitions reproduced identical final weight SHA-256 digests (`all_rows`: `2e4efac3...`, `multi_action_only`: `185421c1...`).

| Timing boundary | `all_rows` median (min–max), ms | `multi_action_only` median (min–max), ms | Ratio (`multi / all`) |
| --- | ---: | ---: | ---: |
| 3 epochs, pure updates | 10,494.52 (10,410.25–10,513.84) | 7,122.59 (7,094.41–7,152.10) | 0.6787 (−32.1%) |
| 3 epochs, 4 `meanLoss` diagnostic passes | 6,709.52 (6,668.14–6,747.45) | 4,568.23 (4,547.74–4,574.78) | 0.6809 (−31.9%) |
| 3 epochs, `train_worker`-equivalent total | 17,204.04 (17,078.39–17,261.28) | 11,690.83 (11,642.15–11,726.88) | 0.6795 (−32.1%) |
| Common 390 steps, pure updates | 6,949.84 (6,907.86–6,974.54) | 7,122.59 (7,094.41–7,152.10) | 1.0249 (+2.5%) |
| Common 588 steps, pure updates | 10,494.52 (10,410.25–10,513.84) | 10,752.52 (10,703.18–10,792.66) | 1.0246 (+2.5%) |

### Interpretation and recommendation

Review rerun at `8415bdc4` reproduced the row counts, step counts, held-out
scores to six decimals, and recorded weight digest prefixes. With the local
WASM build (`881a68b8abee`, SHA-256 prefix) on the same Node version and host
type, three-epoch fitting took 11.55 s filtered versus 16.95 s with all rows
(31.9% less). At matched step counts, filtered updates took 2.4–2.6% longer.

- Omitting forced rows lowered held-out win Brier score and final HP-fraction MAE in both action-count groups after three epochs and at both matched step budgets. These are row-weighted scores. Rows from the same combat share a terminal target.
- Omitting `33.7%` of training rows reduced three-epoch Tactical fitting time by `32.1%` in Node, including the four loss passes. At matched step counts the filtered arm took about `2.5%` longer in the original timing runs. The experiment measured total update cost without isolating the cost of additional action candidates.
- Keep all rows in the production learner pending a repeat with a trained checkpoint, non-zero Adam moments, and later-act combats. If the repeat favors filtering, evaluate the candidate on paired held-out campaigns at matched training time before deciding whether to adopt it. This pilot measures fixed-data value fitting and Tactical learner time.

## M8 · Trained-checkpoint forced Tactical row validation

- **Baseline / handoff revision:** `6477d07a` (production learner, trainer, and simulator/truncation behavior untouched).
- **Harness:** `swarm/web/train_campaign_checkpoint.mjs` (offline SWC2 checkpoint generator using `train_worker.mjs`) and `swarm/web/forced_rows_experiment.mjs` (extended with `--checkpoint`, Adam moment verification, `playback_campaign` act assignment, and paired campaign uncertainty).
- **Environment:** macOS (`darwin` `arm64`), Apple M4 Pro (12 logical CPUs), 24 GiB RAM, Node `v25.8.1`.
- **Trained checkpoint & provenance:** Generated offline with `train_worker.mjs` from `freshCampaignModel(101)` (`86087129...`) for `8` rounds × `16` campaigns/round on seeds `1–128` (`simulations = 16`, `ascension = 0`, `character = "all"`, `width = 16`, `heads = 2`, `layers = 1`, `learning_rate = 0.003`, `3` epochs/round, `3`-round Tactical replay, `1`-round Strategic PPO). Separate Act II reach probes used seeds `501–700` (4 sims) and `501–564` (16 sims); all bootstrap and probe seeds are disjoint from the comparison panels.
  - **Digest (`model_revision`):** `30cfbe54b8e166aa6293752501ca4eed881fed5bf7f38a7c576331a401833539`.
  - **Architecture:** `width = 16`, `heads = 2`, `layers = 1`, `tactical_vocab_size = 1,053` (`14,052` params), `strategic_vocab_size = 1,051` (`14,036` params).
  - **Tactical Adam state:** `step = 4,077`; `first` moment `10,692 / 14,052` non-zero (`76.09%`, L2 norm `0.203931`, range `[-0.032648, 0.029039]`, SHA-256 `2746785c...`); `second` moment `10,692 / 14,052` non-zero (`76.09%`, L2 norm `0.175222`, range `[0, 0.070990]`, SHA-256 `003243ad...`). Both arms started from independent clones of the same weights and full Adam state; base tensors verified unchanged after both arms.
- **Comparison controls:** Frozen rollout checkpoint (`30cfbe54...`), `simulations = 4`, `evaluation = false`, `ascension = 0`, `character = "all"`, `learning_rate = 0.003`, `batch_size = 16`, `epochs = 3`, `train_shuffle_seed = 10001`, `repetitions = 3`, `bootstrap_samples = 2,000`.
- **Splits (disjoint by campaign seed):** Training seeds `10001–10096` (96 campaigns), held-out seeds `20001–20096` (96 campaigns).

### Reproduction commands

```sh
node swarm/web/train_campaign_checkpoint.mjs --rounds 8 --runs-per-round 16 --start-seed 1 --model-seed 101 --simulations 16 --output /tmp/m8-checkpoint-s16.swc2 --meta-output /tmp/m8-checkpoint-s16-meta.json
node swarm/web/forced_rows_experiment.mjs --checkpoint /tmp/m8-checkpoint-s16.swc2 --checkpoint-meta /tmp/m8-checkpoint-s16-meta.json --train-runs 96 --eval-runs 96 --train-seed 10001 --eval-seed 20001 --train-shuffle-seed 10001 --simulations 4 --repetitions 3
```

### Dataset, act coverage, and diagnostic reconciliation

Every episode in both splits passed verified replay (`playback_campaign`, `verification = "recorded_actions"`) and reconciled exactly against `diagnostics.tactical` (`legalActions === 1` matched `trained_forced`; `legalActions > 1` matched `trained_search + trained_belief_fallback`; `unfinished = 0 / 0 / 0`).

| Split & act | Campaigns (W/L/T) | Mean floors | Completed combats (wins) | Forced rows (`= trained_forced`) | Multi-action rows (`= search + fallback`) | Total rows | Forced share | Unfinished (`F / S / B`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Train (`10001–10096`), Act I | 96 (0/96/0) | 3.760 | 250 (155) | 2,256 | 4,219 (4,219 + 0) | 6,475 | 34.84% | 0 / 0 / 0 |
| Train, Act II / III (beyond Act I) | 0 | — | 0 (0) | 0 | 0 | 0 | — | — |
| Held-out (`20001–20096`), Act I | 96 (0/96/0) | 3.771 | 248 (154) | 2,271 | 4,199 (4,199 + 0) | 6,470 | 35.10% | 0 / 0 / 0 |
| Held-out, Act II / III (beyond Act I) | 0 | — | 0 (0) | 0 | 0 | 0 | — | — |

All 250 training combats and all 248 held-out combats were Act I fights and contributed both forced and multi-action rows. Across all 192 comparison campaigns plus 264 separate probe campaigns (`501–700` at 4 sims and `501–564` at 16 sims; max floor `12`), zero campaigns cleared the Act I boss into Act II.

### Held-out value prediction (Act I = all; 6,470 rows / 248 combats / 96 campaigns: 2,271 forced, 4,199 multi-action)

| Arm & endpoint | Updates (`Adam step`) | Rows processed (batches; partial sizes) | Forced Win Brier | Forced HP MAE | Multi Win Brier | Multi HP MAE | All Win Brier | All HP MAE |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Trained init (both arms) | 0 (`4,077`) | 0 | 0.205869 | 0.187687 | 0.207869 | 0.192604 | 0.207167 | 0.190878 |
| `all_rows` @ 792 steps (1.956 ep) | 792 (`4,869`) | 12,667 (791 full + 1 partial: `[11]`) | **0.171454** | **0.161811** | **0.176392** | **0.162240** | **0.174658** | **0.162089** |
| `multi_action_only` @ 3 ep / 792 steps | 792 (`4,869`) | 12,657 (789 full + 3 partial: `[11, 11, 11]`) | 0.186704 | 0.166987 | 0.188008 | 0.164646 | 0.187550 | 0.165468 |
| `all_rows` @ 3 ep / 1,215 steps | 1,215 (`5,292`) | 19,425 (1,212 full + 3 partial: `[11, 11, 11]`) | 0.189171 | 0.163426 | 0.194613 | 0.165833 | 0.192703 | 0.164988 |
| `multi_action_only` @ 1,215 steps (4.603 ep) | 1,215 (`5,292`) | 19,420 (1,211 full + 4 partial: `[11, 11, 11, 11]`) | 0.201929 | 0.168928 | 0.206046 | 0.164947 | 0.204601 | 0.166344 |

Act II and Act III strata had 0 rows (`null` metrics).

### Paired uncertainty by campaign (`multi_action_only - all_rows`, `n = 96` held-out Act I campaigns; negative favors filtering)

| Endpoint | Stratum | Win Brier diff (cluster-boot 95% CI) | Win Brier campaign-paired mean ± SE (imp / wor) | HP MAE diff (cluster-boot 95% CI) | HP MAE campaign-paired mean ± SE (imp / wor) |
| --- | --- | --- | --- | --- | --- |
| Equal epochs (3 ep: 792 vs 1,215 steps) | All | `-0.005153` (`[-0.031077, +0.020574]`) | `-0.001147 ± 0.013607` (`48 / 48`) | `+0.000480` (`[-0.013646, +0.015849]`) | `+0.000966 ± 0.007003` (`52 / 44`) |
| Equal epochs (3 ep: 792 vs 1,215 steps) | Forced | `-0.002467` (`[-0.027494, +0.025650]`) | `+0.002004 ± 0.014073` (`48 / 48`) | `+0.003561` (`[-0.010566, +0.017915]`) | `+0.004186 ± 0.007105` (`49 / 47`) |
| Equal epochs (3 ep: 792 vs 1,215 steps) | Multi-action | `-0.006605` (`[-0.033214, +0.020654]`) | `-0.002988 ± 0.013526` (`49 / 47`) | `-0.001187` (`[-0.015983, +0.014133]`) | `-0.001143 ± 0.007162` (`56 / 40`) |
| Equal steps low (792 steps) | All | `+0.012892` (`[-0.009545, +0.035360]`) | `+0.015198 ± 0.011946` (`43 / 53`) | `+0.003379` (`[-0.009356, +0.015804]`) | `+0.005035 ± 0.005840` (`43 / 53`) |
| Equal steps low (792 steps) | Forced | `+0.015250` (`[-0.007017, +0.039734]`) | `+0.018442 ± 0.012378` (`42 / 54`) | `+0.005176` (`[-0.008476, +0.017424]`) | `+0.007164 ± 0.005953` (`37 / 59`) |
| Equal steps low (792 steps) | Multi-action | `+0.011616` (`[-0.010762, +0.035694]`) | `+0.013218 ± 0.011841` (`44 / 52`) | `+0.002406` (`[-0.010696, +0.014888]`) | `+0.003531 ± 0.005939` (`42 / 54`) |
| Equal steps high (1,215 steps) | All | `+0.011898` (`[-0.014033, +0.037463]`) | `+0.018529 ± 0.012768` (`46 / 50`) | `+0.001356` (`[-0.010886, +0.013522]`) | `-0.002087 ± 0.006161` (`53 / 43`) |

### Learner timing (3 repetitions, rollout generation & held-out scoring excluded)

All 3 timing repetitions reproduced identical final weight SHA-256 digests (`all_rows`: `df0e2164...`, `multi_action_only`: `4c246f21...`).

| Timing boundary | `all_rows` median (min–max), ms | `multi_action_only` median (min–max), ms | Ratio (`multi / all`) |
| --- | ---: | ---: | ---: |
| 3 epochs, pure updates | 22,637.61 (22,608.28–22,692.04) | 15,084.41 (15,077.49–15,089.17) | 0.6663 (−33.4%) |
| 3 epochs, 4 `meanLoss` diagnostic passes | 14,775.81 (14,749.49–14,796.95) | 9,842.40 (9,835.25–9,875.03) | 0.6661 (−33.4%) |
| 3 epochs, `train_worker`-equivalent total | 37,434.56 (37,384.09–37,441.53) | 24,926.80 (24,912.74–24,964.19) | 0.6659 (−33.4%) |
| Common 792 steps, pure updates | 14,754.53 (14,747.84–14,762.19) | 15,084.41 (15,077.49–15,089.17) | 1.0224 (+2.2%) |
| Common 1,215 steps, pure updates | 22,637.61 (22,608.28–22,692.04) | 23,124.49 (23,123.49–23,160.54) | 1.0215 (+2.2%) |

### Limitations, later-act next check, and recommendation

- **M7 value-fitting advantage did not replicate from a trained checkpoint:** Unlike M7's fresh-init pilot, resuming from `step = 4,077` with warm Adam moments did not favor omitting forced rows on held-out value prediction. At matched optimizer steps (`792` and `1,215`), `all_rows` achieved lower point-estimate Win Brier and overall HP MAE across both forced and multi-action rows (e.g., `0.174658` vs `0.187550` Win Brier at `792` steps), though all 95% campaign-paired CIs straddled zero. At equal epochs (`3` ep), both arms were effectively tied (`-0.005153` Win Brier, `48/48` campaigns; `+0.000480` HP MAE), and `all_rows`'s higher 3-epoch Brier (`0.192703` vs `0.174658` at `792` steps) reflects overfitting past ~2 epochs on the fixed panel rather than a per-step benefit of filtering.
- **Learner cost:** Omitting `34.84%` of training rows reduced 3-epoch `train_worker`-equivalent Tactical fitting time by `33.4%` (`37.43 s` → `24.93 s`), while matched-step updates remained `2.2%` slower per step.
- **Later-act coverage gap & concrete next check:** The 8-round offline checkpoint improved Act I combat win rate to `62%` (`meanFloors = 3.76–3.77`, max floor `12` in probes) but yielded `0` Act II/III combats across 192 comparison campaigns and 264 probe campaigns. To cover later acts, obtain a stronger SWC2 checkpoint from a longer multi-round swarm or parallelized offline training run (with `>= 10%` of campaigns clearing Act I) and rerun `forced_rows_experiment.mjs --checkpoint <stronger.swc2>` on disjoint seeds sized to collect at least `20` distinct Act II+ campaigns per split.
- **Recommendation:** **Keep all rows in production training** and leave production training and truncation behavior unchanged. Because M8 showed no value-fitting gain from a trained checkpoint (and lacks Act II/III coverage), do not adopt forced-row filtering now; if the `~33%` learner speedup is revisited once a stronger checkpoint exists, evaluate it via paired held-out playing-strength campaigns at matched training time with Strategic held fixed (per D3).
