"""Actual Crippling Cloud row choices with sufficient Poison supply."""
import itertools
import json
from pathlib import Path
from spire_rl.game import ChooseEnemyTarget, Effect, EffectType, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.crippling_cloud import CARD, UPGRADED
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve, _target_enemy
from spire_rl.game.rng import RNG


def snapshot(state):
    enemies = []
    for i, member in enumerate(state.enemy_members):
        active = i == state.active_enemy_index
        enemies.append({"hp": state.enemy_hp if active else member.hp,
                        "weak": state.enemy_weak if active else member.weak,
                        "poison": state.enemy_poison if active else member.poison})
    return {"enemies": enemies, "energy": state.energy, "hand": state.hand,
            "discard": state.discard_pile, "exhaust": state.exhaust_pile,
            "rng_state": state.rng.state}


def fixtures():
    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(4))
    for card, weak, existing, energy, seed, dead in itertools.product(
        (CARD, UPGRADED), (0, 3), (0, 20), (1, 2), (0, 42), (None, 1)
    ):
        state = new_game(deck=(), cards={card.key: card}, enemies=enemies,
                         enemy_rows=(0, 0, 1, 2), boss_enemy_index=3)
        if dead is not None:
            state.enemy_members[dead].hp = 0
        for i in range(4):
            if i == dead:
                continue
            with _target_enemy(state, i):
                _resolve(state, Effect(EffectType.APPLY_WEAK, weak, Target.ENEMY))
        with _target_enemy(state, 2):
            _resolve(state, Effect(EffectType.APPLY_POISON, existing, Target.ENEMY))
        state.hand, state.energy, state.rng = [card.key], energy, RNG(seed)
        played = PlayCard(0) in legal_actions(state)
        waiting = step(state, PlayCard(0)) if played else state
        choices = [a for a in legal_actions(waiting) if isinstance(a, ChooseEnemyTarget)]
        cases.append({"key": card.key, "weak": weak, "existing": existing,
                      "energy": energy, "seed": seed, "dead": dead, "played": played,
                      "targets": [a.enemy_index for a in choices],
                      "choices": [{"target": a.enemy_index, "after": snapshot(step(waiting, a))} for a in choices]})
    return {"schema_version": 1, "reference": "actual Crippling Cloud CARD/UPGRADED; PlayCard and all row choices",
            "classification": "python_non_scarce_parity_with_recorded_printed_same_row_correction", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/crippling_cloud.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
