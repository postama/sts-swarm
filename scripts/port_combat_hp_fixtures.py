"""HP-loss history versus Python's combat-lifetime loss flag."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import Effect, EffectType, Target, new_game
from spire_rl.game.engine import _resolve


def fixtures():
    cases = []
    for kind, block, amount in product(("damage", "lose_hp"), (0, 2, 5), (0, 1, 3)):
        state = new_game(deck=(), enemy_hp=20, enemy_attack=0, player_hp=10, player_max_hp=10)
        state.block = block
        effect = Effect(EffectType.DEAL_DAMAGE if kind == "damage" else EffectType.LOSE_HP,
                        amount, Target.PLAYER if kind == "damage" else Target.SELF)
        _resolve(state, effect)
        lost = 10 - state.player_hp
        _resolve(state, Effect(EffectType.HEAL, 3, Target.SELF))
        cases.append({"kind": kind, "block": block, "amount": amount, "lost": lost,
                      "hp": state.player_hp, "after_block": state.block, "lost_flag": state.player_lost_hp_this_combat})
    return {"schema_version": 1, "classification": "python_parity",
            "reference": "engine._resolve; player_lost_hp_this_combat", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/combat_hp.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
