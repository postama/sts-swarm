# Strategic browser parity

Regenerate the fixture, ONNX graph, and vocabulary from `ml/`.

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix spire.export_strategic /tmp/spire-strategic-export ../swarm/web/strategic_vocabulary.mjs
cp /tmp/spire-strategic-export/parity.json.gz ../swarm/test/fixtures/strategic_exla/
```

The width-12 fixture contains trusted engine checkpoints and typed v3 inputs for six legal decisions from printed Act I–III boards (seed 102).
The fixture uses an upgraded Ironclad deck and extra starting HP so the
deterministic path reaches Act III. It records native CPU EXLA predictions,
the PPO loss and parameter gradient, one Adam update, and native GAE targets.
The Node tests check the browser schema against the fixture. They compare
updated weights using the same reference gradient and compare predictions and
loss after each trainer computes its own gradient.
