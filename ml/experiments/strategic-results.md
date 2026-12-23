# Strategic campaign experiments

Clean baseline log for pure-AlphaZero full-run Strategic + Tactical co-training (`experiments/strategic.v4.json`). Pre-fix historical runs were retired when turning the corner to full pure-AlphaZero self-play and simulator rule fixes.

Run from `ml/`:

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.strategic --manifest experiments/strategic.v4.json
```

*No post-reset runs recorded yet.*

## Distributed-run starting evaluation

The preflight at `a6ed1404` used the fresh browser SWC2 checkpoint from
`freshCampaignModel(101)` with width 16, two heads, and one layer. The
review regenerated digest
`86087129eb56cb445299b1f1afbfe11322075058cbd247a945827df1d2fa5962`
and repeated the development evaluation on seeds `1000000–1000031` at
Ascension 0, `character = "all"`, four simulations, and `evaluation = true`.

The 32 campaigns cleared 101 floors (mean 3.156), with zero truncations and
zero reaches to Act II. Mean floors by character were 2.125 Ironclad, 3.125
Silent, 5.625 Defect, and 1.750 Watcher. This was the starting checkpoint at
zero elapsed training time. Use this same development panel for intermediate
checkpoints. Reserve seeds `2000000–2000063` for the final paired comparison
with the same rollout settings.

## Historical short co-training probe

A scratch checkout of `b7e5fb7b` ran native Rust `play_campaign` with the
browser learner (`train_worker.mjs`) on Node 25.8.1. It used
`freshCampaignModel(101)`, width 16, two heads, one layer, a learning rate of
0.003, and three epochs per round. Tactical replay spanned three rounds.
Strategic used only the current round. Each round trained on eight Ascension 0
campaigns, rotating through all four characters over seeds 101–124. Search
used four simulations, depth 32, and exploration 1.4. Training used root noise
and visit sampling. Evaluation used greedy visit selection without noise on
the same eight held-out seeds, 1,000,000–1,000,007, at every checkpoint.

| Checkpoint | Mean floors | Combat wins | Truncated runs | Reached Act II |
| --- | ---: | ---: | ---: | ---: |
| Fresh | 3.000 | 9/17 | 0/8 | 0/8 |
| Round 1 | 1.625 | 6/12 | 2/8 | 0/8 |
| Round 2 | 2.625 | 8/14 | 2/8 | 0/8 |
| Round 3 | 4.000 | 12/20 | 0/8 | 0/8 |

Round 3 averaged 2.375, 4.000, and 2.125 floors at one, four, and sixteen
simulations. One simulation still ran search. Among the 1,003 distinct Tactical
training rows with multiple legal actions, 760 had tied maximum visit targets
and 349 were exactly uniform. Strategic contributed 192 rows across all 24
training campaigns. Its mean policy KL on each round's own rows ranged from
0.0000179 to 0.0003846. The endpoint probability ratios stayed within the PPO
clip range, which leaves clipping during individual updates unmeasured.

The raw probe artifacts were temporary. The eight-seed repeated panel and
four truncated runs limit any inference about playing strength or search
budget. This is a historical browser-learner probe. The native experiment
command above describes the current native pipeline.
