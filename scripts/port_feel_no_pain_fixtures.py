"""Actual Python stacked Feel No Pain Exhaust callbacks, retaining raw uncapped Block."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, Target, new_game
from spire_rl.game.content.board_game.cards.feel_no_pain import POWER
from spire_rl.game.engine import _exhaust_card, _resolve


def fixtures():
    cases = []
    for stacks, count, block in product((1, 2, 3), (0, 1, 3), (0, 19)):
        sources = [f"source-{i}" for i in range(count)]
        cards = {key: CardDefinition(key, 0, ()) for key in sources}
        state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
        state.hand, state.block = list(sources), block
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        for key in sources:
            state.hand.remove(key)
            _exhaust_card(state, key)
        cases.append({"stacks": stacks, "sources": sources, "block": block,
                      "python_block": state.block, "after_block": min(20, state.block),
                      "exhaust": state.exhaust_pile,
                      "classification": "official_block_cap_correction" if state.block > 20 else "python_catalog_parity"})
    return {"schema_version": 1, "reference": "cards.feel_no_pain.POWER; APPLY_POWER and _exhaust_card after source removal",
            "comparison_scope": "Power callback and resources; not full card/combat replay", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/feel_no_pain.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
