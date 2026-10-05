# Spire RL vertical slice

A small deterministic combat simulator and shared semantic Transformer encoder for
Slay the Spire board game research. This is a mechanics experiment, not a full
implementation of the board game.

`spire_rl.game.definitions` contains immutable card, relic, trigger, and effect
rules. `spire_rl.game.state` stores mutable combat values, card zones, and an
explicit RNG state. `spire_rl.game.engine` returns a cloned state for every legal
action; card and relic effects pass through one resolver. `spire_rl.encoding`
converts the same rules to typed mechanic tokens and scalar magnitudes for a
small PyTorch Transformer. Entity names are never tensorized.

```bash
uv sync --extra test
uv run pytest -q
```

```python
from spire_rl.game import new_game, legal_actions, step
from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.game import CARDS, LUCKY_SHIELD

state = new_game(seed=42, relics=(LUCKY_SHIELD,))
next_state = step(state, legal_actions(state)[0])
encoder = SemanticEntityEncoder()
card_embedding = encoder(CARDS["strike"])       # shape: (64,)
relic_embedding = encoder(LUCKY_SHIELD)           # shape: (64,)
```

The encoder is untrained. The next milestone is a supervised mechanics sanity
experiment, followed by a variable sized state encoder and masked policy/value
heads. Search and self-play should follow only after those components are tested.
