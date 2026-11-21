"""Power-based card-play gates and end-turn expiry from Python checkpoints."""
import itertools
import json
from pathlib import Path
from unittest.mock import patch

from spire_rl.game import CardDefinition, CardKind, Effect, EffectType, PlayCard, Target, legal_actions, new_game
from spire_rl.game.definitions import PowerDefinition, Trigger, TriggeredEffect
from spire_rl.game.engine import _resolve, _resolve_end_turn_events


def snapshot(state):
    return {"playable": [state.hand[a.hand_index] for a in legal_actions(state) if isinstance(a, PlayCard)],
            "stacks": state.power_stacks.get("gate", 0), "energy": state.energy}


def fixtures():
    cases = []
    for blocked, expiry, stacks in itertools.product((False, True), (False, True), (0, 1, 2, 3)):
        power = PowerDefinition("gate", (), (TriggeredEffect(Trigger.END_TURN, 1.0,
            (Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),), scale_with_power_stacks=True),),
            blocks_card_play=blocked, expires_after_end_turn=expiry)
        cards = {"a": CardDefinition("a", 0, (), card_kind=CardKind.SKILL, retain=True),
                 "b": CardDefinition("b", 1, (), card_kind=CardKind.SKILL, retain=True)}
        state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
        state.hand = ["a", "b"]
        state.energy = 2
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
        before = snapshot(state)
        with patch("spire_rl.game.engine._finish_end_turn_enemy_phase"):
            _resolve_end_turn_events(state, ())
        cases.append({"blocked": blocked, "expiry": expiry, "stacks": stacks,
                      "before": before, "after": snapshot(state)})
    return {"schema_version": 1, "classification": "python_checkpoint_parity",
            "reference": "PowerDefinition.blocks_card_play/expires_after_end_turn; legal_actions; END_TURN callback/cleanup",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/card_play_block.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
