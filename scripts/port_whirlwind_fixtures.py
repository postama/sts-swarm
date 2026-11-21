"""Actual Whirlwind row plays, including zero-X row choice and modifier cleanup."""
import itertools
import json
from pathlib import Path
from spire_rl.game import ChooseEnemyTarget, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.whirlwind import CARD, UPGRADED
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.rng import RNG


def snapshot(state):
    enemies = []
    for i, member in enumerate(state.enemy_members):
        active = i == state.active_enemy_index
        enemies.append({"hp": state.enemy_hp if active else member.hp,
                        "block": state.enemy_block if active else member.block,
                        "vulnerable": state.enemy_vulnerable if active else member.vulnerable})
    return {"enemies": enemies, "weak": state.player_weak, "energy": state.energy,
            "discard": state.discard_pile, "rng_state": state.rng.state}


def fixtures():
    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(4))
    for card, energy, modifiers, block, seed in itertools.product(
        (CARD, UPGRADED), (0, 2), ((0, 0, 0), (2, 1, 0), (2, 1, 1)), (0, 3), (0, 42)
    ):
        state = new_game(deck=(), cards={card.key: card}, enemies=enemies,
                         enemy_rows=(0, 0, 1, 2), boss_enemy_index=3)
        state.hand, state.energy, state.rng = [card.key], energy, RNG(seed)
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block = block
        for member in state.enemy_members:
            member.vulnerable, member.block = modifiers[2], block
        for action in legal_actions(state):
            if not isinstance(action, PlayCard):
                continue
            waiting = step(state, action)
            choices = [a for a in legal_actions(waiting) if isinstance(a, ChooseEnemyTarget)]
            cases.append({"key": card.key, "energy": energy, "strength": modifiers[0],
                          "weak": modifiers[1], "vulnerable": modifiers[2], "block": block,
                          "seed": seed, "x_energy": action.x_energy,
                          "classification": "python_row_hit_and_zero_count_status_parity",
                          "raw_after_play": snapshot(waiting), "targets": [a.enemy_index for a in choices],
                          "choices": [{"target": a.enemy_index, "after": snapshot(step(waiting, a))} for a in choices]})
    return {"schema_version": 1, "reference": "actual Whirlwind CARD/UPGRADED; PlayCard and chosen row",
            "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/whirlwind.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
