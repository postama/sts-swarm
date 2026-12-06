# Elixir simulator

The simulator supports solo board-game combat and campaigns for all four
characters, including Defect Orbs, row combat, Potions and Relics, physical
decks, Merchant, rewards, and Events. `Spire.Run.board_game/4` starts with a
prepared solo starter deck, the character, and supplied Acts I–III
`Spire.RunMap` graphs. The scheduler supplies the supported Act IV route when
unlocked. Use `Spire.Run.new/3` to provide explicit decks, encounter streams
or room tokens for reproducible tests.

The [catalog evidence](../docs/catalog.md) and [printed audit](../docs/printed-audit.md)
record rule sources, printed-component verification, and open rulings.
Multiplayer scheduling remains outside verified coverage. ExUnit replays use
committed fixtures to check legal actions, state transitions, and public
observations.

## Model and worker API

```elixir
observation = Spire.ModelObservation.observe(combat)

# Choose a legal reference from observation.legal_actions.items for this frame.
action = Spire.ModelObservation.engine_action(combat, model_action)
features = Spire.Consequence.preview(combat, action)
{next_combat, trace} = Spire.Combat.step(combat, action)
```

The same projection and consequence APIs accept a run. `Run.step/2` returns
the next run. Mechanics can be used independently from consequences.
Unordered collections expose membership or multiplicity. Ordered collections
preserve meaningful sequences such as the known draw prefix, enemy order and
reaction windows. Opaque references join actions to entities within a frame.
Consequence features stop at unresolved choices or chance and omit private
simulation data.

`Spire.Codec` encodes complete combat and run checkpoints and their actions
for trusted workers. The [v1 contract](../docs/worker-checkpoints.md)
covers all 16 document kinds, including nested rule and catalog documents.
Use `Codec.encode_combat/1` and `Codec.decode_combat/1`, or the corresponding
run functions. Those checkpoints include private deck order and RNG.

## Simulator tests

Run from this directory with Elixir 1.18+ and OTP 27+. There are no
third-party dependencies.

```sh
mix test
```

## Formatting

```sh
mix format --check-formatted
```
