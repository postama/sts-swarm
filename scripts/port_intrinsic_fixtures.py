"""Basic intrinsic card-hook outcomes from actual Python transfer/draw paths."""
import json
from pathlib import Path

from spire_rl.game import CardDefinition, Effect, EffectType, Target, new_game
from spire_rl.game.engine import _discard_chosen_hand, _resolve


def fixtures():
    cases = []
    for event, field in [("card_drawn", "on_draw_effects"),
                         ("card_exhausted", "on_exhaust_effects"),
                         ("manual_card_discarded", "on_manual_discard_effects")]:
        for amount in (1, 3):
            for initial in (0, 5):
                hook = (Effect(EffectType.GAIN_BLOCK, amount, Target.SELF),)
                card = CardDefinition("hook", 0, (), **{field: hook})
                idle = CardDefinition("idle", 0, ())
                state = new_game(deck=(), cards={"hook": card, "idle": idle},
                                 enemy_hp=20, enemy_attack=0)
                state.block = initial
                state.hand = [] if event == "card_drawn" else ["hook", "idle"]
                state.draw_pile = ["idle", "hook"] if event == "card_drawn" else []
                if event == "card_drawn":
                    _resolve(state, Effect(EffectType.DRAW_CARDS, 2, Target.SELF))
                elif event == "card_exhausted":
                    _resolve(state, Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF),
                             chosen_hand_indices=(0,))
                else:
                    _discard_chosen_hand(state, (0,))
                cases.append({"event": event, "amount": amount, "initial": initial,
                              "block": state.block, "hand": state.hand,
                              "discard": state.discard_pile, "exhaust": state.exhaust_pile})
    return {"schema_version": 1, "classification": "python_parity",
            "reference": "engine._draw/_exhaust_card/_on_manual_discard",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/intrinsic.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
