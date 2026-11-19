"""Actual After Image Power scope and stack scaling on multi-card discard actions."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, Target, new_game
from spire_rl.game.content.board_game.powers.after_image import POWER
from spire_rl.game.engine import _discard_chosen_hand, _resolve


def fixtures():
    cases = []
    for stacks, count, block in product((1, 2, 3), (0, 1, 2), (0, 19)):
        cards = {key: CardDefinition(key, 0, ()) for key in ("a", "b")}
        state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
        state.hand, state.block = ["a", "b"], block
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        _discard_chosen_hand(state, tuple(range(count)))
        cases.append({"stacks": stacks, "selected": ["a", "b"][:count], "block": block,
                      "python_block": state.block, "after_block": min(20, state.block),
                      "hand": state.hand, "discard": state.discard_pile,
                      "classification": "official_block_cap_correction" if state.block > 20 else "python_catalog_parity"})
    return {"schema_version": 1, "reference": "powers.after_image; APPLY_POWER and _discard_chosen_hand", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/after_image.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
