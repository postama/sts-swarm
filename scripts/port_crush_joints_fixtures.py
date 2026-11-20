"""Actual Crush Joints plays preserve hit consumption before conditional Vulnerable reapplication."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.crush_joints import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases, terminal = [], []
    for card, stance, strength, weak, vulnerable, block, seed in product(
            (CARD, UPGRADED), Stance, (0, 2), (0, 1), (0, 1, 2, 3), (0, 3), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy, state.stance = [card.key], 1, stance
        state.player_strength, state.player_weak = strength, weak
        state.enemy_block, state.enemy_vulnerable, state.rng = block, vulnerable, RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "stance": stance.name.lower(), "strength": strength,
                      "weak": weak, "vulnerable": vulnerable, "block": block, "seed": seed,
                      "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                "energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
                                "rng_state": after.rng.state}})
    for card in (CARD, UPGRADED):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=1, enemy_attack=0)
        state.hand, state.energy, state.stance = [card.key], 1, Stance.WRATH
        after = step(state, PlayCard(0))
        terminal.append({"key": card.key, "enemy_hp": after.enemy_hp, "python_vulnerable": after.enemy_vulnerable,
                         "corrected_vulnerable": 0, "classification": "official_victory_and_defeat_token_cleanup_correction"})
    return {"schema_version": 1, "reference": "cards.crush_joints; legal_actions and step/PlayCard",
            "cases": cases, "terminal_examples": terminal}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/crush_joints.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
