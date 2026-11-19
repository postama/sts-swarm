"""Compare end-turn card cleanup, stopping before enemy actions/next-turn draws."""
import json
from pathlib import Path
from unittest.mock import patch

from spire_rl.game import CardDefinition, Effect, EffectType, Target, new_game
from spire_rl.game.engine import _resolve_end_turn_events


def fixtures():
    cases = []
    for retain in (False, True):
        for draw in (False, True):
            for new_ethereal in (False, True):
                hook = (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),) if draw else ()
                cards = {
                    "ethereal": CardDefinition("ethereal", 0, (), ethereal=True,
                                              retain=retain, on_exhaust_effects=hook),
                    "normal": CardDefinition("normal", 0, ()),
                    "retained": CardDefinition("retained", 0, (), retain=True),
                    "new": CardDefinition("new", 0, (), ethereal=new_ethereal,
                                         end_turn_effects=(Effect(EffectType.LOSE_HP, 4, Target.SELF),)),
                }
                state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0, player_hp=10)
                state.hand = ["ethereal", "normal", "retained"]
                state.draw_pile = ["new"]
                with patch("spire_rl.game.engine._finish_end_turn_enemy_phase"):
                    _resolve_end_turn_events(state, ())
                cases.append({
                    "retain": retain, "draw": draw, "new_ethereal": new_ethereal,
                    "hand": state.hand, "discard": state.discard_pile,
                    "exhaust": state.exhaust_pile, "draw_pile": state.draw_pile,
                    "retained": sorted(state.hand[i] for i in state.retained_hand_indices),
                    "hp": state.player_hp,
                })
    return {"schema_version": 1, "classification": "python_parity",
            "reference": "engine._resolve_end_turn_events; enemy phase mocked to capture cleanup boundary",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/ethereal.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
