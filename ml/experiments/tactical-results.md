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

- **Value fitting:** On this fixed Act I workload, omitting forced single-action rows did not hurt held-out value prediction; instead, `multi_action_only` achieved lower win Brier score and lower final HP-fraction MAE on **both** forced and multi-action held-out states at the 3-epoch endpoint (`0.1267` vs `0.1476` overall win Brier; `0.1829` vs `0.1884` overall HP MAE) and at both equal-step budgets (`390` and `588` optimizer steps). Because every row in a combat shares the same terminal `[win, hp]` label, forced rows add no new independent combat outcomes and mainly oversample turns with mandatory single-action transitions.
- **Learner cost:** Forced rows account for `33.7%` of Tactical training rows and `32.1%` of 3-epoch learner wall time (`11.69 s` vs `17.20 s` `train_worker`-equivalent; `7.12 s` vs `10.49 s` pure updates; run-to-run spread `< 1%`). Per optimizer step, `multi_action_only` is `~2.5%` slower because multi-action frames evaluate more legal action candidates.
- **Recommendation:** **Test a candidate change** that filters out `legalActions === 1` rows from Tactical training (while keeping production untouched until validated on a trained, deeper-campaign checkpoint with non-zero Adam moments and downstream playing-strength evaluation). This conclusion is limited to Tactical value fitting and learner cost on this fixed rollout dataset.
