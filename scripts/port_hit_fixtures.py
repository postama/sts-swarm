"""Hit-group evidence from Python card plays and enemy turns, plus printed-rule corrections."""
import json
from pathlib import Path

from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EnemyDefinition,
                           PlayCard, Target, new_game, step)
from spire_rl.game.definitions import EnemyMove
from spire_rl.game.engine import _take_enemy_turn


def fixtures():
    cases = []
    for source in ("player", "enemy"):
        for strength in (0, 2):
            for weak in (0, 1, 3):
                for vulnerable in (0, 1, 3):
                    for base in (0, 2):
                        for hits in (1, 3):
                            for block in (0, 2):
                                if source == "player":
                                    card = CardDefinition("hit-fixture", 0, tuple(
                                        Effect(EffectType.DEAL_DAMAGE, base, Target.ENEMY) for _ in range(hits)),
                                        card_kind=CardKind.ATTACK)
                                    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                                                     player_hp=100, player_max_hp=100, enemy_hp=100, enemy_attack=0)
                                    state.player_strength, state.player_weak = strength, weak
                                    state.enemy_vulnerable, state.enemy_block = vulnerable, block
                                    result = step(state, PlayCard(0))
                                    observed = {"hp": result.enemy_hp, "block": result.enemy_block,
                                                "weak": result.player_weak, "vulnerable": result.enemy_vulnerable}
                                else:
                                    enemy = EnemyDefinition("hit-fixture", 100, 0, moves=(EnemyMove("hit", (1, 2, 3, 4, 5, 6), tuple(
                                        Effect(EffectType.DEAL_DAMAGE, base, Target.PLAYER) for _ in range(hits))),))
                                    state = new_game(enemy=enemy, player_hp=100, player_max_hp=100)
                                    state.enemy_strength, state.enemy_weak = strength, weak
                                    state.player_vulnerable, state.block = vulnerable, block
                                    _take_enemy_turn(state)
                                    observed = {"hp": state.player_hp, "block": state.block,
                                                "weak": state.enemy_weak, "vulnerable": state.player_vulnerable}
                                damage = base + strength
                                if weak and not vulnerable:
                                    damage = max(0, damage - 1)
                                elif vulnerable and not weak:
                                    damage *= 2
                                expected = {"hp": 100 - max(0, hits * damage - block),
                                            "block": max(0, block - hits * damage),
                                            "weak": max(0, weak - 1), "vulnerable": max(0, vulnerable - 1)}
                                cases.append({"source": source, "strength": strength, "weak": weak,
                                              "vulnerable": vulnerable, "base": base, "hits": hits,
                                              "block": block, "python": observed, "expected": expected,
                                              "classification": "python_parity" if observed == expected else "official_rule_correction"})
    return {"schema_version": 1, "reference": "Python card step / enemy turn; rulebook v2.30 pp.14,24", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/hits.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
