"""Actual Indignation plays and every legal subsequent enemy/row selection."""
import json
from itertools import product
from pathlib import Path

from spire_rl.game import ChooseEnemyTarget, PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.indignation import CARD, UPGRADED
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.rng import RNG


def snapshot(state):
    enemies = []
    for index, member in enumerate(state.enemy_members):
        hp = state.enemy_hp if index == state.active_enemy_index else member.hp
        vulnerable = state.enemy_vulnerable if index == state.active_enemy_index else member.vulnerable
        enemies.append({"hp": hp, "python_vulnerable": vulnerable,
                        "vulnerable": 0 if hp == 0 else min(3, vulnerable)})
    return {"stance": state.stance.name.lower(), "energy": state.energy,
            "changed": state.stance_changed_this_turn, "enemies": enemies,
            "hand": state.hand, "discard": state.discard_pile,
            "pending": bool(state.pending_enemy_target_effects), "rng_state": state.rng.state}


def fixtures():
    cases = []
    branch_cases = ((card, stance, energy, (0, 0, 1, 1), 3, None, 0, seed)
                    for card, stance, energy, seed in product((CARD, UPGRADED), Stance, (0, 1, 6), (0, 42)))
    target_cases = ((card, Stance.WRATH, 1, rows, boss, dead, vulnerable, seed)
                    for card, rows, boss, dead, vulnerable, seed in product(
                        (CARD, UPGRADED), ((0, 0, 1, 1), (0, 1, 2, 3)),
                        (None, 3), (None, 1, 3), (0, 2, 3), (0, 42)))
    enemies = tuple(EnemyDefinition(f"e{i}", 20, 0) for i in range(4))
    for card, stance, energy, rows, boss, dead, vulnerable, seed in (*branch_cases, *target_cases):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10,
                         enemies=enemies, enemy_rows=rows, boss_enemy_index=boss)
        state.hand, state.energy, state.stance = [card.key], energy, stance
        for index, member in enumerate(state.enemy_members):
            member.hp = 0 if index == dead else 20
            member.vulnerable = 0 if index == dead else vulnerable
        state.enemy_vulnerable, state.rng = vulnerable, RNG(seed)
        played = PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0)) if played else state
        choices = [action for action in legal_actions(after) if isinstance(action, ChooseEnemyTarget)]
        cases.append({"key": card.key, "stance": stance.name.lower(), "energy": energy,
                      "rows": rows, "boss": boss, "dead": dead, "vulnerable": vulnerable,
                      "seed": seed, "played": played, "after_play": snapshot(after),
                      "targets": [action.enemy_index for action in choices],
                      "choices": [{"target": action.enemy_index, "after": snapshot(step(after, action))}
                                  for action in choices]})
    return {"schema_version": 1, "reference": "cards.indignation; legal_actions, step/PlayCard and ChooseEnemyTarget",
            "classification": "python_catalog_parity_with_official_status_cap_corrections",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/indignation.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
