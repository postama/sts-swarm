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

### Decision and limitations

Review rerun at `0ba32669` reproduced the SWC2 digest, Adam state, coverage
of the 192 comparison campaigns, and the logged scores and intervals to six
decimals. On the same host type and Node version, three-epoch fitting took
24.76 s filtered and 37.16 s with all rows (33.4% less). Matched-step updates
took 2.0–2.2% longer with filtering.

- At matched optimizer steps, point estimates for overall win Brier score and HP MAE favored keeping all rows. At three epochs, the overall point estimates split between the arms. The reported 95% campaign-cluster intervals all include zero. Held-out Brier score worsened from 792 to 1,215 updates in both arms.
- Omitting `34.84%` of training rows reduced three-epoch Tactical fitting time by `33.4%` (37.43 s to 24.93 s), including the four loss passes. The filtered arm took about `2.2%` longer at matched step counts.
- Keep all rows in production. The trained-checkpoint comparison covers Act I, and the value-fitting differences are inconclusive. The [review](../../docs/architecture-ml-review.md#d3-measure-forced-row-filtering-beyond-act-i) tracks the later-act check and the playing-strength test needed before adopting filtering.

## M9 · Forced Tactical rows beyond Act I (stronger checkpoint & coverage check)

- **Baseline / harness revision:** `c3c5c171` (adds deterministic `--workers` parallel rollout generation to `train_campaign_checkpoint.mjs` and `forced_rows_experiment.mjs`; production learner, trainer, and simulator/truncation behavior untouched).
- **Environment:** macOS (`darwin` `arm64`), Apple M4 Pro (12 logical CPUs), 24 GiB RAM, Node `v25.8.1`.
- **Trained checkpoint & provenance:** Generated offline with `train_worker.mjs` via `swarm/web/train_campaign_checkpoint.mjs` from `freshCampaignModel(101)` (`86087129...`) for `15` rounds × `24` campaigns/round on seeds `1–360` (`character = "defect"`, `simulations = 16`, `ascension = 0`, `width = 16`, `heads = 2`, `layers = 1`, `learning_rate = 0.001`, `3` epochs/round, `3`-round Tactical replay, `1`-round Strategic PPO, `series_id = "m9-defect"`). Exploratory candidates rejected prior to freezing (20-round `all`-character `lr = 0.003`: `meanFloors = 3.66`, `0/32` Act II; 15-round `width = 32` Defect `lr = 0.001`: `meanFloors = 4.77–5.52`, `0/128` Act II) were weaker on Act I progression.
  - **Digest (`model_revision`):** `f327d20cae5ece1a8b964b909f084a0f36babab7b405a34941dfe5f9ec94b61e`.
  - **Architecture:** `width = 16`, `heads = 2`, `layers = 1`, `tactical_vocab_size = 1,053` (`14,052` params), `strategic_vocab_size = 1,051` (`14,036` params).
  - **Tactical Adam state:** `step = 15,240`; `first` moment `10,180 / 14,052` non-zero (`72.45%`, L2 norm `0.289385`, range `[-0.045413, 0.051197]`, SHA-256 `48b23485...`); `second` moment `10,180 / 14,052` non-zero (`72.45%`, L2 norm `0.331389`, range `[0, 0.157943]`, SHA-256 `cdc54a72...`). Both arms started from independent clones of the same weights and full Adam state; base tensors verified unchanged after both arms.
- **Disjoint Act II+ probe (`seeds 5001–5256`, `n = 256`, `evaluation = false`):**
  - `simulations = 4`: `meanFloors = 6.500`, `40/256` (`15.6%`) reached the Act I boss, `0/256` (`0.00%`) Act I clears, `0/256` (`0.00%`) completed Act II+ combats, `694/947` (`73.3%`) combat wins.
  - `simulations = 16`: `meanFloors = 5.688`, `maxFloor = 15`, `31/256` (`12.1%`) reached the Act I boss, **`1/256` (`0.39%`) Act I clears** and **`1/256` (`0.39%`) distinct campaigns completing an Act II+ combat** (`2` Act II combats, `65` Tactical rows), `604/856` (`70.6%`) combat wins.
  - Diagnostic context (`evaluation = true`, `simulations = 16`, `128` seeds `7001–7128` on the identical architecture/run): `meanFloors = 9.16`, `57/128` (`44.5%`) reached the Act I boss, `4/128` (`3.13%`) cleared Act I, `499/624` (`80.0%`) combat wins.
- **Frozen comparison controls:** Checkpoint `f327d20c...`, `character = "defect"`, `simulations = 16`, `evaluation = false`, `ascension = 0`, `learning_rate = 0.001`, `batch_size = 16`, `epochs = 3`, `train_shuffle_seed = 10001`, `repetitions = 3`, `bootstrap_samples = 2,000`.
- **Splits (disjoint from training `1–360` and probe `5001–5256`):** Training seeds `10001–10256` (`256` campaigns), held-out seeds `20001–20256` (`256` campaigns).

### Reproduction commands

```sh
node swarm/web/train_campaign_checkpoint.mjs --rounds 15 --runs-per-round 24 --start-seed 1 --model-seed 101 --simulations 16 --character defect --learning-rate 0.001 --series-id m9-defect --workers 8 --output /tmp/m9-checkpoint-defect-r15.swc2 --meta-output /tmp/m9-checkpoint-defect-r15-meta.json
node swarm/web/forced_rows_experiment.mjs --checkpoint /tmp/m9-checkpoint-defect-r15.swc2 --checkpoint-meta /tmp/m9-checkpoint-defect-r15-meta.json --train-runs 256 --eval-runs 256 --train-seed 10001 --eval-seed 20001 --train-shuffle-seed 10001 --character defect --simulations 16 --learning-rate 0.001 --repetitions 3 --workers 8
```

### Dataset, act coverage, and diagnostic reconciliation

Every episode in both splits passed verified replay (`playback_campaign`, `verification = "recorded_actions"`) and reconciled exactly against `diagnostics.tactical` (`legalActions === 1` matched `trained_forced`; `legalActions > 1` matched `trained_search + trained_belief_fallback`; `unfinished = 0 / 0 / 0`).

| Split & act | Campaigns (W/L/T) | Mean floors | Completed combats (wins) | Forced rows (`= trained_forced`) | Multi-action rows (`= search + fallback`) | Total rows | Forced share | Unfinished (`F / S / B`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Train (`10001–10256`), Act I | 256 (0/256/0) | 5.285 | 834 (585) | 7,967 | 14,161 (14,161 + 0) | 22,128 | 36.00% | 0 / 0 / 0 |
| Train, Act II / III (beyond Act I) | 0 | — | 0 (0) | 0 | 0 | 0 | — | — |
| Held-out (`20001–20256`), Act I | 256 (0/256/0) | 5.605 | 845 (595) | 8,001 | 14,426 (14,415 + 11) | 22,427 | 35.68% | 0 / 0 / 0 |
| Held-out, Act II / III (beyond Act I) | 0 | — | 0 (0) | 0 | 0 | 0 | — | — |

All 834 training combats and all 845 held-out combats were Act I fights and contributed both forced and multi-action rows (`16` handoffs in held-out, `0` repeated states). Because the probe Act II+ completed-combat rate (`0.39%`) is ~25× below the 10% panel-sizing target, the 256-campaign comparison panels fell short of the 20-campaign Act II+ target (`0` Act II+ campaigns in both splits).

### Held-out value prediction (Act I = all; 22,427 rows / 845 combats / 256 campaigns: 8,001 forced, 14,426 multi-action)

| Arm & endpoint | Updates (`Adam step`) | Rows processed (batches; partial sizes) | Forced Win Brier | Forced HP MAE | Multi Win Brier | Multi HP MAE | All Win Brier | All HP MAE |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Trained init (both arms) | 0 (`15,240`) | 0 | 0.142322 | 0.144692 | 0.147124 | 0.143552 | 0.145411 | 0.143959 |
| `all_rows` @ 2,658 steps (1.922 ep) | 2,658 (`17,898`) | 42,528 (2,658 full + 0 partial) | **0.101101** | 0.130903 | **0.102758** | 0.131442 | **0.102166** | 0.131250 |
| `multi_action_only` @ 3 ep / 2,658 steps | 2,658 (`17,898`) | 42,483 (2,655 full + 3 partial: `[1, 1, 1]`) | 0.107989 | 0.130398 | 0.111410 | 0.129579 | 0.110189 | 0.129871 |
| `all_rows` @ 3 ep / 4,149 steps | 4,149 (`19,389`) | 66,384 (4,149 full + 0 partial) | 0.108306 | **0.128178** | **0.108713** | **0.127530** | **0.108568** | **0.127761** |
| `multi_action_only` @ 4,149 steps (4.684 ep) | 4,149 (`19,389`) | 66,324 (4,145 full + 4 partial: `[1, 1, 1, 1]`) | 0.107312 | 0.140660 | 0.111215 | 0.139702 | 0.109822 | 0.140044 |

Act II and Act III strata had 0 rows (`null` metrics).

### Paired uncertainty by campaign (`multi_action_only - all_rows`, `n = 256` held-out Act I campaigns; negative favors filtering)

| Endpoint | Stratum | Win Brier diff (cluster-boot 95% CI) | Win Brier campaign-paired mean ± SE (imp / wor) | HP MAE diff (cluster-boot 95% CI) | HP MAE campaign-paired mean ± SE (imp / wor) |
| --- | --- | --- | --- | --- | --- |
| Equal epochs (3 ep: 2,658 vs 4,149 steps) | All | `+0.001621` (`[-0.007845, +0.011201]`) | `-0.001662 ± 0.004675` (`136 / 120`) | `+0.002110` (`[-0.001681, +0.006106]`) | `+0.002294 ± 0.002028` (`121 / 135`) |
| Equal epochs (3 ep: 2,658 vs 4,149 steps) | Forced | `-0.000317` (`[-0.009960, +0.009621]`) | `-0.003057 ± 0.004714` (`137 / 119`) | `+0.002220` (`[-0.002041, +0.006217]`) | `+0.002713 ± 0.002128` (`122 / 134`) |
| Equal epochs (3 ep: 2,658 vs 4,149 steps) | Multi-action | `+0.002696` (`[-0.006722, +0.012185]`) | `-0.000855 ± 0.004759` (`134 / 122`) | `+0.002049` (`[-0.001578, +0.005989]`) | `+0.001980 ± 0.002028` (`118 / 138`) |
| Equal steps low (2,658 steps) | All | `+0.008023` (`[-0.002362, +0.018833]`) | `+0.000168 ± 0.005385` (`116 / 140`) | `-0.001379` (`[-0.006047, +0.003123]`) | `-0.003640 ± 0.002358` (`137 / 119`) |
| Equal steps low (2,658 steps) | Forced | `+0.006888` (`[-0.004028, +0.018340]`) | `-0.000393 ± 0.005391` (`122 / 134`) | `-0.000505` (`[-0.005462, +0.004364]`) | `-0.002649 ± 0.002484` (`138 / 118`) |
| Equal steps low (2,658 steps) | Multi-action | `+0.008652` (`[-0.002208, +0.020126]`) | `+0.000387 ± 0.005469` (`121 / 135`) | `-0.001863` (`[-0.006564, +0.002873]`) | `-0.004302 ± 0.002335` (`138 / 118`) |
| Equal steps high (4,149 steps) | All | `+0.001254` (`[-0.009333, +0.011996]`) | `-0.007506 ± 0.006925` (`117 / 139`) | **`+0.012283`** (`[+0.006069, +0.018239]`) | `+0.006116 ± 0.003581` (`106 / 150`) |
| Equal steps high (4,149 steps) | Forced | `-0.000994` (`[-0.012136, +0.009952]`) | `-0.009170 ± 0.006950` (`120 / 136`) | **`+0.012482`** (`[+0.006626, +0.018754]`) | `+0.006411 ± 0.003559` (`109 / 147`) |
| Equal steps high (4,149 steps) | Multi-action | `+0.002501` (`[-0.008478, +0.014027]`) | `-0.006505 ± 0.006995` (`118 / 138`) | **`+0.012172`** (`[+0.005960, +0.018470]`) | `+0.005910 ± 0.003654` (`109 / 147`) |

### Learner timing (3 repetitions, rollout generation & held-out scoring excluded)

All 3 timing repetitions reproduced identical final weight SHA-256 digests (`all_rows`: `6cc23222...`, `multi_action_only`: `23169e6d...`). Repetition 1 experienced transient host CPU contention on both arms (reflected in `max`); medians (repetitions 2–3) are tight.

| Timing boundary | `all_rows` median (min–max), ms | `multi_action_only` median (min–max), ms | Ratio (`multi / all`) |
| --- | ---: | ---: | ---: |
| 3 epochs, pure updates | 88,003.62 (87,904.69–170,014.38) | 57,985.12 (57,902.51–59,733.90) | 0.6589 (−34.1%) |
| 3 epochs, 4 `meanLoss` diagnostic passes | 57,963.11 (57,594.09–103,398.72) | 38,049.78 (38,034.48–116,603.03) | 0.6564 (−34.4%) |
| 3 epochs, `train_worker`-equivalent total | 145,867.79 (145,597.71–273,413.10) | 96,019.61 (95,952.29–176,336.93) | 0.6583 (−34.2%) |
| Common 2,658 steps, pure updates | 56,302.82 (50,963.71–56,330.70) | 57,985.12 (57,902.51–59,733.90) | 1.0299 (+3.0%) |
| Common 4,149 steps, pure updates | 88,003.62 (87,904.69–170,014.38) | 90,569.21 (90,028.93–92,875.49) | 1.0292 (+2.9%) |

### Decision, limitations, and next check

- **Recommendation:** Keep all Tactical rows in production and leave production training and truncation behavior unchanged. On this stronger trained checkpoint (`step = 15,240`, `256` held-out campaigns), filtering saves `34.2%` of three-epoch fitting time (`145.87 s` to `96.02 s`), but fixed-data value fitting shows no accuracy gain: three-epoch and 2,658-step differences are inconclusive (all 95% CIs cross zero, with point estimates mostly favoring all rows), and matching the higher step budget (`4,149` steps / `4.68` effective epochs) significantly worsens held-out HP MAE (`+0.012283`, 95% CI `[+0.006069, +0.018239]`) across both forced and multi-action rows.
- **Later-act coverage gap:** Even with focused Defect training reaching `70.6–73.3%` combat wins and `44.5%` Act I boss reach in greedy evaluation (`3.13%` Act I clears), noisy training rollouts (`evaluation = false`) achieved only `0.39%` (`1/256`) Act II+ completed-combat coverage on probe seeds and `0/512` across the comparison panels — far short of the 10% planning target needed to yield `≥20` distinct Act II+ campaigns per split at practical single-node panel sizes.
- **Next checkpoint / rollout check to close D3:** Re-run this harness once a stronger SWC2 checkpoint (e.g., following T1 public remaining-deck encoding, T2 search/sampling fixes, or C1/C2 Strategic credit-assignment improvements, or a longer distributed swarm run) clears a `≥10%` Act II+ completed-combat probe rate under training rollouts (`evaluation = false`), using `~250` campaigns per split to secure `≥20` distinct Act II+ campaigns per split. If later-act results or the ~34% three-epoch learner-time savings later motivate reconsidering filtering, run a paired held-out playing-strength comparison at matched training wall-clock time with Strategic held fixed before changing production.
