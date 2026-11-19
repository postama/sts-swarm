"""Reference basic card transfers, excluding intrinsic hooks and choice scheduling."""
import json
from pathlib import Path

from spire_rl.game import CardDefinition, Effect, EffectType, Target, new_game
from spire_rl.game.engine import _discard_chosen_hand, _resolve


def fixtures():
    cases = []
    scenarios = [
        ("hand", "exhaust", "effect", EffectType.EXHAUST_CHOSEN_CARDS),
        ("hand", "discard", "manual_discard", None),
        ("discard", "draw", "effect", EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP),
        ("discard", "hand", "effect", EffectType.MOVE_CHOSEN_DISCARD_TO_HAND),
        ("exhaust", "hand", "effect", EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND),
    ]
    for source, destination, reason, effect in scenarios:
        for index in range(3):
            piles = {"hand": ["h"], "draw": ["d"], "discard": ["x"], "exhaust": ["e"]}
            piles[source] = ["a", "b", "c"]
            # Recovery auto-selects the single eligible copy in the Python implementation.
            chosen = piles[source][index]
            cards = {
                key: CardDefinition(key, 0, (), recoverable_from_exhaust=key == chosen)
                for key in {key for pile in piles.values() for key in pile}
            }
            state = new_game(deck=(), cards=cards, enemy_hp=10, enemy_attack=0)
            state.hand = list(piles["hand"])
            state.draw_pile = list(piles["draw"])
            state.discard_pile = list(piles["discard"])
            state.exhaust_pile = list(piles["exhaust"])
            state.retained_hand_indices = set(range(len(state.hand)))
            if effect is None:
                _discard_chosen_hand(state, (index,))
            else:
                _resolve(state, Effect(effect, 1, Target.SELF),
                         chosen_hand_indices=(index,), chosen_discard_index=index)
            cases.append({
                "from": source, "to": destination, "reason": reason, "copy": chosen,
                "before": piles,
                "after": {"hand": state.hand, "draw": state.draw_pile,
                          "discard": state.discard_pile, "exhaust": state.exhaust_pile},
                "retained": sorted(state.hand[i] for i in state.retained_hand_indices),
            })
    return {"schema_version": 1, "reference": "engine._resolve/_discard_chosen_hand",
            "classification": "python_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/card_move.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
