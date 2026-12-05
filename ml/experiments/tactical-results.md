# Tactical combat experiments

Clean baseline log for pure-AlphaZero combat self-play runs (`experiments/tactical.v4.json`). Pre-fix historical runs were retired when turning the corner to full pure-AlphaZero self-play and simulator rule fixes.

Run from `ml/`:

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.tactical --manifest experiments/tactical.v4.json
```

*No post-reset runs recorded yet.*
