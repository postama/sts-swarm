"""Actual generic Python row/all-enemy card plays, separate from named catalog claims."""
import json
from itertools import product
from pathlib import Path

from spire_rl.game import CardDefinition, CardKind, Effect, EffectType, PlayCard, new_game, step
from spire_rl.game.definitions import EnemyDefinition, Target
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 20, 0) for i in range(4))
    for kind, rows, boss, dead, scope, modifiers, seed in product(
        ("skill", "attack"), ((0, 0, 1, 1), (0, 1, 2, 3), (2, 2, 0, 1)),
        (None, 3), (None, 1, 2, 3), ("enemy_row", "all_enemies"),
        (0, 1, 2), (0, 42)
    ):
        target = Target.ENEMY_ROW if scope == "enemy_row" else Target.ALL_ENEMIES
        strength, weak, vulnerable = ((0, 0, (0, 2, 3)[modifiers]) if kind == "skill"
                                      else ((0, 0, 0), (2, 1, 1), (8, 0, 1))[modifiers])
        effects = ((Effect(EffectType.APPLY_VULNERABLE, 1, target),) if kind == "skill"
                   else (Effect(EffectType.DEAL_DAMAGE, 2, target),) * 2)
        card = CardDefinition("area", 1, effects,
                              card_kind=CardKind.SKILL if kind == "skill" else CardKind.ATTACK)
        state = new_game(deck=(), cards={"area": card}, player_hp=10,
                         enemies=enemies, enemy_rows=rows, boss_enemy_index=boss)
        state.hand, state.energy = ["area"], 3
        state.player_strength, state.player_weak = strength, weak
        for index, member in enumerate(state.enemy_members):
            member.hp = 0 if index == dead else 20
            member.block = 0 if index == dead else 1
            member.vulnerable = 0 if index == dead else vulnerable
        state.enemy_block, state.enemy_vulnerable = 1, vulnerable
        state.rng = RNG(seed)
        after = step(state, PlayCard(0))
        results = []
        for index in range(4):
            after.switch_enemy(index)
            results.append({"hp": after.enemy_hp, "block": after.enemy_block,
                            "python_vulnerable": after.enemy_vulnerable,
                            "vulnerable": 0 if after.enemy_hp == 0 else min(3, after.enemy_vulnerable)})
        cases.append({"kind": kind, "rows": rows, "boss": boss, "dead": dead,
                      "scope": scope, "strength": strength, "weak": weak,
                      "vulnerable": vulnerable, "seed": seed,
                      "after": {"enemies": results, "weak": after.player_weak,
                                "energy": after.energy, "hand": after.hand,
                                "discard": after.discard_pile, "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "engine._resolve ENEMY_ROW/ALL_ENEMIES; actual step/PlayCard",
            "classification": "python_area_parity_with_official_status_cap_and_defeat_corrections",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/enemy_area.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
