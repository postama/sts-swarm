# Strategic campaign experiments

Clean baseline log for pure-AlphaZero full-run Strategic + Tactical co-training (`experiments/strategic.v4.json`). Pre-fix historical runs were retired when turning the corner to full pure-AlphaZero self-play and simulator rule fixes.

Run from `ml/`:

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.strategic --manifest experiments/strategic.v4.json
```

*No post-reset runs recorded yet.*
