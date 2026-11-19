"""Python's per-card manual-discard versus per-action trigger scope."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect, new_game
from spire_rl.game.engine import _discard_chosen_hand, _resolve


def fixtures():
    cases = []
    power = PowerDefinition("scope-probe", (), (
        TriggeredEffect(Trigger.MANUAL_DISCARD, 1.0, (Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),)),
        TriggeredEffect(Trigger.DISCARD_ACTION, 1.0, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),)),
    ))
    for count in range(4):
        cards = {key: CardDefinition(key, 0, ()) for key in ("a", "b", "c")}
        state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
        state.hand, state.energy, state.block = ["a", "b", "c"], 0, 0
        _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=power))
        _discard_chosen_hand(state, tuple(range(count)))
        cases.append({"selected": ["a", "b", "c"][:count], "hand": state.hand,
                      "discard": state.discard_pile, "per_card": state.energy, "per_action": state.block})
    return {"schema_version": 1, "classification": "python_trigger_scope_parity",
            "reference": "_discard_chosen_hand with MANUAL_DISCARD/DISCARD_ACTION probes", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/discard_batch.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
