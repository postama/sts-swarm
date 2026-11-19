"""Dark Embrace Power comparisons before broad Power-card catalog integration."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, Target, new_game
from spire_rl.game.content.board_game.powers.dark_embrace import POWER
from spire_rl.game.engine import _exhaust_card, _resolve


def fixtures():
    cases = []
    for stacks in (1, 2, 3):
        for count in (2, 5):
            draw = [str(i) for i in range(count)]
            cards = {key: CardDefinition(key, 0, ()) for key in ["source"] + draw}
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.draw_pile = list(draw)
            _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
            _exhaust_card(state, "source")
            cases.append({"stacks": stacks, "draw": draw, "after_hand": state.hand,
                          "after_draw": state.draw_pile, "after_exhaust": state.exhaust_pile})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "powers.dark_embrace.POWER; _resolve/APPLY_POWER and _exhaust_card",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/dark_embrace.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
