# Native EXLA references

`tactical_exla/` contains the v3 schema, Float32 weights, and CPU EXLA fixtures
exported from Tactical checkpoint
`d20cbeaf89054f5fa1db9f36067bd25e85e133c625761792aa8f1edd8d709e42`.
The fixtures cover individual frames, a padded mixed-character batch, and one
Adam step from an eight-simulation v4 pure-AlphaZero cold-start run. The tests
compare updated weights using the same reference gradient and compare
predictions and loss after each trainer computes its own gradient. Set
`SPIRE_TACTICAL_BUNDLE`
to exercise a fresh bundle from `mix spire.export`.

`strategic_exla/` contains the width-12 reference for six decisions across the
three printed Acts, including compact experience, PPO gradients, Adam, and GAE.

Each fixture uses its original embedding table. The browser vocabularies
preserve both fixture index prefixes and append playable catalog categories.
Regenerate the browser additions from `swarm/` with
`MIX_OS_CONCURRENCY_LOCK=0 mix spire_swarm.vocabulary`.
