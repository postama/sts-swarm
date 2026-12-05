# Strategic browser parity

Regenerate the fixture and vocabulary from `ml/`.

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.export_strategic ../swarm/test/fixtures/strategic_exla ../swarm/web/strategic_vocabulary.mjs
```

The compressed fixture contains trusted engine checkpoints and exact typed
inputs for six legal decisions from printed Act I–III boards (seed 102).
The fixture uses an upgraded Ironclad deck and extra starting HP so the
deterministic path reaches Act III. It records native CPU EXLA predictions,
the PPO loss and parameter gradient, one Adam update, and native GAE targets.
The Node tests check the browser schema against the fixture.
