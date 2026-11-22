"""Actual Conclude row choices, multi-hit modifiers, Boss inclusion and play denial."""
import itertools
import json
from pathlib import Path

from spire_rl.game import CardDefinition, ChooseEnemyTarget, PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.conclude import CARD, UPGRADED
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.rng import RNG


def snapshot(state):
    enemies = []
    for i, member in enumerate(state.enemy_members):
        active = i == state.active_enemy_index
        enemies.append({"hp": state.enemy_hp if active else member.hp,
                        "block": state.enemy_block if active else member.block,
                        "vulnerable": state.enemy_vulnerable if active else member.vulnerable,
                        "weak": state.enemy_weak if active else member.weak})
    return {"enemies": enemies, "energy": state.energy, "weak": state.player_weak,
            "player_block": min(20, state.block), "python_player_block": state.block, "hand": state.hand, "discard": state.discard_pile, "exhaust": state.exhaust_pile,
            "conclusion": state.power_stacks.get("BGConclusionPower", 0),
            "rng_state": state.rng.state}


def fixtures(card_definitions=(CARD, UPGRADED), *, energy_values=(0, 1), draw_sizes=(0,), player_blocks=(0,), turn_values=(1,)):
    cases = []
    enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(4))
    for card, stance, modifiers, block, energy, seed, draw_size, player_block, turn in itertools.product(
        card_definitions, Stance, ((0, 0, 0), (8, 0, 1), (2, 1, 1), (0, 1, 0)),
        (0, 3), energy_values, (0, 42), draw_sizes, player_blocks, turn_values
    ):
        state = new_game(deck=(), cards={card.key: card, "hidden": CardDefinition("hidden", 0, ())}, enemies=enemies,
                         enemy_rows=(0, 0, 1, 1), boss_enemy_index=3, player_hp=10)
        state.hand, state.stance, state.energy, state.rng = [card.key], stance, energy, RNG(seed)
        state.block = player_block
        state.turn = turn
        state.draw_pile = ["hidden"] * draw_size
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block = block
        for member in state.enemy_members:
            member.block, member.vulnerable = block, modifiers[2]
        played = PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0)) if played else state
        choices = [a for a in legal_actions(after) if isinstance(a, ChooseEnemyTarget)]
        cases.append({"key": card.key, "turn": turn, "stance": stance.name.lower(), "strength": modifiers[0],
                      "weak": modifiers[1], "vulnerable": modifiers[2], "block": block,
                      "energy": energy, "player_block": player_block, "seed": seed, "draw_size": draw_size, "played": played, "waiting": snapshot(after),
                      "targets": [a.enemy_index for a in choices],
                      "choices": [{"target": a.enemy_index, "after": snapshot(step(after, a))} for a in choices]})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.conclude; legal_actions, step/PlayCard and ChooseEnemyTarget; two rows and Boss",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/conclude.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
