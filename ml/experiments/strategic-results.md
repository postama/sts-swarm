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
